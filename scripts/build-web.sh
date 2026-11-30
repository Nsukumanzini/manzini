#!/usr/bin/env bash
set -euo pipefail

: "${SUPABASE_URL:?Set the Supabase project URL}"
: "${SUPABASE_PUBLISHABLE_KEY:?Set the Supabase publishable key}"

if command -v flutter >/dev/null; then
  flutter_bin=flutter
else
  sdk_dir="$(mktemp -d)"
  trap 'rm -rf "$sdk_dir"' EXIT
  git clone --quiet --depth 1 --branch 3.50.1 https://github.com/flutter/flutter.git "$sdk_dir/flutter"
  flutter_bin="$sdk_dir/flutter/bin/flutter"
fi

export FLUTTER_SUPPRESS_ANALYTICS=true
"$flutter_bin" pub get --enforce-lockfile
"$flutter_bin" build web --no-pub --no-web-resources-cdn \
  --dart-define="SUPABASE_URL=$SUPABASE_URL" \
  --dart-define="SUPABASE_PUBLISHABLE_KEY=$SUPABASE_PUBLISHABLE_KEY"

build_id="${VERCEL_GIT_COMMIT_SHA:-$(git rev-parse --short HEAD)}"
sed -i "s/__MANZINI_BUILD__/${build_id}/g" build/web/index.html
