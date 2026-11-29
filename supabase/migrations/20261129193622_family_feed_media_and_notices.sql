alter table public.family_photos
  add column caption text not null default '' check (char_length(caption) <= 2200),
  add column extra_paths text[] not null default '{}' check (cardinality(extra_paths) <= 9);
grant insert(caption,extra_paths) on public.family_photos to authenticated;
grant delete on public.family_photos to authenticated;
create policy own_gallery_delete on public.family_photos for delete to authenticated
  using (member_id = (select family_private.current_member_id()));
alter policy family_photos_create on public.family_photos with check (
  member_id = (select family_private.current_member_id())
  and object_path ~ ('^' || (select auth.uid())::text || '/gallery/[a-f0-9]+[.](jpg|png|webp)$')
  and not exists (select 1 from unnest(extra_paths) as p(path)
    where path is null or path = object_path
      or path !~ ('^' || (select auth.uid())::text || '/gallery/[a-f0-9]+[.](jpg|png|webp)$'))
  and cardinality(extra_paths) = (select count(distinct path) from unnest(extra_paths) as p(path))
);

create table public.family_post_reports (
  id bigint generated always as identity primary key,
  photo_id bigint not null references public.family_photos(id) on delete cascade,
  member_id bigint not null references public.family_members(id) on delete cascade,
  reason text not null check (length(trim(reason)) between 1 and 500),
  created_at timestamptz not null default now(),
  unique(photo_id,member_id)
);
create index family_post_reports_member_idx on public.family_post_reports(member_id);
alter table public.family_post_reports enable row level security;
revoke all on public.family_post_reports from public, anon, authenticated;
grant select,insert(photo_id,member_id,reason),delete on public.family_post_reports to authenticated;
grant usage on sequence public.family_post_reports_id_seq to authenticated;
create policy report_read on public.family_post_reports for select to authenticated
  using (member_id = (select family_private.current_member_id()) or (select family_private.is_organizer()));
create policy report_own on public.family_post_reports for insert to authenticated
  with check (member_id = (select family_private.current_member_id())
    and exists (select 1 from public.family_photos p where p.id = photo_id and p.member_id <> family_post_reports.member_id));
create policy report_resolve on public.family_post_reports for delete to authenticated
  using ((select family_private.is_organizer()));

-- The shared calendar exposes only month and day, with the member's nickname.
create table public.family_birthdays (
  member_id bigint primary key references public.family_members(id) on delete cascade,
  birth_month smallint not null check (birth_month between 1 and 12),
  birth_day smallint not null check (birth_day between 1 and 31)
);
alter table public.family_birthdays enable row level security;
revoke all on public.family_birthdays from public, anon, authenticated;
grant select on public.family_birthdays to authenticated;
create policy birthdays_read on public.family_birthdays for select to authenticated
  using ((select family_private.current_member_id()) is not null
    and exists (select 1 from public.family_members m where m.id = member_id and m.disabled_at is null));
create function family_private.sync_birthday() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    delete from public.family_birthdays where member_id=old.member_id;
    return old;
  end if;
  insert into public.family_birthdays values (new.member_id,extract(month from new.birthday),extract(day from new.birthday))
  on conflict(member_id) do update set birth_month=excluded.birth_month,birth_day=excluded.birth_day;
  return new;
end;
$$;
revoke all on function family_private.sync_birthday() from public, anon, authenticated;
create trigger family_sync_birthday after insert or update or delete on public.family_profiles
for each row execute function family_private.sync_birthday();
insert into public.family_birthdays
select member_id,extract(month from birthday),extract(day from birthday) from public.family_profiles;
create function family_private.birthday_in_year(y integer,m integer,d integer) returns date
language sql immutable set search_path = ''
as $$
  select make_date(y,m,least(d,extract(day from (make_date(y,m,1)+interval '1 month - 1 day'))::integer));
