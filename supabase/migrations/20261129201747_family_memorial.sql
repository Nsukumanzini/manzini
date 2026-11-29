create table public.family_memorial_photos (
  id bigint generated always as identity primary key,
  object_path text not null unique check (
    object_path ~ '^[0-9a-f-]{36}/[0-9a-f]{32}\.(jpg|png|webp)$'
  ),
  organizer_id bigint references public.family_members(id) on delete set null,
  created_at timestamptz not null default now()
);

alter table public.family_memorial_photos enable row level security;
revoke all on public.family_memorial_photos from public, anon, authenticated;
grant select, delete on public.family_memorial_photos to authenticated;
grant insert (object_path, organizer_id) on public.family_memorial_photos to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('family-memorial', 'family-memorial', false, 12582912,
        array['image/jpeg', 'image/png', 'image/webp']);

create policy memorial_members_read on public.family_memorial_photos
  for select to authenticated using ((select family_private.current_member_id()) is not null);

create policy memorial_organizers_read_files on storage.objects
  for select to authenticated using (
    bucket_id = 'family-memorial' and (select family_private.is_organizer())
  );

create policy memorial_members_read_published_files on storage.objects
  for select to authenticated using (
    bucket_id = 'family-memorial'
    and (select family_private.current_member_id()) is not null
    and exists (
      select 1 from public.family_memorial_photos where object_path = storage.objects.name
    )
  );

create policy memorial_organizers_upload on storage.objects
  for insert to authenticated with check (
    bucket_id = 'family-memorial'
    and (select family_private.is_organizer())
    and split_part(name, '/', 1) = (select auth.uid())::text
    and name ~ '^[0-9a-f-]{36}/[0-9a-f]{32}\.(jpg|png|webp)$'
  );

create policy memorial_organizers_publish on public.family_memorial_photos
  for insert to authenticated with check (
    (select family_private.is_organizer())
    and organizer_id = (select family_private.current_member_id())
    and split_part(object_path, '/', 1) = (select auth.uid())::text
    and exists (
      select 1 from storage.objects
      where bucket_id = 'family-memorial' and name = object_path
    )
  );

create policy memorial_organizers_remove on public.family_memorial_photos
  for delete to authenticated using ((select family_private.is_organizer()));

create policy memorial_organizers_remove_files on storage.objects
  for delete to authenticated using (
    bucket_id = 'family-memorial'
    and (select family_private.is_organizer())
    and not exists (
      select 1 from public.family_memorial_photos where object_path = storage.objects.name
    )
  );

alter publication supabase_realtime add table public.family_memorial_photos;
