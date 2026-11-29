create table public.family_photo_comments (
  id bigint generated always as identity primary key,
  photo_id bigint not null references public.family_photos(id) on delete cascade,
  member_id bigint not null references public.family_members(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 1000 and body ~ '[^[:space:]]'),
  created_at timestamptz not null default now()
);
create index family_photo_comments_photo_idx on public.family_photo_comments(photo_id,id desc);
create index family_photo_comments_member_idx on public.family_photo_comments(member_id);
alter table public.family_photo_comments enable row level security;
revoke all on public.family_photo_comments from public, anon, authenticated;
grant select, insert(photo_id,member_id,body) on public.family_photo_comments to authenticated;
grant usage on sequence public.family_photo_comments_id_seq to authenticated;
create policy family_comments_read on public.family_photo_comments for select to authenticated
  using ((select family_private.current_member_id()) is not null);
create policy family_comments_write on public.family_photo_comments for insert to authenticated
  with check (member_id = (select family_private.current_member_id()));
alter publication supabase_realtime add table public.family_photo_comments;

alter table public.family_activity_reads drop constraint family_activity_reads_stream_check;
alter table public.family_activity_reads add check (stream ~ '^(gallery|comments|family|direct:[1-9][0-9]{0,18})$');
create or replace function public.family_activity() returns jsonb
language sql stable security invoker set search_path = ''
as $$
  with me as (select family_private.current_member_id() as id),
  incoming as (
    select m.id, case when m.recipient_id is null then 'family' else 'direct:' || m.member_id end as stream
    from public.family_messages m cross join me
    where m.member_id <> me.id and (m.recipient_id is null or m.recipient_id = me.id)
    union all
    select p.id, 'gallery' from public.family_photos p cross join me where p.member_id <> me.id
    union all
    select c.id, 'comments' from public.family_photo_comments c cross join me where c.member_id <> me.id
  ), summary as (
    select i.stream, count(*) as unread, max(i.id) as latest, min(i.id) as first
    from incoming i left join public.family_activity_reads r on i.stream = r.stream
    where i.id > coalesce(r.seen_id, 0) group by i.stream
  )
  select coalesce(jsonb_object_agg(stream, jsonb_build_object('count', unread, 'latest', latest, 'first', first)), '{}'::jsonb)
  from summary;
$$;

create table family_private.android_push_devices (
  token text primary key,
  member_id bigint not null references public.family_members(id) on delete cascade
);
create index android_push_devices_member_idx on family_private.android_push_devices(member_id);
alter table family_private.android_push_devices enable row level security;
revoke all on family_private.android_push_devices from public, anon, authenticated;

create function family_private.android_push_device(address text, enabled boolean) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare member bigint := (select family_private.current_member_id());
begin
  if member is null then raise exception 'Sign in to manage notifications' using errcode = '42501'; end if;
  if address is null or address !~ '^[A-Za-z0-9_:-]{20,512}$' then
    raise exception 'Invalid Android token' using errcode = '22023';
  end if;
  if enabled is true then
    insert into family_private.android_push_devices(token,member_id) values (address,member)
    on conflict (token) do update set member_id = excluded.member_id;
  elsif enabled is false then
    delete from family_private.android_push_devices where token = address and member_id = member;
  end if;
  return exists (select 1 from family_private.android_push_devices where token = address and member_id = member);
end;
$$;

create function public.family_android_push(address text, enabled boolean default null) returns boolean
language sql security invoker set search_path = ''
as $$ select family_private.android_push_device(address,enabled); $$;
revoke all on function family_private.android_push_device(text,boolean),
  public.family_android_push(text,boolean) from public, anon;
grant execute on function family_private.android_push_device(text,boolean),
  public.family_android_push(text,boolean) to authenticated;

create function public.family_remove_android_push(address text) returns void
language sql security definer set search_path = ''
as $$ delete from family_private.android_push_devices where token = address; $$;
revoke all on function public.family_remove_android_push(text) from public, anon, authenticated;
grant execute on function public.family_remove_android_push(text) to service_role;

create or replace function family_private.reset_push_devices() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.disabled_at is not null then
    delete from family_private.push_subscriptions where member_id = new.id;
    delete from family_private.android_push_devices where member_id = new.id;
  end if;
  return new;
end;
$$;

