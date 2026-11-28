# Manzini Family

A Flutter app for a single, invite-only family. It includes a home dashboard,
group chat, a family directory, original cartoon artwork, and animated splash
and screen transitions. The layout adapts to web, iPhone, and Android.

## Try the demo

Install Flutter 3.50.1 or newer, then run:

```sh
flutter pub get
flutter run -d chrome
```

Choose **Explore demo**. Demo messages use fictional names and reset when you exit.

## Run a private family space

The Python 3.10+ API uses SQLite and needs no external packages. Run the
following commands from the repository root:

```sh
export MANZINI_DATABASE="$PWD/family.sqlite3"
python3 server/app.py invite "Family member name" member@example.com
flutter build web --no-web-resources-cdn --dart-define=MANZINI_API_URL=same-origin
python3 server/app.py serve --port 8000 --web-root build/web
```

Open http://127.0.0.1:8000. Choose **I have an invitation** and enter the
invited email, the printed code, and a password. Each code expires after
seven days and can be used once. Run the invite command for each family
member and share their code privately. If a code expires before it is used,
rerun the same command to issue a new one.

The chat displays the latest 100 messages and checks for new messages every
four seconds while the app is open. SQLite retains messages across server
restarts. Point `MANZINI_DATABASE` at persistent storage and back it up.

## Build for phones

Put the API behind an HTTPS reverse proxy with request size and rate limits
on sign-in and invitation endpoints before exposing it to the internet. Keep
the SQLite file and backups outside the public web root. Serve the web app and
API from the same origin, or pass the exact separate web origin using
`serve --allow-origin https://family.example.com`.

Use the public HTTPS address of your API in each mobile build:

```sh
flutter build appbundle --dart-define=MANZINI_API_URL=https://family.example.com
flutter build ipa --dart-define=MANZINI_API_URL=https://family.example.com
```

Android requires the Android SDK and release signing. iPhone builds require
macOS, Xcode, and Apple signing. Mobile toolchain setup is documented by
[Flutter](https://docs.flutter.dev/get-started/install).

This repository contains the application and API. Production hosting, signing,
and distribution are configured separately. Chat access is restricted to
invited members. The server can read stored messages.
