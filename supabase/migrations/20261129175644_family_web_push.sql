create extension if not exists pg_net with schema extensions;

create table family_private.push_subscriptions (
  endpoint text primary key,
  member_id bigint not null references public.family_members(id) on delete cascade,
  p256dh text not null,
  auth_secret text not null
);
create index push_subscriptions_member_idx on family_private.push_subscriptions(member_id);
alter table family_private.push_subscriptions enable row level security;
revoke all on family_private.push_subscriptions from public, anon, authenticated;

-- Browser subscription keys stay in a private schema.
create function family_private.set_push_subscription(address text, browser_key text, browser_auth text)
returns void language plpgsql security definer set search_path = ''
as $$
declare member bigint := (select family_private.current_member_id());
begin
  if member is null then raise exception 'Sign in to manage notifications' using errcode = '42501'; end if;
  if length(address) > 2000 or address !~ '^https://[^[:space:]]+$' then
    raise exception 'Invalid push endpoint' using errcode = '22023';
  end if;
  if browser_key is null and browser_auth is null then
    delete from family_private.push_subscriptions where endpoint = address and member_id = member;
  elsif browser_key is null or browser_auth is null
    or browser_key !~ '^[a-zA-Z0-9_-]{87}$' or browser_auth !~ '^[a-zA-Z0-9_-]{22}$' then
    raise exception 'Invalid browser keys' using errcode = '22023';
  else
    insert into family_private.push_subscriptions values (address, member, browser_key, browser_auth)
    on conflict (endpoint) do update set member_id = excluded.member_id,
      p256dh = excluded.p256dh, auth_secret = excluded.auth_secret;
  end if;
end;
$$;

create function family_private.push_enabled(address text) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from family_private.push_subscriptions
    where endpoint = address and member_id = (select family_private.current_member_id()));
$$;

create function family_private.push_public_key() returns text
language sql stable security definer set search_path = ''
as $$
  select decrypted_secret from vault.decrypted_secrets
  where name = 'family_push_public' and (select family_private.current_member_id()) is not null;
$$;

revoke all on function family_private.set_push_subscription(text,text,text),
  family_private.push_enabled(text), family_private.push_public_key() from public, anon;
grant execute on function family_private.set_push_subscription(text,text,text),
  family_private.push_enabled(text), family_private.push_public_key() to authenticated;

create function public.family_set_push(address text, browser_key text default null, browser_auth text default null)
returns void language sql security invoker set search_path = ''
as $$ select family_private.set_push_subscription(address, browser_key, browser_auth); $$;
create function public.family_push_enabled(address text) returns boolean
language sql stable security invoker set search_path = ''
as $$ select family_private.push_enabled(address); $$;
create function public.family_push_public_key() returns text
language sql stable security invoker set search_path = ''
as $$ select family_private.push_public_key(); $$;

revoke all on function public.family_set_push(text,text,text),
  public.family_push_enabled(text), public.family_push_public_key() from public, anon;
grant execute on function public.family_set_push(text,text,text),
  public.family_push_enabled(text), public.family_push_public_key() to authenticated;

-- Webhook deliveries contain a row ID and event type. Resolve recipients
-- inside the database and exclude the sender and disabled accounts.
create function public.family_push_delivery(kind text, entry bigint) returns jsonb
language sql stable security definer set search_path = ''
as $$
  with source as (
    select member_id as author, recipient_id as recipient from public.family_messages
      where kind = 'chats' and id = entry
    union all
    select member_id, null::bigint from public.family_photos
      where kind = 'gallery' and id = entry
  )
  select jsonb_build_object(
    'keys', (select jsonb_object_agg(name, decrypted_secret) from vault.decrypted_secrets
      where name in ('family_push_public','family_push_private','family_push_webhook')),
    'subscriptions', (select coalesce(jsonb_agg(jsonb_build_object(
      'endpoint', s.endpoint, 'keys', jsonb_build_object('p256dh', s.p256dh, 'auth', s.auth_secret))), '[]'::jsonb)
      from source as src join family_private.push_subscriptions s on s.member_id <> src.author
      join public.family_members m on m.id = s.member_id and m.disabled_at is null
      where src.recipient is null or src.recipient = s.member_id)
  );
$$;

create function public.family_remove_expired_push(address text, browser_auth text) returns void
language sql security definer set search_path = ''
as $$
  delete from family_private.push_subscriptions where endpoint = address and auth_secret = browser_auth;
$$;
revoke all on function public.family_push_delivery(text,bigint),
  public.family_remove_expired_push(text,text) from public, anon, authenticated;
grant execute on function public.family_push_delivery(text,bigint),
  public.family_remove_expired_push(text,text) to service_role;

create function family_private.queue_push() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  kind text := tg_argv[0];
  recipient bigint;
  webhook text;
  destination text;
begin
  if kind = 'chats' then recipient := new.recipient_id; end if;
  if not exists (
    select 1 from family_private.push_subscriptions
      where member_id <> new.member_id and (recipient is null or member_id = recipient)
  ) then return new; end if;
  select decrypted_secret into webhook from vault.decrypted_secrets where name = 'family_push_webhook';
  select decrypted_secret into destination from vault.decrypted_secrets where name = 'family_push_url';
  if webhook is not null and destination is not null then
    perform net.http_post(
      url := destination,
      headers := jsonb_build_object('Content-Type','application/json','X-Family-Webhook',webhook),
      body := jsonb_build_object('kind',kind,'entry',new.id),
      timeout_milliseconds := 15000
    );
  end if;
  return new;
exception when others then
  raise warning 'Could not queue family web push (%)', sqlstate;
  return new;
end;
$$;
revoke all on function family_private.queue_push() from public, anon, authenticated;
create trigger family_chat_push after insert on public.family_messages
for each row execute function family_private.queue_push('chats');
create trigger family_gallery_push after insert on public.family_photos
for each row execute function family_private.queue_push('gallery');

create function family_private.reset_push_devices() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.disabled_at is not null then
    delete from family_private.push_subscriptions where member_id = new.id;
  end if;
  return new;
end;
$$;
revoke all on function family_private.reset_push_devices() from public, anon, authenticated;
create trigger family_reset_push_devices after update of disabled_at on public.family_members
for each row execute function family_private.reset_push_devices();