create or replace function public.family_push_delivery(kind text, entry bigint) returns jsonb
language sql stable security definer set search_path = ''
as $$
  with source as (
    select m.member_id as author, m.recipient_id as recipient, null::bigint as event_count, null::bigint as photo
      from public.family_messages m where kind = 'chats' and m.id = entry
    union all
    select p.member_id, null::bigint, null::bigint, p.id from public.family_photos p
      where kind = 'gallery' and p.id = entry
    union all
    select c.member_id, null::bigint, null::bigint, c.photo_id from public.family_photo_comments c
      where kind = 'comments' and c.id = entry
    union all
    select null::bigint, null::bigint, (select count(*) from public.family_events e
        where e.event_day = date '2000-01-01' + entry::integer), null::bigint
      where kind = 'calendar' and entry between 1 and 100000
  ), recipients as (
    select m.id from public.family_members m cross join source src where m.disabled_at is null
      and m.id is distinct from src.author and (src.recipient is null or src.recipient = m.id)
  ), android as (
    select d.token from family_private.android_push_devices d join recipients r on r.id = d.member_id
  )
  select jsonb_build_object(
    'keys', (select jsonb_object_agg(name, decrypted_secret) from vault.decrypted_secrets
      where name in ('family_push_public','family_push_private','family_push_webhook')
      or (name = 'family_firebase_service_account' and exists (select 1 from android))),
    'subscriptions', (select coalesce(jsonb_agg(jsonb_build_object(
      'endpoint', s.endpoint, 'keys', jsonb_build_object('p256dh', s.p256dh, 'auth', s.auth_secret))), '[]'::jsonb)
      from family_private.push_subscriptions s join recipients r on r.id = s.member_id),
    'android', (select coalesce(jsonb_agg(token), '[]'::jsonb) from android),
    'payload', (select jsonb_strip_nulls(jsonb_build_object(
      'kind', kind, 'id', entry, 'photo', photo,
      'peer', case when recipient is not null then author end, 'eventCount', event_count
    )) from source)
  );
$$;

create function family_private.enqueue_push(kind text, entry bigint) returns bigint
language plpgsql security definer set search_path = ''
as $$
declare webhook text;
declare destination text;
begin
  select decrypted_secret into webhook from vault.decrypted_secrets where name = 'family_push_webhook';
  select decrypted_secret into destination from vault.decrypted_secrets where name = 'family_push_url';
  if webhook is null or destination is null then return null; end if;
  return net.http_post(
    url := destination,
    headers := jsonb_build_object('Content-Type','application/json','X-Family-Webhook',webhook),
    body := jsonb_build_object('kind',kind,'entry',entry),
    timeout_milliseconds := 20000
  );
end;
$$;
revoke all on function family_private.enqueue_push(text,bigint) from public, anon, authenticated;

create or replace function family_private.queue_push() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare kind text := tg_argv[0];
declare recipient bigint;
begin
  if kind = 'chats' then recipient := new.recipient_id; end if;
  if exists (
    select 1 from (
      select member_id from family_private.push_subscriptions
      union all select member_id from family_private.android_push_devices
    ) d
    where d.member_id <> new.member_id and (recipient is null or d.member_id = recipient)
  ) then
    perform family_private.enqueue_push(kind,new.id);
  end if;
  return new;
exception when others then
  raise warning 'Could not queue family push notification (%)', sqlstate;
  return new;
end;
$$;
create trigger family_comment_push after insert on public.family_photo_comments
for each row execute function family_private.queue_push('comments');

create table family_private.calendar_push_runs (
  calendar_day date primary key
);
alter table family_private.calendar_push_runs enable row level security;
revoke all on family_private.calendar_push_runs from public, anon, authenticated;
create function family_private.queue_daily_calendar() returns void
language plpgsql security definer set search_path = ''
as $$
declare calendar_day date := (now() at time zone 'Africa/Johannesburg')::date;
begin
  if not exists (select 1 from family_private.push_subscriptions)
     and not exists (select 1 from family_private.android_push_devices) then return; end if;
  insert into family_private.calendar_push_runs values (calendar_day) on conflict do nothing;
  if not found then return; end if;
  if family_private.enqueue_push('calendar', calendar_day - date '2000-01-01') is null then
    raise exception 'Family notification webhook is unavailable';
  end if;
end;
$$;
revoke all on function family_private.queue_daily_calendar() from public, anon, authenticated;
create extension if not exists pg_cron with schema pg_catalog;
-- Supabase's cron scheduler uses UTC. South Africa is UTC+02 year-round.
select cron.schedule('family-daily-calendar', '0 6 * * *', 'select family_private.queue_daily_calendar();');
