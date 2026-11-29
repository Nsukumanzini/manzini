-- Keep unpublished or deleted media visible only to its uploader for cleanup.
create index family_photos_extra_paths_idx on public.family_photos using gin(extra_paths);
alter policy family_objects_read on storage.objects using (
  bucket_id = 'family-photos' and (select family_private.current_member_id()) is not null
  and (
    (storage.foldername(objects.name))[1] = (select auth.uid())::text
    or exists (select 1 from public.family_members m where m.avatar_path = objects.name)
    or exists (select 1 from public.family_photos p
      where p.object_path = objects.name or p.extra_paths @> array[objects.name])
  )
);
alter policy chat_attachments_read on storage.objects using (
  bucket_id='family-chat' and (select family_private.current_member_id()) is not null
  and ((storage.foldername(objects.name))[1]=(select auth.uid())::text
    or exists (select 1 from public.family_messages m
      where m.attachment is not null and m.attachment->>'path'=objects.name))
);
