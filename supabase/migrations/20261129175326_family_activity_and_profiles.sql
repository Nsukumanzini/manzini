-- Preserve family history and reject tokens belonging to revoked sessions.
create or replace function family_private.current_member_id() returns bigint
language sql stable security definer set search_path = ''
as $$
  select m.id from public.family_members m
  where m.user_id = (select auth.uid()) and m.disabled_at is null
    and exists (select 1 from auth.sessions s where s.user_id = m.user_id
      and s.id = nullif((select auth.jwt())->>'session_id', '')::uuid);
$$;

create or replace function family_private.is_organizer() returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.family_members
    where id = (select family_private.current_member_id()) and can_invite);
$$;
revoke all on function family_private.is_organizer() from public, anon;
grant execute on function family_private.is_organizer() to authenticated;

alter policy members_read on public.family_members
  using ((select family_private.current_member_id()) is not null);
alter policy family_photos_read on public.family_photos
  using ((select family_private.current_member_id()) is not null);
alter policy family_objects_read on storage.objects
  using (bucket_id = 'family-photos' and (select family_private.current_member_id()) is not null
    and exists (select 1 from public.family_members m
      where m.user_id::text = (storage.foldername(objects.name))[1]));

alter table public.family_messages add column recipient_id bigint
  check (recipient_id <> member_id);
-- Keep the existing unqualified member embed unambiguous for older clients.
-- The write policy checks recipients and this trigger cleans up deleted accounts.
create function family_private.remove_direct_messages() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  delete from public.family_messages where recipient_id = old.id;
  return old;
end;
$$;
revoke all on function family_private.remove_direct_messages() from public, anon, authenticated;
create trigger remove_direct_messages before delete on public.family_members
for each row execute function family_private.remove_direct_messages();

create index family_messages_thread_idx on public.family_messages(member_id, recipient_id, id desc);
create index family_messages_recipient_idx on public.family_messages(recipient_id, member_id, id desc);
grant insert (recipient_id) on public.family_messages to authenticated;
alter policy messages_read on public.family_messages using (
  (select family_private.current_member_id()) is not null
  and (recipient_id is null or (select family_private.current_member_id()) in (member_id, recipient_id)));
alter policy messages_create on public.family_messages with check (
  member_id = (select family_private.current_member_id())
  and (recipient_id is null or exists (select 1 from public.family_members m
    where m.id = recipient_id and m.disabled_at is null)));

-- Birth dates are only available to their owner.
create table public.family_profiles (
  member_id bigint primary key references public.family_members(id) on delete cascade,
  birthday date not null check (birthday >= date '1900-01-01' and birthday <= current_date)
);
alter table public.family_profiles enable row level security;
revoke all on public.family_profiles from public, anon, authenticated;
grant select on public.family_profiles to authenticated;
create policy own_birthday on public.family_profiles for select to authenticated
  using (member_id = (select family_private.current_member_id()));

create or replace function family_private.enroll_user() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  approved family_private.invites%rowtype;
  nickname text := trim(new.raw_user_meta_data ->> 'family_nickname');
  birthday date := (new.raw_user_meta_data ->> 'family_birthday')::date;
  new_member bigint;
begin
  delete from family_private.invites where email = lower(new.email) and expires_at > now()
    and code_hash = extensions.digest(new.raw_user_meta_data ->> 'family_invite', 'sha256')
  returning * into approved;
  if not found then raise exception 'A valid family invitation is required'; end if;
  insert into public.family_members (user_id, name, can_invite)
    values (new.id, coalesce(nickname, approved.name), approved.can_invite)
    returning id into new_member;
  if birthday is not null then
    insert into public.family_profiles values (new_member, birthday);
  end if;
  update auth.users set raw_user_meta_data = raw_user_meta_data
    - 'family_invite' - 'family_nickname' - 'family_birthday' where id = new.id;
  return new;
end;
$$;

create function public.family_registration_target(invite_code text, nickname text) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('email', i.email, 'name_taken',
    exists (select 1 from public.family_members m where lower(trim(m.name)) = lower(trim(nickname))))
  from family_private.invites i
  where i.code_hash = extensions.digest(invite_code, 'sha256') and i.expires_at > now()
  limit 1;
$$;
revoke all on function public.family_registration_target(text,text) from public, anon, authenticated;
grant execute on function public.family_registration_target(text,text) to service_role;

create table public.family_activity_reads (
  member_id bigint not null references public.family_members(id) on delete cascade,
  stream text not null check (stream ~ '^(gallery|family|direct:[1-9][0-9]{0,18})$'),
  seen_id bigint not null check (seen_id >= 0),
  primary key (member_id, stream)
);
alter table public.family_activity_reads enable row level security;
revoke all on public.family_activity_reads from public, anon, authenticated;
grant select, insert, update on public.family_activity_reads to authenticated;
create policy own_activity on public.family_activity_reads for all to authenticated
  using (member_id = (select family_private.current_member_id()))
  with check (member_id = (select family_private.current_member_id()));

create function public.family_mark_read(activity text, last_seen bigint) returns void
language sql security invoker set search_path = ''
as $$
  insert into public.family_activity_reads as r (member_id, stream, seen_id)
  values ((select family_private.current_member_id()), activity, last_seen)
  on conflict (member_id, stream) do update set seen_id = greatest(r.seen_id, excluded.seen_id);
$$;
revoke all on function public.family_mark_read(text,bigint) from public, anon;
grant execute on function public.family_mark_read(text,bigint) to authenticated;

