-- Keep the number shown on each photo card in sync without per-post count queries.
alter table public.family_photos
  add column comment_count integer not null default 0 check (comment_count >= 0);

update public.family_photos p
set comment_count = (
  select count(*)::integer
  from public.family_photo_comments c
  where c.photo_id = p.id
);

create function family_private.sync_photo_comment_count() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    update public.family_photos set comment_count = comment_count + 1
      where id = new.photo_id;
  elsif tg_op = 'DELETE' then
    update public.family_photos set comment_count = greatest(comment_count - 1, 0)
      where id = old.photo_id;
  end if;
  return coalesce(new, old);
end;
$$;
revoke all on function family_private.sync_photo_comment_count() from public, anon, authenticated;

create trigger family_photo_comment_count
after insert or delete on public.family_photo_comments
for each row execute function family_private.sync_photo_comment_count();

-- The existing 06:00 Africa/Johannesburg cron job also calls this function.
create table family_private.birthday_notification_runs (
  member_id bigint not null references public.family_members(id) on delete cascade,
  birthday_year integer not null,
  reminder text not null check (reminder in ('week', 'today')),
  primary key (member_id, birthday_year, reminder)
);
alter table family_private.birthday_notification_runs enable row level security;
revoke all on family_private.birthday_notification_runs from public, anon, authenticated;

alter table public.family_updates drop constraint family_updates_kind_check;
alter table public.family_updates add constraint family_updates_kind_check
  check (kind in ('like', 'event', 'notice', 'report', 'birthday'));

create function family_private.queue_birthday_reminders() returns void
language plpgsql security definer set search_path = ''
as $$
declare
  local_today date := (now() at time zone 'Africa/Johannesburg')::date;
  target record;
  birthday_date date;
  reminder_kind text;
begin
  for target in
    select b.member_id, b.birth_month, b.birth_day, m.name
    from public.family_birthdays b
    join public.family_members m on m.id = b.member_id
    where m.disabled_at is null
  loop
    birthday_date := family_private.birthday_in_year(
      extract(year from local_today)::integer,
      target.birth_month::integer,
      target.birth_day::integer
    );
    reminder_kind := case
      when birthday_date = local_today then 'today'
      when birthday_date = local_today + 7 then 'week'
      else null
    end;
    if reminder_kind is null then
      continue;
    end if;

    insert into family_private.birthday_notification_runs(member_id, birthday_year, reminder)
    values (target.member_id, extract(year from local_today)::integer, reminder_kind)
    on conflict do nothing;
    if not found then
      continue;
    end if;

    insert into public.family_updates(kind, actor_id, visibility, source_id, label)
    values (
      'birthday',
      target.member_id,
      'family',
      target.member_id,
      case reminder_kind
        when 'today' then 'Today is ' || target.name || '’s birthday!'
        else target.name || '’s birthday is one week away'
      end
    );
  end loop;
end;
$$;
revoke all on function family_private.queue_birthday_reminders() from public, anon, authenticated;

create or replace function family_private.queue_daily_calendar() returns void
language plpgsql security definer set search_path = ''
as $$
declare
  calendar_day date := (now() at time zone 'Africa/Johannesburg')::date;
begin
  if exists (select 1 from family_private.push_subscriptions)
     or exists (select 1 from family_private.android_push_devices) then
    insert into family_private.calendar_push_runs values (calendar_day) on conflict do nothing;
    if found and family_private.enqueue_push('calendar', calendar_day - date '2000-01-01') is null then
      raise exception 'Family notification webhook is unavailable';
    end if;
  end if;
  perform family_private.queue_birthday_reminders();
end;
$$;
