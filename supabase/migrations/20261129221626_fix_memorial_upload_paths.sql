alter table public.family_memorial_photos
  drop constraint if exists family_memorial_photos_object_path_check;

alter table public.family_memorial_photos
  add constraint family_memorial_photos_object_path_check
  check (object_path ~ '^[0-9a-f-]{36}/[0-9a-f]{32}[.](jpg|png|webp)$');

drop policy if exists memorial_organizers_upload on storage.objects;

create policy memorial_organizers_upload on storage.objects
  for insert to authenticated with check (
    bucket_id = 'family-memorial'
    and (select family_private.is_organizer())
    and split_part(name, '/', 1) = (select auth.uid())::text
    and name ~ '^[0-9a-f-]{36}/[0-9a-f]{32}[.](jpg|png|webp)$'
  );
