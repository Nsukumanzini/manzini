create schema family_private;
revoke all on schema family_private from public;
grant usage on schema family_private to authenticated, service_role;

create table family_private.invites (
  email text primary key check (email = lower(email)),
  name text not null check (char_length(name) between 1 and 60),
  code_hash bytea not null,
  can_invite boolean not null default false,
  expires_at timestamptz not null
);
alter table family_private.invites enable row level security;
grant select on family_private.invites to service_role;

create table public.family_members (
  id bigint generated always as identity primary key,
  user_id uuid not null unique references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 60),
  can_invite boolean not null default false
);

create table public.family_messages (
  id bigint generated always as identity primary key,
  member_id bigint not null references public.family_members(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 2000 and body ~ '[^[:space:]]'),
  sent_at timestamptz not null default now()
);
create index family_messages_member_idx on public.family_messages(member_id);

alter table public.family_members enable row level security;
alter table public.family_messages enable row level security;
revoke all on public.family_members, public.family_messages from public, anon, authenticated;
grant select on public.family_members, public.family_messages to authenticated;
grant insert (member_id, body) on public.family_messages to authenticated;
grant usage on sequence public.family_messages_id_seq to authenticated;

-- These lookups bypass member RLS so the member read policy cannot recurse.
create function family_private.current_member_id() returns bigint
language sql stable security definer set search_path = ''
as $$
  select id from public.family_members where user_id = (select auth.uid());
$$;
revoke all on function family_private.current_member_id() from public, anon;
grant execute on function family_private.current_member_id() to authenticated;

create policy members_read on public.family_members for select to authenticated
  using ((select family_private.current_member_id()) is not null);
create policy messages_read on public.family_messages for select to authenticated
  using ((select family_private.current_member_id()) is not null);
create policy messages_create on public.family_messages for insert to authenticated
  with check (member_id = (select family_private.current_member_id()));

-- The invite is consumed in the same transaction that creates the Auth user.
create function family_private.enroll_user() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare approved family_private.invites%rowtype;
begin
  delete from family_private.invites
  where email = lower(new.email)
    and expires_at > now()
    and code_hash = extensions.digest(new.raw_user_meta_data ->> 'family_invite', 'sha256')
  returning * into approved;

  if not found then
    raise exception 'A valid family invitation is required';
  end if;

  insert into public.family_members (user_id, name, can_invite)
  values (new.id, approved.name, approved.can_invite);

  update auth.users
    set raw_user_meta_data = raw_user_meta_data - 'family_invite'
    where id = new.id;
  return new;
end;
$$;
revoke all on function family_private.enroll_user() from public, anon, authenticated;
create trigger enroll_family_user after insert on auth.users
for each row execute function family_private.enroll_user();

create function public.family_invite_valid(invite_email text, invite_code text) returns boolean
language sql stable security invoker set search_path = ''
as $$
  select exists (
    select 1 from family_private.invites
    where email = lower(invite_email) and expires_at > now()
      and code_hash = extensions.digest(invite_code, 'sha256')
  );
$$;
revoke all on function public.family_invite_valid(text, text) from public, anon, authenticated;
grant execute on function public.family_invite_valid(text, text) to service_role;

create function family_private.issue_invite(invite_email text, invite_name text) returns text
language plpgsql security definer set search_path = ''
as $$
declare
  recipient text := lower(trim(invite_email));
  display_name text := trim(invite_name);
  code text := encode(extensions.gen_random_bytes(24), 'hex');
begin
  if not exists (
    select 1 from public.family_members where user_id = (select auth.uid()) and can_invite
  ) then
    raise exception 'Only a family organizer can issue invitations' using errcode = '42501';
  end if;

  if recipient is null or char_length(recipient) > 254
      or recipient !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
      or display_name is null or char_length(display_name) not between 1 and 60 then
    raise exception 'Enter a name and a valid email address' using errcode = '22023';
  end if;

  if exists (select 1 from auth.users where lower(email) = recipient) then
    raise exception 'That email already has a family account' using errcode = '22023';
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
revoke all on function family_private.issue_invite(text, text) from public, anon;
grant execute on function family_private.issue_invite(text, text) to authenticated;

create function public.family_issue_invite(invite_email text, invite_name text) returns text
language sql security invoker set search_path = ''
as $$ select family_private.issue_invite(invite_email, invite_name); $$;
revoke all on function public.family_issue_invite(text, text) from public, anon;
grant execute on function public.family_issue_invite(text, text) to authenticated;

alter publication supabase_realtime add table public.family_messages, public.family_members;
