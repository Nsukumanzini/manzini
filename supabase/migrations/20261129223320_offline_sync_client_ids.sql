alter table public.family_messages add column if not exists client_id uuid;
create unique index if not exists family_messages_member_client_id_key
  on public.family_messages(member_id, client_id) where client_id is not null;
grant insert (client_id) on public.family_messages to authenticated;

alter table public.family_photo_comments add column if not exists client_id uuid;
create unique index if not exists family_photo_comments_member_client_id_key
  on public.family_photo_comments(member_id, client_id) where client_id is not null;
grant insert (client_id) on public.family_photo_comments to authenticated;

alter table public.family_events add column if not exists client_id uuid;
create unique index if not exists family_events_member_client_id_key
  on public.family_events(member_id, client_id) where client_id is not null;
grant insert (client_id) on public.family_events to authenticated;

alter table public.family_photos add column if not exists client_id uuid;
create unique index if not exists family_photos_member_client_id_key
  on public.family_photos(member_id, client_id) where client_id is not null;
grant insert (client_id) on public.family_photos to authenticated;
