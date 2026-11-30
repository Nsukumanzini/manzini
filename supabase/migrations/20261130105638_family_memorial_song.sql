create table public.family_memorial_song (
  id integer primary key check (id = 1),
  recording_base64 text not null check (length(recording_base64) between 1 and 2000000)
);
alter table public.family_memorial_song enable row level security;
revoke all on public.family_memorial_song from public, anon, authenticated;
grant select on public.family_memorial_song to authenticated;
create policy "Active members can listen to the memorial song"
  on public.family_memorial_song for select to authenticated
  using ((select family_private.current_member_id()) is not null);
