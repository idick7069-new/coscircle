#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"
flutter build web --release --target lib/booking_creator_main.dart --base-href=/official/creator/ --dart-define=API_BASE_URL=https://coscircle.app/api
python3 "$root/tools/website/package-booking-creator.py"
