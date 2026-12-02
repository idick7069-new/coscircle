#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
[[ $EUID == 0 && "$(hostname -s)" == coscircle-free-vm ]]
archive="${1:?Pass archive}"
expected="${2:?Pass SHA256}"
expected_server="${3:-229cb8bc2130a982d16e41ad0497cd1cc16500c85d52b4cff3764dca47ae8be2}"
expected_scraper="${4:-c9edcd208320b7c4b2af3cea91375680f750c5369bfa2b8a63f3a8c8958b18e7}"
[[ "$expected_server" =~ ^[a-f0-9]{64}$ && "$expected_scraper" =~ ^[a-f0-9]{64}$ ]] || exit 1
[[ "$archive" =~ ^/tmp/coscircle-venue-[0-9]+\.tar\.gz$ && "$expected" =~ ^[a-f0-9]{64}$ ]] || exit 1
[[ "$(sha256sum "$archive" | cut -d' ' -f1)" == "$expected" ]] || exit 1
exec 9>/run/lock/coscircle-api-deploy.lock
flock -n 9
old="$(readlink -f /opt/coscircle/api/current)"
[[ "$(sha256sum "$old/src/server.js" | cut -d' ' -f1)" == "$expected_server" ]]
[[ "$(sha256sum "$old/scripts/scrape-events.js" | cut -d' ' -f1)" == "$expected_scraper" ]]
backup="$(mktemp -d /var/backups/coscircle/venue-geocoding-XXXXXXXX)"
release="$(mktemp -d /opt/coscircle/api/releases/venue-geocoding-XXXXXXXX)"
printf '%s\n' "$old" > "$backup/previous-api"
printf '%s\n' "$release" > "$backup/release"
timeout 600 mysqldump --single-transaction --protocol=SOCKET --hex-blob --no-tablespaces coscircle 2>"$backup/dump.stderr" | gzip > "$backup/coscircle.sql.gz"
gzip -t "$backup/coscircle.sql.gz"
cp -a "$old/." "$release/"
tar -xzf "$archive" -C "$release" --no-same-owner
chown -R coscircle:coscircle "$release"
chmod 0755 "$release"
cd "$release"
node --check src/server.js
node --test src/*.test.js > "$backup/unit-tests.log" 2>&1
mysql coscircle < db/migrate_venue_geocoding.sql
switched=false
recover() {
  result=$?
  if [[ $result != 0 && "$switched" == true ]]; then
    ln -s "$old" /opt/coscircle/api/current.venue-rollback
    mv -Tf /opt/coscircle/api/current.venue-rollback /opt/coscircle/api/current
    systemctl restart coscircle-api
  fi
  printf 'Restricted backup: %s\nRelease: %s\n' "$backup" "$release"
  exit "$result"
}
trap recover EXIT
node --input-type=module - > "$backup/backfill.json" <<'JS'
import fs from 'node:fs';
import dotenv from 'dotenv';
Object.assign(process.env, dotenv.parse(fs.readFileSync('/etc/coscircle/api.env')));
const {createPool} = await import('./src/db.js');
const {backfillVenueLocations} = await import('./src/venue-geocoding.js');
const db = createPool();
try { console.log(JSON.stringify(await backfillVenueLocations(db))); }
catch { console.error('Venue backfill failed; details suppressed.'); process.exitCode=1; }
finally { await db.end(); }
JS
[[ "$(readlink -f /opt/coscircle/api/current)" == "$old" ]]
ln -s "$release" /opt/coscircle/api/current.venue-next
mv -Tf /opt/coscircle/api/current.venue-next /opt/coscircle/api/current
switched=true
systemctl restart coscircle-api
healthy=false
for n in {1..40}; do
  if curl -fsS --max-time 3 http://127.0.0.1:8080/api/health > "$backup/health.json" 2>/dev/null; then healthy=true; break; fi
  sleep 1
done
[[ "$healthy" == true ]]
curl -fsS --max-time 15 --resolve coscircle.app:443:127.0.0.1 https://coscircle.app/api/health > "$backup/https-health.json"
node deploy/gcp/verify-venue-geocoding.mjs > "$backup/production-qa.json"
cat "$backup/backfill.json"
cat "$backup/production-qa.json"
printf 'Published venue geocoding API.\n'
