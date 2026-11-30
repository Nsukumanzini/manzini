alter policy memorial_organizers_publish on public.family_memorial_photos
with check (
  (select family_private.is_organizer())
  and organizer_id = (select family_private.current_member_id())
  and split_part(object_path, '/', 1) = (select auth.uid())::text
  and family_private.memorial_object_exists(object_path)
);
