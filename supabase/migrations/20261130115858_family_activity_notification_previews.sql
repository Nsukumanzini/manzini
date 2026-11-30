-- The activity screen uses caller permissions; the delivery worker uses its
-- existing service-only entry point and independently computes recipients.
create or replace function public.family_activity_preview(stream text, entry bigint)
returns jsonb language sql stable security invoker set search_path = ''
as $$
  with preview as (
    select a.name as title, coalesce(nullif(trim(m.body), ''),
      case m.attachment->>'kind'
        when 'image' then 'Sent a photo.'
        when 'voice' then 'Sent a voice note.'
        when 'video' then 'Sent a video.'
        else 'Sent an attachment.'
      end) as body
    from public.family_messages m join public.family_members a on a.id=m.member_id
    where m.id=entry and ((stream='family' and m.recipient_id is null)
      or (stream='direct:' || m.member_id and m.recipient_id is not null))
    union all
    select a.name || ' shared photos', coalesce(nullif(trim(p.caption),''), 'See the new photos in the family gallery.')
    from public.family_photos p join public.family_members a on a.id=p.member_id
    where stream='gallery' and p.id=entry
    union all
    select a.name || ' commented', c.body
    from public.family_photo_comments c join public.family_members a on a.id=c.member_id
    where stream='comments' and c.id=entry
    union all
    select case u.kind
      when 'event' then coalesce(e.title, 'New calendar event')
      when 'notice' then coalesce(n.title, u.label)
      when 'report' then 'Gallery report'
      when 'like' then coalesce(a.name || ' liked your photo', 'New photo like')
      when 'birthday' then 'Family birthday'
      else 'Family update'
    end, case u.kind
      when 'event' then case when e.event_day is not null
        then 'Family calendar · ' || to_char(e.event_day, 'FMDD Month YYYY')
        else u.label end
      when 'notice' then coalesce(n.body, 'Your family organizer posted a notice.')
      when 'report' then coalesce(r.reason, u.label)
      when 'like' then coalesce(nullif(trim(p.caption), ''), 'View your post in the gallery.')
      else u.label
    end
    from public.family_updates u
    left join public.family_members a on a.id=u.actor_id
    left join public.family_events e on u.kind='event' and e.id=u.source_id
    left join public.family_notices n on u.kind='notice' and n.id=u.source_id
    left join public.family_post_reports r on u.kind='report' and r.id=u.source_id
    left join public.family_photos p on u.kind='like' and p.id=u.source_id
    where stream='updates' and u.id=entry
  )
  select jsonb_build_object('title',left(title,100),'body',left(body,240)) from preview limit 1;
$$;
revoke all on function public.family_activity_preview(text,bigint) from public,anon;
grant execute on function public.family_activity_preview(text,bigint) to authenticated,service_role;

create or replace function public.family_push_delivery(kind text, entry bigint) returns jsonb
language sql stable security definer set search_path = ''
as $$
  with source as (
    select m.member_id as author,m.recipient_id as recipient,null::bigint as event_count,
      null::bigint as photo, null::text as update_kind,false as organizers
    from public.family_messages m where kind='chats' and m.id=entry
    union all
    select p.member_id,null,null,p.id,null,false from public.family_photos p where kind='gallery' and p.id=entry
    union all
    select c.member_id,null,null,c.photo_id,null,false from public.family_photo_comments c where kind='comments' and c.id=entry
    union all
    select u.actor_id,u.target_id,null,case when u.kind='like' then u.source_id end,u.kind,u.visibility='organizer'
      from public.family_updates u where kind='updates' and u.id=entry
    union all
    select null,null,(
      select count(*) from public.family_events e where e.event_day=date '2000-01-01'+entry::integer
    ) + (
      select count(*) from public.family_birthdays b join public.family_members m on m.id=b.member_id and m.disabled_at is null
      where family_private.birthday_in_year(extract(year from date '2000-01-01'+entry::integer)::integer,b.birth_month,b.birth_day)
        = date '2000-01-01'+entry::integer
    ),null,null,false where kind='calendar' and entry between 1 and 100000
  ), recipients as (
    select m.id from public.family_members m cross join source src where m.disabled_at is null
      and m.id is distinct from src.author and (src.recipient is null or src.recipient=m.id)
      and (not src.organizers or m.can_invite)
  ), android as (
    select d.token from family_private.android_push_devices d join recipients r on r.id=d.member_id
  )
  select jsonb_build_object(
    'keys',(select jsonb_object_agg(name,decrypted_secret) from vault.decrypted_secrets
      where name in ('family_push_public','family_push_private','family_push_webhook')
      or (name='family_firebase_service_account' and exists (select 1 from android))),
    'subscriptions',(select coalesce(jsonb_agg(jsonb_build_object('endpoint',s.endpoint,
      'keys',jsonb_build_object('p256dh',s.p256dh,'auth',s.auth_secret))),'[]'::jsonb)
      from family_private.push_subscriptions s join recipients r on r.id=s.member_id),
    'android',(select coalesce(jsonb_agg(token),'[]'::jsonb) from android),
    'payload',(select jsonb_strip_nulls(jsonb_build_object(
      'kind',kind,'id',entry,'photo',photo,'peer',case when kind='chats' and recipient is not null then author end,
      'eventCount',event_count,'updateKind',update_kind
    ) || coalesce(public.family_activity_preview(
      case when kind='chats' then
        case when recipient is null then 'family' else 'direct:' || author end
      else kind end, entry), '{}'::jsonb)) from source)
  );
$$;
