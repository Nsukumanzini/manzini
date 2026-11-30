create or replace function family_private.memorial_object_exists(object_name text)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select family_private.is_organizer()
    and split_part(object_name, '/', 1) = (select auth.uid())::text
    and exists (
      select 1 from storage.objects o
      where o.bucket_id = 'family-memorial'
        and o.name = object_name
    );
$$;

revoke all on function family_private.memorial_object_exists(text)
  from public, anon, authenticated;
grant execute on function family_private.memorial_object_exists(text)
  to authenticated;
