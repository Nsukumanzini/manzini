-- Open enrollment always creates a regular member. The trusted Auth API can
-- set app metadata; the public client can only set user metadata.
create function public.family_registration_available(nickname text) returns boolean
language sql stable security definer set search_path = ''
as $$
  select not exists (
    select 1 from public.family_members m where lower(trim(m.name)) = lower(trim(nickname))
  ) and not exists (
    select 1 from family_private.invites i where i.can_invite and lower(trim(i.name)) = lower(trim(nickname))
  );
$$;
revoke all on function public.family_registration_available(text) from public, anon, authenticated;
grant execute on function public.family_registration_available(text) to service_role;

create or replace function family_private.enroll_user() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  approved family_private.invites%rowtype;
  nickname text := trim(new.raw_user_meta_data ->> 'family_nickname');
  birthday date := (new.raw_user_meta_data ->> 'family_birthday')::date;
  self_registration boolean := new.raw_app_meta_data @> '{"family_self_registration":true}'::jsonb;
  organizer boolean := false;
  new_member bigint;
begin
  if self_registration then
    if nickname is null or char_length(nickname) not between 1 and 60 or birthday is null then
      raise exception 'Nickname and birth date are required' using errcode = '22023';
    end if;
    if not public.family_registration_available(nickname) then
      raise exception 'That nickname is already taken' using errcode = '23505';
    end if;
  else
    -- Preserve the reserved organizer's existing starter credential.
    delete from family_private.invites
    where email = lower(new.email) and can_invite and expires_at > now()
      and code_hash = extensions.digest(new.raw_user_meta_data ->> 'family_invite', 'sha256')
    returning * into approved;
    if not found then raise exception 'Registration must go through the family app'; end if;
    nickname := approved.name;
    organizer := true;
  end if;

  insert into public.family_members (user_id, name, can_invite)
    values (new.id, nickname, organizer) returning id into new_member;

  if birthday is not null then
    insert into public.family_profiles values (new_member, birthday);
  end if;

  update auth.users set
    raw_app_meta_data = raw_app_meta_data - 'family_self_registration',
    raw_user_meta_data = raw_user_meta_data - 'family_invite' - 'family_nickname' - 'family_birthday'
    where id = new.id;
  return new;
end;
$$;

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
  where i.can_invite and lower(trim(i.name)) = lower(trim(login_name))
    and i.expires_at > now()
    and i.code_hash = extensions.digest(login_password, 'sha256')
    and not exists (select 1 from public.family_members m where lower(trim(m.name)) = lower(trim(login_name)))
  limit 1;
$$;

revoke execute on function public.family_issue_named_invite(text),
  public.family_issue_invite(text,text), family_private.issue_invite(text,text) from authenticated;
