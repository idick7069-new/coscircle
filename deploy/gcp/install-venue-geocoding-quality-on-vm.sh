#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
[[ $EUID == 0 && "$(hostname -s)" == coscircle-free-vm ]]
archive="${1:?Pass archive}"
expected="${2:?Pass SHA256}"
[[ "$archive" =~ ^/tmp/coscircle-venue-quality-[0-9]+\.tar\.gz$ && "$expected" =~ ^[a-f0-9]{64}$ ]]
[[ "$(sha256sum "$archive" | cut -d' ' -f1)" == "$expected" ]]
exec 9>/run/lock/coscircle-api-deploy.lock
flock -n 9
old="$(readlink -f /opt/coscircle/api/current)"
[[ "$(sha256sum "$old/src/server.js" | cut -d' ' -f1)" == 8fe9c53f998832d90457a201b17a75310d3ad6530db3502579e3dd5bcc67d3b0 ]]
backup="$(mktemp -d /var/backups/coscircle/venue-quality-XXXXXXXX)"
release="$(mktemp -d /opt/coscircle/api/releases/venue-quality-XXXXXXXX)"
printf '%s\n' "$old" > "$backup/previous-api"
printf '%s\n' "$release" > "$backup/release"
web="$(readlink -f /var/www/coscircle/current)"
printf '%s\n' "$web" > "$backup/web-unchanged"
timeout 600 mysqldump --single-transaction --protocol=SOCKET --hex-blob --no-tablespaces coscircle events venue_geocodes venue_geocode_usage source_sync_runs 2>"$backup/dump.stderr" | gzip > "$backup/venue-tables.sql.gz"
gzip -t "$backup/venue-tables.sql.gz"
cp -a "$old/." "$release/"
tar -xzf "$archive" -C "$release" --no-same-owner
chown -R coscircle:coscircle "$release"
chmod 0755 "$release"
cd "$release"
node --check src/venue-geocoding.js
node --test src/*.test.js > "$backup/unit-tests.log" 2>&1
switched=false
recover() {
  result=$?
  if [[ $result != 0 && "$switched" == true ]]; then
    ln -s "$old" /opt/coscircle/api/current.venue-quality-rollback
    mv -Tf /opt/coscircle/api/current.venue-quality-rollback /opt/coscircle/api/current
    systemctl restart coscircle-api
  fi
  printf 'Restricted backup: %s\nRelease: %s\n' "$backup" "$release"
  exit "$result"
}
trap recover EXIT
node --input-type=module - "$backup" "$old" > "$backup/backfill-summary.json" <<'JS'
import fs from 'node:fs';
import {pathToFileURL} from 'node:url';
import dotenv from 'dotenv';
Object.assign(process.env, dotenv.parse(fs.readFileSync('/etc/coscircle/api.env')));
const {createPool} = await import('./src/db.js');
const {ensureVenueGeocodingSchema,backfillVenueLocations,geocodingConfig} = await import('./src/venue-geocoding.js');
const {venueGeocodingReport} = await import('./src/venue-geocoding-report.js');
const [backup,old] = process.argv.slice(2);
const {venueQuery: oldQuery} = await import(pathToFileURL(old+'/src/venue-geocoding.js'));
const db = createPool();
try {
  await ensureVenueGeocodingSchema(db);
  const [[sourceBefore]]=await db.query('SELECT COUNT(*) AS count FROM source_sync_runs');
  const [eventsBefore]=await db.query('SELECT * FROM events ORDER BY id');
  const before=await venueGeocodingReport(db,oldQuery);
  fs.writeFileSync(backup+'/before.json',JSON.stringify(before,null,2),{mode:0o600});
  const config=geocodingConfig();
  if (!config) throw new Error('configuration unavailable');
  // One bounded recovery pass; the persisted automatic daily limit stays unchanged.
  const result=await backfillVenueLocations(db,{config:{...config,dailyLimit:150}});
  const after=await venueGeocodingReport(db);
  fs.writeFileSync(backup+'/after.json',JSON.stringify(after,null,2),{mode:0o600});
  const [[sourceAfter]]=await db.query('SELECT COUNT(*) AS count FROM source_sync_runs');
  const [eventsAfter]=await db.query('SELECT * FROM events ORDER BY id');
  if(sourceBefore.count!==sourceAfter.count || JSON.stringify(eventsBefore)!==JSON.stringify(eventsAfter)) throw new Error('source data changed during backfill');
  console.log(JSON.stringify({result,before:{resolved:before.resolvedEvents,unresolved:before.unresolvedEvents},after:{resolved:after.resolvedEvents,unresolved:after.unresolvedEvents,reasons:after.reasons},eventRowsUnchanged:true,sourceRunsUnchanged:true,automaticDailyLimit:config.dailyLimit}));
} catch {
  console.error('Venue recovery failed; provider bodies and credentials are hidden.');process.exitCode=1;
} finally {await db.end();}
JS
[[ "$(readlink -f /opt/coscircle/api/current)" == "$old" ]]
ln -s "$release" /opt/coscircle/api/current.venue-quality-next
mv -Tf /opt/coscircle/api/current.venue-quality-next /opt/coscircle/api/current
switched=true
systemctl restart coscircle-api
healthy=false
for n in {1..40}; do
  if curl -fsS --max-time 3 http://127.0.0.1:8080/api/health > "$backup/health.json" 2>/dev/null; then healthy=true; break; fi
  sleep 1
done
[[ "$healthy" == true ]]
node deploy/gcp/verify-venue-geocoding.mjs > "$backup/production-qa.json"
[[ "$(readlink -f /var/www/coscircle/current)" == "$web" ]]
curl -fsS --max-time 15 --resolve coscircle.app:443:127.0.0.1 https://coscircle.app/api/health > "$backup/https-health.json"
cat "$backup/backfill-summary.json"
cat "$backup/production-qa.json"
printf 'Published verified venue geocoding recovery.\n'
