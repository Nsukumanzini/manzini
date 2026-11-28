create unique index family_members_unique_name on public.family_members (lower(trim(name)));

create function public.family_login_target(login_name text, login_password text)
returns table (email text, pending boolean)
language sql stable security definer set search_path = ''
as $$
  select a.email::text, false
  from public.family_members m join auth.users a on a.id = m.user_id
  where lower(trim(m.name)) = lower(trim(login_name))
  union all
  select i.email, true
  from family_private.invites i
  where lower(trim(i.name)) = lower(trim(login_name))
    and expires_at > now()
    and code_hash = extensions.digest(login_password, 'sha256')
    and not exists (
      select 1 from public.family_members m
      where lower(trim(m.name)) = lower(trim(login_name))
    )
  limit 1;
$$;
revoke all on function public.family_login_target(text, text) from public, anon, authenticated;
grant execute on function public.family_login_target(text, text) to service_role;

create function public.family_issue_named_invite(invite_name text) returns text
language sql security invoker set search_path = ''
as $$
  select family_private.issue_invite(
    encode(extensions.digest(lower(trim(invite_name)), 'sha256'), 'hex')
      || '@manzini-family.example.com', invite_name
  );
$$;
revoke all on function public.family_issue_named_invite(text) from public, anon;
grant execute on function public.family_issue_named_invite(text) to authenticated;

-- Retain the organizer checks and email-bound invitation behavior for existing callers.
create or replace function family_private.issue_invite(invite_email text, invite_name text)
returns text language plpgsql security definer set search_path = ''
as $$
declare
  recipient text := lower(trim(invite_email));
  display_name text := trim(invite_name);
  code text := encode(extensions.gen_random_bytes(24), 'hex');
begin
  if not exists (
    select 1 from public.family_members where user_id = (select auth.uid()) and can_invite
  ) then
    raise exception 'Only a family organizer can add members' using errcode = '42501';
  end if;
  if recipient is null or char_length(recipient) > 254
      or recipient !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
      or display_name is null or char_length(display_name) not between 1 and 60 then
    raise exception 'Enter a name between 1 and 60 characters' using errcode = '22023';
  end if;
  if exists (select 1 from auth.users where lower(email) = recipient)
      or exists (select 1 from public.family_members
                 where lower(trim(name)) = lower(display_name)) then
    raise exception 'That name or account is already in use' using errcode = '22023';
  end if;
  insert into family_private.invites (email, name, code_hash, expires_at)
  values (recipient, display_name, extensions.digest(code, 'sha256'), now() + interval '7 days')
  on conflict (email) do update
  set name = excluded.name, code_hash = excluded.code_hash, expires_at = excluded.expires_at
  where not family_private.invites.can_invite;
  if not found then
    raise exception 'The organizer invitation cannot be replaced here' using errcode = '42501';
  end if;
  return code;
end;
$$;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('family-photos', 'family-photos', false, 12582912,
        array['image/jpeg', 'image/png', 'image/webp']);

alter table public.family_members add column avatar_path text;
grant update(avatar_path) on public.family_members to authenticated;
create policy member_updates_own_avatar on public.family_members for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()) and (
    avatar_path is null or avatar_path ~
      ('^' || (select auth.uid())::text || '/avatars/[a-f0-9]+[.](jpg|png|webp)$')
  ));

create table public.family_photos (
  id bigint generated always as identity primary key,
  member_id bigint not null references public.family_members(id) on delete cascade,
  object_path text not null unique,
  created_at timestamptz not null default now()
);
create index family_photos_member_idx on public.family_photos(member_id);
alter table public.family_photos enable row level security;
revoke all on public.family_photos from public, anon, authenticated;
grant select on public.family_photos to authenticated;
grant insert(member_id, object_path) on public.family_photos to authenticated;
grant usage on sequence public.family_photos_id_seq to authenticated;
create policy family_photos_read on public.family_photos for select to authenticated
  using ((select family_private.current_member_id()) is not null);
create policy family_photos_create on public.family_photos for insert to authenticated
  with check (member_id = (select family_private.current_member_id())
    and object_path ~ ('^' || (select auth.uid())::text || '/gallery/[a-f0-9]+[.](jpg|png|webp)$'));

create policy family_objects_read on storage.objects for select to authenticated
  using (bucket_id = 'family-photos' and (select family_private.current_member_id()) is not null);
create policy family_objects_upload on storage.objects for insert to authenticated
  with check (bucket_id = 'family-photos'
    and (select family_private.current_member_id()) is not null
    and name ~ ('^' || (select auth.uid())::text || '/(avatars|gallery)/[a-f0-9]+[.](jpg|png|webp)$'));
create policy family_objects_remove_own on storage.objects for delete to authenticated
  using (bucket_id = 'family-photos'
    and (select family_private.current_member_id()) is not null
    and (storage.foldername(name))[1] = (select auth.uid())::text);

alter publication supabase_realtime add table public.family_photos;
