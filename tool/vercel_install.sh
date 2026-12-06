#!/usr/bin/env bash
# Vercel no trae Flutter: se descarga el SDK estable (con caché entre builds).
set -euo pipefail
if [ -d flutter ]; then
  (cd flutter && git pull --ff-only)
else
  git clone https://github.com/flutter/flutter.git --branch stable --depth 1
fi
flutter/bin/flutter config --enable-web --no-analytics
flutter/bin/flutter pub get
