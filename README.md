# Manzini Family

A private Flutter family gallery, group chat, and member directory. Supabase
handles account access, real-time updates, and private photo storage. Vercel
serves the web app.

## Use the family space

- Sign in with your family display name and password. The name is
  case-insensitive. Existing members use their current password.
- **Gallery** opens first. Choose **Add photo** to share a picture.
- Open the account menu and choose **Change profile photo** to update your avatar.
- **Chat** loads the latest 100 messages when you first open it.
- To add someone, an organizer opens **Family → Add family member**, enters a
  unique name, and shares the generated password privately. The family
  member has seven days to use it for their first sign-in. They use the same
  name and password on later visits.

## Run locally

Use Flutter 3.50.1 and run `flutter pub get`. Without backend configuration,
`flutter run -d chrome` opens demo mode with sample members and messages.

For the connected app, use the Supabase project URL and its **publishable**
key. Dart defines are included in the client build. Keep service-role keys
in the Supabase Edge Functions runtime.

```sh
flutter run -d chrome \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY \
  --dart-define=FAMILY_WEB_URL=https://manzini-family.vercel.app
```

## Deploy or rebuild

Apply the migrations with `supabase db push`, then deploy the `family-login`
and `family-join` Edge Functions. The name-based entry point validates
passwords with Supabase Auth. Gallery images and avatars are served using
short-lived signed URLs from the private `family-photos` bucket.

To bootstrap a new organizer, generate a 48-character random hexadecimal
password locally, compute its SHA-256 hash, and run the following in the
Supabase SQL editor. Keep the password private and put only the hash in SQL.

```sql
insert into family_private.invites(email, name, code_hash, can_invite, expires_at)
values ('organizer@example.com', 'Organizer', decode('SHA256_HEX', 'hex'),
        true, now() + interval '7 days');
```

The organizer enters the chosen name and password at sign-in. For Vercel,
set `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, and `FAMILY_WEB_URL`.
The build script produces `build/web`.

Android and iPhone use the same Dart defines. Build with
`flutter build appbundle` for Android or `flutter build ipa` on macOS with
Xcode for iPhone. Native store distribution requires platform signing.
