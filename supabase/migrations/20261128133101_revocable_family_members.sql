alter table public.family_members add column disabled_at timestamptz;

create or replace function family_private.current_member_id() returns bigint
language sql stable security definer set search_path = ''
as $$
  select id from public.family_members
  where user_id = (select auth.uid()) and disabled_at is null;
$$;

alter policy members_read on public.family_members
  using ((select family_private.current_member_id()) is not null and disabled_at is null);

alter policy messages_read on public.family_messages
  using ((select family_private.current_member_id()) is not null
    and exists (select 1 from public.family_members where id = family_messages.member_id));

alter policy family_photos_read on public.family_photos
  using ((select family_private.current_member_id()) is not null
    and exists (select 1 from public.family_members where id = family_photos.member_id));

alter policy family_objects_read on storage.objects
  using (bucket_id = 'family-photos'
    and (select family_private.current_member_id()) is not null
    and exists (select 1 from public.family_members
                where user_id::text = (storage.foldername(objects.name))[1]));

create or replace function public.family_login_target(login_name text, login_password text)
returns table (email text, pending boolean)
language sql stable security definer set search_path = ''
as $$
  select a.email::text, false
  from public.family_members m join auth.users a on a.id = m.user_id
  where lower(trim(m.name)) = lower(trim(login_name)) and m.disabled_at is null
  union all
  select i.email, true
  from family_private.invites i
  where lower(trim(i.name)) = lower(trim(login_name))
    and expires_at > now()
    and code_hash = extensions.digest(login_password, 'sha256')
    and not exists (select 1 from public.family_members m where lower(trim(m.name)) = lower(trim(login_name)))
  limit 1;
$$;
