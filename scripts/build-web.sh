#!/usr/bin/env bash
set -euo pipefail

if [[ "${VERCEL_ENV:-development}" == production ]]; then
  echo "This test preview must not be built as a production deployment."
  exit 1
fi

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
"$flutter_bin" build web --no-pub --no-web-resources-cdn
