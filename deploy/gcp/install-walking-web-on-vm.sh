#!/usr/bin/env bash
set -Eeuo pipefail
archive="${1:?Pass uploaded Web archive}"
expected="${2:?Pass expected main.dart.js SHA256}"
[[ "$archive" =~ ^/tmp/coscircle-user-web-[0-9]+\.tar\.gz$ && "$expected" =~ ^[a-f0-9]{64}$ ]] || exit 1
exec 9>/run/lock/coscircle-api-deploy.lock
flock -n 9
current=/var/www/coscircle/current
previous="$(readlink -f "$current")"
api="$(readlink -f /opt/coscircle/api/current)"
[[ -L "$current" && "$previous" == /var/www/coscircle/releases/* && -f "$previous/app/main.dart.js" ]] || exit 1
(( $(df --output=avail -B1 / | tail -1) > 300000000 )) || { echo 'Insufficient free disk space for Web deployment' >&2; exit 1; }
previous_hash="$(sha256sum "$previous/app/main.dart.js" "$previous/privacy.html")"
release="$(mktemp -d /var/www/coscircle/releases/user-web-XXXXXXXX)"
staging="$(mktemp -d /tmp/coscircle-user-web-stage-XXXXXXXX)"
switched=false
recover() {
  result=$?
  if [[ "$result" != 0 && "$switched" == true ]]; then
    ln -s "$previous" "${current}.user-web-rollback"
    mv -Tf "${current}.user-web-rollback" "$current"
    echo "Restored previous Web App: $previous" >&2
  fi
  rm -rf "$staging"
  exit "$result"
}
trap recover EXIT

tar -xzf "$archive" -C "$staging" --no-same-owner
[[ "$(sha256sum "$staging/app/main.dart.js" | cut -d ' ' -f 1)" == "$expected" ]]
test -f "$staging/app/assets/assets/mimi/cute-v1/portrait.png"
grep -q '<base href="/app/">' "$staging/app/index.html"
# Website assets are immutable; preserve them without duplicating large downloads.
cp -al "$previous/." "$release/"
rm -rf "$release/app"
cp -a "$staging/app" "$release/app"
if [[ -f /etc/coscircle/web-maps.json ]]; then
  # Browser credential is intentionally public and restricted by referrer/API.
  # Keep it out of Git/build archives and carry it into every future Web release.
  python3 - /etc/coscircle/web-maps.json "$release/app/maps-config.json" <<'PY'
import json,re,sys
from pathlib import Path
config=json.loads(Path(sys.argv[1]).read_text())
assert re.fullmatch(r'AIza[\w-]+',config['apiKey'])
p=Path(sys.argv[2]);p.write_text(json.dumps({'apiKey':config['apiKey']}));p.chmod(0o644)
PY
fi
test -f "$staging/privacy.html"
grep -q '你主動查詢步行路線時' "$staging/privacy.html"
# Unlink before replacing a shared immutable file.
rm -f "$release/privacy.html"
install -m 0644 "$staging/privacy.html" "$release/privacy.html"
chmod -R a+rX "$release"
[[ "$(readlink -f "$current")" == "$previous" && "$(readlink -f /opt/coscircle/api/current)" == "$api" ]] || exit 1
if [[ -f /usr/local/lib/coscircle/precompress-public.py ]]; then
  python3 /usr/local/lib/coscircle/precompress-public.py "$release"
fi
[[ "$(sha256sum "$previous/app/main.dart.js" "$previous/privacy.html")" == "$previous_hash" ]]
ln -s "$release" "${current}.user-web-next"
mv -Tf "${current}.user-web-next" "$current"
switched=true
curl -fsS --max-time 20 --resolve coscircle.app:443:127.0.0.1 https://coscircle.app/app/main.dart.js -o "$staging/served-main.dart.js"
[[ "$(sha256sum "$staging/served-main.dart.js" | cut -d ' ' -f 1)" == "$expected" ]]
for page in /app/ /app/flutter_bootstrap.js /app/assets/assets/mimi/cute-v1/portrait.png /app/assets/assets/brand/coscircle-mark.png /android-testing.html; do
  curl -fsS --max-time 15 --resolve coscircle.app:443:127.0.0.1 "https://coscircle.app$page" -o /dev/null
done
curl -fsS --max-time 10 http://127.0.0.1:8080/api/health
[[ "$(readlink -f /opt/coscircle/api/current)" == "$api" ]]
printf '\nPublished Web App: %s\nPrevious release retained: %s\n' "$release" "$previous"