$$;
revoke all on function family_private.birthday_in_year(integer,integer,integer) from public,anon;
grant execute on function family_private.birthday_in_year(integer,integer,integer) to authenticated;
create function public.family_birthdays_in_month(month_start date) returns jsonb
language sql stable security invoker set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'member_id',b.member_id,'title',m.name || '’s birthday','birthday',true,
    'event_day',family_private.birthday_in_year(extract(year from month_start)::integer,b.birth_month,b.birth_day)
  )), '[]'::jsonb)
  from public.family_birthdays b join public.family_members m on m.id=b.member_id
  where b.birth_month=extract(month from month_start);
$$;
revoke all on function public.family_birthdays_in_month(date) from public,anon;
grant execute on function public.family_birthdays_in_month(date) to authenticated;

alter table public.family_messages add column attachment jsonb;
alter table public.family_messages drop constraint family_messages_body_check;
alter table public.family_messages add check (length(body)<=2000 and (body~'[^[:space:]]' or attachment is not null));
alter table public.family_messages add check (attachment is null or (
  jsonb_typeof(attachment) = 'object' and attachment ?& array['path','name','kind','size']
  and jsonb_typeof(attachment->'size') = 'number'
  and (attachment->>'size')::numeric between 1 and 26214400
  and length(attachment->>'name') between 1 and 180
  and attachment->>'kind' in ('image','video','voice','file')
));
grant insert(attachment) on public.family_messages to authenticated;
create index family_message_attachment_idx on public.family_messages ((attachment->>'path')) where attachment is not null;
alter policy messages_create on public.family_messages with check (
  member_id = (select family_private.current_member_id())
  and (recipient_id is null or exists (select 1 from public.family_members m
    where m.id = recipient_id and m.disabled_at is null))
  and (attachment is null or attachment->>'path' ~ ('^' || (select auth.uid())::text || '/[a-f0-9]{32}$'))
);
insert into storage.buckets(id,name,public,file_size_limit)
values ('family-chat','family-chat',false,26214400) on conflict(id) do nothing;
create policy chat_attachments_read on storage.objects for select to authenticated using (
  bucket_id='family-chat' and exists (select 1 from public.family_messages m
    where m.attachment is not null and m.attachment->>'path'=objects.name)
);
create policy chat_attachments_write on storage.objects for insert to authenticated with check (
  bucket_id='family-chat' and (select family_private.current_member_id()) is not null
  and name ~ ('^' || (select auth.uid())::text || '/[a-f0-9]{32}$')
);
create policy chat_attachments_cancel on storage.objects for delete to authenticated using (
  bucket_id='family-chat' and (select family_private.current_member_id()) is not null
  and name ~ ('^' || (select auth.uid())::text || '/[a-f0-9]{32}$')
  and not exists (select 1 from public.family_messages m where m.attachment->>'path'=objects.name)
);

create table public.family_notices (
  id bigint generated always as identity primary key,
  organizer_id bigint not null references public.family_members(id) on delete cascade,
  target_id bigint references public.family_members(id) on delete cascade,
  title text not null check (length(trim(title)) between 1 and 100),
  body text not null check (length(trim(body)) between 1 and 1600),
  persistent boolean not null default false,
  created_at timestamptz not null default now()
);
create index family_notices_target_idx on public.family_notices(target_id,id desc);
alter table public.family_notices enable row level security;
revoke all on public.family_notices from public,anon,authenticated;
grant select,insert(organizer_id,target_id,title,body,persistent),delete on public.family_notices to authenticated;
grant usage on sequence public.family_notices_id_seq to authenticated;
create policy notice_read on public.family_notices for select to authenticated using (
  (select family_private.current_member_id()) is not null and
  (target_id is null or target_id=(select family_private.current_member_id()) or (select family_private.is_organizer()))
);
create policy organizer_notice_insert on public.family_notices for insert to authenticated with check (
  (select family_private.is_organizer()) and organizer_id=(select family_private.current_member_id())
);
create policy organizer_notice_delete on public.family_notices for delete to authenticated
  using ((select family_private.is_organizer()));

create table public.family_notice_views (
  notice_id bigint references public.family_notices(id) on delete cascade,
  member_id bigint references public.family_members(id) on delete cascade,
  primary key(notice_id,member_id)
);
alter table public.family_notice_views enable row level security;
revoke all on public.family_notice_views from public,anon,authenticated;
grant select,insert on public.family_notice_views to authenticated;
create policy notice_views_read on public.family_notice_views for select to authenticated
  using (member_id=(select family_private.current_member_id()));
