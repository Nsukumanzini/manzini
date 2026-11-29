-- Auth inserts the user before applying admin app metadata. Use a short-lived
-- server receipt to authorize the insert and consume it in the same transaction.
create table family_private.registration_receipts (
  email text primary key,
  proof_hash bytea not null,
  expires_at timestamptz not null
);
alter table family_private.registration_receipts enable row level security;
revoke all on family_private.registration_receipts from public, anon, authenticated;
create index registration_receipts_expiry_idx on family_private.registration_receipts(expires_at);

create function public.family_prepare_registration(nickname text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  address text := encode(extensions.gen_random_bytes(24), 'hex') || '@manzini-family.example.com';
  proof text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  if nickname is null or char_length(trim(nickname)) not between 1 and 60 then
    raise exception 'Enter a valid nickname' using errcode = '22023';
  end if;
  if not public.family_registration_available(nickname) then return null; end if;

  delete from family_private.registration_receipts where expires_at <= now();
  insert into family_private.registration_receipts values (
    address, extensions.digest(proof, 'sha256'), now() + interval '90 seconds'
  );
  return jsonb_build_object('email', address, 'proof', proof);
end;
$$;
revoke all on function public.family_prepare_registration(text) from public, anon, authenticated;
grant execute on function public.family_prepare_registration(text) to service_role;

create or replace function family_private.enroll_user() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  approved family_private.invites%rowtype;
  nickname text := trim(new.raw_user_meta_data ->> 'family_nickname');
  birthday date := (new.raw_user_meta_data ->> 'family_birthday')::date;
  organizer boolean := false;
  new_member bigint;
begin
  delete from family_private.registration_receipts
  where email = lower(new.email) and expires_at > now()
    and proof_hash = extensions.digest(new.raw_user_meta_data ->> 'family_registration_receipt', 'sha256');

  if found then
    if nickname is null or char_length(nickname) not between 1 and 60 or birthday is null then
      raise exception 'Nickname and birth date are required' using errcode = '22023';
    end if;
    if not public.family_registration_available(nickname) then
      raise exception 'That nickname is already taken' using errcode = '23505';
    end if;
  else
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

  update auth.users set raw_user_meta_data = raw_user_meta_data - 'family_registration_receipt'
    - 'family_invite' - 'family_nickname' - 'family_birthday' where id = new.id;
  return new;
end;
$$;
