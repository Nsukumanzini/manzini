-- Auth can reapply user metadata when it creates the identity after enrollment.
-- Keep transient enrollment material out of both Auth surfaces.
create function family_private.strip_enrollment_metadata() returns trigger
language plpgsql set search_path = ''
as $$
declare
  keys text[] := array['family_registration_receipt','family_invite','family_nickname','family_birthday'];
begin
  if tg_table_name = 'users' then
    new.raw_user_meta_data := new.raw_user_meta_data - keys;
  else
    new.identity_data := new.identity_data - keys;
  end if;
  return new;
end;
$$;
revoke all on function family_private.strip_enrollment_metadata() from public, anon, authenticated;

create trigger strip_family_user_metadata before update of raw_user_meta_data on auth.users
for each row execute function family_private.strip_enrollment_metadata();
create trigger strip_family_identity_metadata before insert or update of identity_data on auth.identities
for each row execute function family_private.strip_enrollment_metadata();

update auth.users set raw_user_meta_data = raw_user_meta_data
where raw_user_meta_data ?| array['family_registration_receipt','family_invite','family_nickname','family_birthday'];
update auth.identities set identity_data = identity_data
where identity_data ?| array['family_registration_receipt','family_invite','family_nickname','family_birthday'];
