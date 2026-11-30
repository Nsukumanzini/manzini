create or replace function family_private.android_push_device(address text, enabled boolean) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare member bigint := (select family_private.current_member_id());
begin
  if member is null then raise exception 'Sign in to manage notifications' using errcode = '42501'; end if;
  -- Firebase registration tokens are opaque. Bound their size separately
  -- because PostgreSQL rejects regex repetition counts greater than 255.
  if address is null or octet_length(address) not between 20 and 2048
    or address collate "C" !~ '^[!-~]+$' then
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