create function public.family_activity() returns jsonb
language sql stable security invoker set search_path = ''
as $$
  with me as (select family_private.current_member_id() as id),
  incoming as (
    select m.id, case when m.recipient_id is null then 'family' else 'direct:' || m.member_id end as stream
    from public.family_messages m cross join me
    where m.member_id <> me.id and (m.recipient_id is null or m.recipient_id = me.id)
    union all
    select p.id, 'gallery' from public.family_photos p cross join me where p.member_id <> me.id
  ), summary as (
    select i.stream, count(*) as unread, max(i.id) as latest, min(i.id) as first
    from incoming i left join public.family_activity_reads r on i.stream = r.stream
    where i.id > coalesce(r.seen_id, 0) group by i.stream
  )
  select coalesce(jsonb_object_agg(stream, jsonb_build_object('count', unread, 'latest', latest, 'first', first)), '{}'::jsonb)
  from summary;
$$;
revoke all on function public.family_activity() from public, anon;
grant execute on function public.family_activity() to authenticated;

create table public.family_notification_settings (
  member_id bigint primary key references public.family_members(id) on delete cascade,
  show_alerts boolean not null default true
);
alter table public.family_notification_settings enable row level security;
revoke all on public.family_notification_settings from public, anon, authenticated;
grant select, insert, update on public.family_notification_settings to authenticated;
create policy own_notification_settings on public.family_notification_settings for all to authenticated
  using (member_id = (select family_private.current_member_id()))
  with check (member_id = (select family_private.current_member_id()));

create table public.family_photo_reactions (
  photo_id bigint references public.family_photos(id) on delete cascade,
  member_id bigint references public.family_members(id) on delete cascade,
  primary key (photo_id, member_id)
);
create index family_photo_reactions_member_idx on public.family_photo_reactions(member_id);
alter table public.family_photo_reactions enable row level security;
revoke all on public.family_photo_reactions from public, anon, authenticated;
grant select, insert, delete on public.family_photo_reactions to authenticated;
create policy family_reactions_read on public.family_photo_reactions for select to authenticated
  using ((select family_private.current_member_id()) is not null);
create policy own_reaction_insert on public.family_photo_reactions for insert to authenticated
  with check (member_id = (select family_private.current_member_id()));
create policy own_reaction_delete on public.family_photo_reactions for delete to authenticated
  using (member_id = (select family_private.current_member_id()));

create table public.family_events (
  id bigint generated always as identity primary key,
  member_id bigint not null references public.family_members(id) on delete cascade,
  event_day date not null,
  title text not null check (char_length(trim(title)) between 1 and 100)
);
create index family_events_day_idx on public.family_events(event_day);
create index family_events_member_idx on public.family_events(member_id);
alter table public.family_events enable row level security;
revoke all on public.family_events from public, anon, authenticated;
grant select, insert, delete on public.family_events to authenticated;
grant usage on sequence public.family_events_id_seq to authenticated;
create policy family_events_read on public.family_events for select to authenticated
  using ((select family_private.current_member_id()) is not null);
create policy own_event_insert on public.family_events for insert to authenticated
  with check (member_id = (select family_private.current_member_id()));
create policy own_event_delete on public.family_events for delete to authenticated
  using (member_id = (select family_private.current_member_id()) or (select family_private.is_organizer()));

create function public.family_can_manage() returns boolean
language sql stable security invoker set search_path = ''
as $$ select family_private.is_organizer(); $$;
revoke all on function public.family_can_manage() from public, anon;
grant execute on function public.family_can_manage() to authenticated;

alter table public.family_members add column recovery_started_at timestamptz;

-- Only the server-side account management function can invoke this operation.
create function public.family_manage_member(actor uuid, target bigint, operation text, expected_lock timestamptz default null)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  account public.family_members%rowtype;
begin
  if not exists (select 1 from public.family_members where user_id = actor and disabled_at is null and can_invite) then
    raise exception 'Only a family organizer can manage accounts' using errcode = '42501';
  end if;
  select * into account from public.family_members where id = target and not can_invite for update;
  if not found then raise exception 'That account cannot be managed here' using errcode = '42501'; end if;
  if operation = 'finish_reset' then
    if account.disabled_at is distinct from expected_lock or expected_lock is null then
      raise exception 'The account changed during recovery. Try again.' using errcode = '40001';
    end if;
    update public.family_members set disabled_at = null, recovery_started_at = null where id = target;
  elsif operation in ('disable', 'reset') then
    if operation = 'reset' and account.recovery_started_at > now() - interval '45 seconds' then
      raise exception 'Recovery is already in progress' using errcode = '40001';
    end if;
    account.disabled_at := clock_timestamp();
    update public.family_members set disabled_at = account.disabled_at,
      recovery_started_at = case when operation = 'reset' then account.disabled_at else account.recovery_started_at end
      where id = target;
    delete from auth.sessions where user_id = account.user_id;
  else
    raise exception 'Unknown account operation' using errcode = '22023';
  end if;
  return jsonb_build_object('user_id', account.user_id, 'disabled_at', account.disabled_at);
end;
$$;
revoke all on function public.family_manage_member(uuid,bigint,text,timestamptz) from public, anon, authenticated;
grant execute on function public.family_manage_member(uuid,bigint,text,timestamptz) to service_role;

alter publication supabase_realtime add table public.family_photo_reactions, public.family_events;