create policy notice_views_insert on public.family_notice_views for insert to authenticated
  with check (member_id=(select family_private.current_member_id())
    and exists (select 1 from public.family_notices n where n.id=notice_id and (n.target_id is null or n.target_id=member_id)));

create table public.family_updates (
  id bigint generated always as identity primary key,
  kind text not null check (kind in ('like','event','notice','report')),
  actor_id bigint references public.family_members(id) on delete set null,
  target_id bigint references public.family_members(id) on delete cascade,
  visibility text not null check (visibility in ('family','member','organizer')),
  source_id bigint not null,
  label text not null,
  created_at timestamptz not null default now()
);
create index family_updates_target_idx on public.family_updates(target_id,id desc);
alter table public.family_updates enable row level security;
revoke all on public.family_updates from public,anon,authenticated;
grant select on public.family_updates to authenticated;
create policy family_updates_read on public.family_updates for select to authenticated using (
  (select family_private.current_member_id()) is not null and actor_id is distinct from (select family_private.current_member_id())
  and (visibility='family' or target_id=(select family_private.current_member_id())
    or (visibility='organizer' and (select family_private.is_organizer())))
);

create function family_private.publish_update() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  case tg_argv[0]
    when 'like' then
      insert into public.family_updates(kind,actor_id,target_id,visibility,source_id,label)
      select 'like',new.member_id,p.member_id,'member',new.photo_id,'Someone liked your photo post'
      from public.family_photos p where p.id=new.photo_id and p.member_id<>new.member_id;
    when 'event' then
      insert into public.family_updates(kind,actor_id,visibility,source_id,label)
      values ('event',new.member_id,'family',new.id,'New calendar event: ' || new.title);
    when 'notice' then
      insert into public.family_updates(kind,actor_id,target_id,visibility,source_id,label)
      values ('notice',new.organizer_id,new.target_id,case when new.target_id is null then 'family' else 'member' end,new.id,new.title);
    when 'report' then
      insert into public.family_updates(kind,actor_id,visibility,source_id,label)
      values ('report',new.member_id,'organizer',new.id,'A gallery post was reported');
  end case;
  return new;
end;
$$;
revoke all on function family_private.publish_update() from public,anon,authenticated;
create trigger notify_like after insert on public.family_photo_reactions for each row execute function family_private.publish_update('like');
create trigger notify_event after insert on public.family_events for each row execute function family_private.publish_update('event');
create trigger notify_notice after insert on public.family_notices for each row execute function family_private.publish_update('notice');
create trigger notify_report after insert on public.family_post_reports for each row execute function family_private.publish_update('report');

create function family_private.queue_family_update() returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  perform family_private.enqueue_push('updates',new.id);
  return new;
exception when others then
  raise warning 'Could not queue a family update (%)',sqlstate;
  return new;
end;
$$;
revoke all on function family_private.queue_family_update() from public,anon,authenticated;
create trigger family_update_push after insert on public.family_updates for each row execute function family_private.queue_family_update();

alter table public.family_activity_reads drop constraint family_activity_reads_stream_check;
alter table public.family_activity_reads add check(stream ~ '^(gallery|comments|family|updates|direct:[1-9][0-9]{0,18})$');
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
    union all
    select u.id, 'updates' from public.family_updates u
  ), summary as (
    select i.stream, count(*) as unread, max(i.id) as latest, min(i.id) as first
    from incoming i left join public.family_activity_reads r on i.stream = r.stream
    where i.id > coalesce(r.seen_id,0) group by i.stream
  )
  select coalesce(jsonb_object_agg(stream,jsonb_build_object('count',unread,'latest',latest,'first',first)), '{}'::jsonb)
  from summary;
$$;

