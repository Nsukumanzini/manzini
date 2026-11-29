alter table public.family_photos add column if not exists client_id uuid;
create unique index if not exists family_photos_member_client_id_key
  on public.family_photos(member_id, client_id) where client_id is not null;
grant insert (client_id) on public.family_photos to authenticated;
