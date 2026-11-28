# Manzini Family

A private Flutter app with a shared family chat, member directory, and
single-use invitations. Supabase handles sign-in, saved messages, member
permissions, and real-time updates. Vercel serves the web app.

## Invite your family

1. Open the family website with the organizer account.
2. Go to **Family → Invite family member**. Enter their name and email.
3. Choose **Copy invitation** and send it privately to that family member.
4. They open the website, choose **I have an invitation**, and enter the
   invited email, code, and a password. They can use **Sign in** on their
   other devices.

Codes expire after seven days, work once, and are replaced when the organizer
issues a new code for the same address. The app shows the latest 100 messages.
New messages arrive through Supabase Realtime, with periodic syncing as a fallback.

## Run locally

Use Flutter 3.50.1 and run `flutter pub get`. Without backend configuration,
`flutter run -d chrome` opens demo mode with sample data.

For the connected app, use the Supabase project URL and its **publishable**
key. Dart defines are included in the client build. Keep the Supabase
service role key in the Supabase Edge Functions runtime.

```sh
flutter run -d chrome \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY \
  --dart-define=FAMILY_WEB_URL=https://manzini-family.vercel.app
```

## Deploy or rebuild

The GitHub repository contains the Supabase migration, the `family-join`
Edge Function, and the Vercel build configuration. To recreate the backend in
a separate Supabase project, link the project with the Supabase CLI, run
`supabase db push`, and deploy `family-join` with `supabase functions deploy
family-join`. The function accepts a one-time invitation and creates a
Supabase Auth account. Supabase validates membership on each data request.

To bootstrap a new organizer, generate a 48-character random hexadecimal code
locally, compute its SHA-256 hash, and run the following in the Supabase SQL
editor. Keep the code private and put only the hash in SQL.

```sql
insert into family_private.invites(email, name, code_hash, can_invite, expires_at)
values ('organizer@example.com', 'Organizer', decode('SHA256_HEX', 'hex'),
        true, now() + interval '7 days');
```

The organizer joins at the website using that email and code.
For Vercel builds, set `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, and
`FAMILY_WEB_URL` in the project environment. The build script produces
`build/web`.

Android and iPhone builds use the same Dart defines. Use
`flutter build appbundle` for Android and `flutter build ipa` on macOS with
Xcode for iPhone. Native store distribution requires platform signing.
