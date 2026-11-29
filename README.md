# Manzini Family

A Flutter family gallery, group chat, and member directory. Supabase
handles account access, real-time updates, and private photo storage. Vercel
serves the web app.

## Use the family space

- Choose **Log in** with your family display name and password. The name is
  case-insensitive. Existing members use their current password.
- **Gallery** opens first. Choose **Add photo** to share a picture.
- Open the account menu and choose **Change profile photo** to update your avatar.
- **Chat** loads the latest 100 messages when you first open it.
- Share the app URL with family members. They choose **Register** and enter a
  nickname, date of birth, and password. A profile photo is optional.
  Anyone with the URL can register as a regular member.

## Notifications

Enable **More → Settings → Device notifications** in a supported browser. On
iPhone, add the web app to the Home Screen and open it from there before enabling
alerts. The app sends alerts for family and direct chat messages, new gallery
photos, and photo comments. The shared calendar summary is scheduled every day
at 8:00 AM South Africa time, including days with no events.

For an installed Android build, register `com.manzinifamily.manzini` in a
Firebase project and put its Android app configuration at
`android/app/google-services.json` before building. Enable the Firebase Cloud
Messaging API and add a service account with permission to send messages as the
`family_firebase_service_account` secret in Supabase Vault. Store the full
service-account JSON in Vault and keep it out of the app and repository. Build
and distribute the updated Android app, then enable **Device notifications**
from the app settings.

## Run locally

Use Flutter 3.50.1 and run `flutter pub get`.

For the connected app, use the Supabase project URL and its **publishable**
key. Dart defines are included in the client build. Keep service-role keys
in the Supabase Edge Functions runtime.

```sh
flutter run -d chrome \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
```

## Deploy or rebuild

Apply the migrations with `supabase db push`, then deploy the `family-login`
and `family-push` Edge Functions. The name-based entry point validates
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

The organizer uses **Log in** with their chosen name and starter password. For
Vercel, set `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`.
The build script produces `build/web`.

Android and iPhone use the same Dart defines. Build with
`flutter build appbundle` for Android or `flutter build ipa` on macOS with
Xcode for iPhone. Native store distribution requires platform signing.
