create policy chat_attachments_update_own on storage.objects
  for update to authenticated
  using (
    bucket_id = 'family-chat'
    and (select family_private.current_member_id()) is not null
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'family-chat'
    and (select family_private.current_member_id()) is not null
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and name ~ ('^' || (select auth.uid())::text || '/[a-f0-9]{32}$')
  );