create or replace function public.family_push_delivery(kind text, entry bigint) returns jsonb
language sql stable security definer set search_path = ''
as $$
  with source as (
    select m.member_id as author,m.recipient_id as recipient,null::bigint as event_count,
      null::bigint as photo, null::text as update_kind,false as organizers
    from public.family_messages m where kind='chats' and m.id=entry
    union all
    select p.member_id,null,null,p.id,null,false from public.family_photos p where kind='gallery' and p.id=entry
    union all
    select c.member_id,null,null,c.photo_id,null,false from public.family_photo_comments c where kind='comments' and c.id=entry
    union all
    select u.actor_id,u.target_id,null,case when u.kind='like' then u.source_id end,u.kind,u.visibility='organizer'
      from public.family_updates u where kind='updates' and u.id=entry
    union all
    select null,null,(
      select count(*) from public.family_events e where e.event_day=date '2000-01-01'+entry::integer
    ) + (
      select count(*) from public.family_birthdays b join public.family_members m on m.id=b.member_id and m.disabled_at is null
      where family_private.birthday_in_year(extract(year from date '2000-01-01'+entry::integer)::integer,b.birth_month,b.birth_day)
        = date '2000-01-01'+entry::integer
    ),null,null,false where kind='calendar' and entry between 1 and 100000
  ), recipients as (
    select m.id from public.family_members m cross join source src where m.disabled_at is null
      and m.id is distinct from src.author and (src.recipient is null or src.recipient=m.id)
      and (not src.organizers or m.can_invite)
  ), android as (
    select d.token from family_private.android_push_devices d join recipients r on r.id=d.member_id
  )
  select jsonb_build_object(
    'keys',(select jsonb_object_agg(name,decrypted_secret) from vault.decrypted_secrets
      where name in ('family_push_public','family_push_private','family_push_webhook')
      or (name='family_firebase_service_account' and exists (select 1 from android))),
    'subscriptions',(select coalesce(jsonb_agg(jsonb_build_object('endpoint',s.endpoint,
      'keys',jsonb_build_object('p256dh',s.p256dh,'auth',s.auth_secret))),'[]'::jsonb)
      from family_private.push_subscriptions s join recipients r on r.id=s.member_id),
    'android',(select coalesce(jsonb_agg(token),'[]'::jsonb) from android),
    'payload',(select jsonb_strip_nulls(jsonb_build_object(
      'kind',kind,'id',entry,'photo',photo,'peer',case when kind='chats' and recipient is not null then author end,
      'eventCount',event_count,'updateKind',update_kind
    )) from source)
  );
$$;

alter publication supabase_realtime add table public.family_birthdays,public.family_notices,public.family_updates,public.family_post_reports;

-- Return an account restriction only to its owner or the login service.
create function family_private.ban_message(account_id uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select coalesce((select n.body from public.family_notices n where n.target_id=m.id
    order by n.id desc limit 1), 'Your family account is disabled. Contact the organizer for help.')
  from public.family_members m where m.user_id=account_id and m.disabled_at is not null;
$$;
revoke all on function family_private.ban_message(uuid) from public,anon,authenticated;
grant execute on function family_private.ban_message(uuid) to service_role;
create function public.family_ban_message(account_id uuid) returns text
language sql stable security invoker set search_path = ''
as $$ select family_private.ban_message(account_id); $$;
revoke all on function public.family_ban_message(uuid) from public,anon,authenticated;
grant execute on function public.family_ban_message(uuid) to service_role;
create function public.family_own_ban_message() returns text
language sql stable security definer set search_path = ''
as $$ select family_private.ban_message((select auth.uid())); $$;
revoke all on function public.family_own_ban_message() from public,anon;
grant execute on function public.family_own_ban_message() to authenticated;

create or replace function public.family_login_target(login_name text, login_password text)
returns table (email text,pending boolean)
language sql stable security definer set search_path = ''
as $$
  select a.email::text,false from public.family_members m join auth.users a on a.id=m.user_id
  where lower(trim(m.name))=lower(trim(login_name))
  union all
  select i.email,true from family_private.invites i
  where i.can_invite and lower(trim(i.name))=lower(trim(login_name)) and i.expires_at>now()
  and i.code_hash=extensions.digest(login_password,'sha256')
  and not exists(select 1 from public.family_members m where lower(trim(m.name))=lower(trim(login_name)))
  limit 1;
$$;
