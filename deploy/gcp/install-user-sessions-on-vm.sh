#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
archive=${1:?Pass sessions archive}
expected=${2:?Pass SHA256}
[[ $EUID == 0 && $(hostname -s) == coscircle-free-vm ]]
[[ $archive =~ ^/tmp/coscircle-sessions-[0-9]+\.tar\.gz$ && $expected =~ ^[a-f0-9]{64}$ ]]
printf '%s  %s\n' "$expected" "$archive" | sha256sum -c -
exec 9>/run/lock/coscircle-api-deploy.lock
flock -n 9
(( $(df --output=avail -B1 / | tail -1) > 1000000000 ))
current=/opt/coscircle/api/current
previous=$(readlink -f "$current")
[[ $previous == /opt/coscircle/api/releases/* ]]
backup=$(mktemp -d /var/backups/coscircle/sessions-XXXXXXXX)
release=$(mktemp -d /opt/coscircle/api/releases/sessions-XXXXXXXX)
stage=$(mktemp -d /tmp/coscircle-sessions-stage-XXXXXXXX)
printf '%s\n' "$previous" > "$backup/previous-api"
printf '%s\n' "$release" > "$backup/prepared-api"
cp -p /etc/coscircle/api.env "$backup/api.env"
systemctl cat coscircle-api > "$backup/service.txt"
stopped=false
published=false
candidate=''
qa=''
recover() {
 result=$?
 trap - EXIT
 if [[ -n $candidate ]]; then kill "$candidate" 2>/dev/null || true; fi
 if [[ $result != 0 && $stopped == true && $published == false ]]; then
  ln -s "$previous" "$current.sessions-recover"; mv -Tf "$current.sessions-recover" "$current"
  systemctl restart coscircle-api
  echo 'Restored previous API before publication; additive session tables retained.' >&2
 fi
 if [[ -n $qa && -f $qa ]]; then node "$qa" "$release" "$backup" cleanup > "$backup/cleanup.json" 2>"$backup/cleanup.stderr" || echo "QA cleanup needs attention: $backup" >&2; fi
 rm -rf "$stage"
 printf 'Root-only backup: %s\nPrepared API: %s\n' "$backup" "$release"
 exit "$result"
}
trap recover EXIT
trap 'printf "Sessions deployment failed at line %s\n" "$LINENO" >&2' ERR
dump() {
 timeout 180 mysqldump --single-transaction --protocol=SOCKET --routines --triggers --events --hex-blob --no-tablespaces coscircle 2>"$backup/$1.stderr" | gzip > "$backup/$1.sql.gz"
 gzip -t "$backup/$1.sql.gz"
}
dump before
echo 'Initial DB/config backup verified.'
tar -xzf "$archive" -C "$stage" --no-same-owner
(cd "$previous" && sha256sum -c "$stage/previous-files.sha256") > "$backup/source-preflight.txt"
cp -a "$previous/." "$release/"
cp -a "$stage/backend/src/." "$release/src/"
install -d -m 0755 "$release/test-support"
cp -a "$stage/backend/test-support/." "$release/test-support/"
install -m 0644 "$stage/backend/db/schema.sql" "$release/db/schema.sql"
install -m 0644 "$stage/backend/db/migrate_user_sessions.sql" "$release/db/migrate_user_sessions.sql"
install -m 0644 "$stage/deploy/gcp/verify-user-sessions-on-vm.mjs" "$release/scripts/verify-user-sessions-on-vm.mjs"
qa="$release/scripts/verify-user-sessions-on-vm.mjs"
chmod 0755 "$release"
for file in "$release"/src/*.js; do node --check "$file"; done
# Source-level legal-page tests need the repository layout; this staging tree is never served.
ln -s "$release/node_modules" "$stage/backend/node_modules"
cp -a "$previous/scripts" "$stage/backend/scripts"
(cd "$stage/backend" && nice -n 10 node --test --test-concurrency=1 src/*.test.js) > "$backup/tests.log" 2>&1
echo 'Candidate source checks and backend tests passed.'
node "$qa" "$previous" "$backup" prepare > "$backup/qa-prepared.log"
[[ $(readlink -f "$current") == "$previous" ]]
systemctl stop coscircle-api
stopped=true
dump cutover
node "$qa" "$previous" "$backup" snapshot > "$backup/snapshot-counts.json"
node --input-type=module - "$backup" "$release" <<'JS'
import fs from 'node:fs';
import {spawn,execFileSync} from 'node:child_process';
import {createRequire} from 'node:module';
const [backup,release]=process.argv.slice(2),require=createRequire(release+'/package.json');
const env=require('dotenv').parse(fs.readFileSync('/etc/coscircle/api.env'));
const uid=Number(execFileSync('id',['-u','coscircle'],{encoding:'utf8'}).trim()),gid=Number(execFileSync('id',['-g','coscircle'],{encoding:'utf8'}).trim());
const log=fs.openSync(backup+'/candidate.log','a',0o600);
const child=spawn(process.execPath,['src/server.js'],{cwd:release,uid,gid,env:{...process.env,...env,PORT:'18080',LISTEN_HOST:'127.0.0.1',BACKGROUND_JOBS_ENABLED:'false',EVENT_SCRAPER_ENABLED:'false'},stdio:['ignore',log,log],detached:true});
fs.writeFileSync(backup+'/candidate.pid',String(child.pid));child.unref();
JS
candidate=$(cat "$backup/candidate.pid")
ready() {
 for attempt in {1..35}; do
  if curl -fsS --max-time 3 "$1/api/health" > "$backup/$2-health.json" 2>/dev/null; then
   node -e 'const h=JSON.parse(require("fs").readFileSync(process.argv[1]));if(!h.ok||h.database!=="ok")process.exit(1)' "$backup/$2-health.json"
   return 0
  fi
  sleep 1
 done
 return 1
}
ready http://127.0.0.1:18080 candidate
node "$qa" "$release" "$backup" migration > "$backup/migration.log"
node "$qa" "$release" "$backup" verify http://127.0.0.1:18080 > "$backup/candidate-verification.log"
echo 'Migration and old-client candidate verification passed.'
kill "$candidate"; candidate=''
ln -s "$release" "$current.sessions-next"; mv -Tf "$current.sessions-next" "$current"
systemctl start coscircle-api
# New sessions may be issued after this point: never automatically roll back to the single-token API.
published=true
ready http://127.0.0.1:8080 production
node "$qa" "$release" "$backup" migration > "$backup/production-migration.log"
node "$qa" "$release" "$backup" verify http://127.0.0.1:8080 > "$backup/production-verification.log"
node "$qa" "$release" "$backup" firebase > "$backup/firebase-verification.log"
curl -fsS --max-time 20 --resolve coscircle.app:443:127.0.0.1 https://coscircle.app/api/health > "$backup/https-health.json"
node "$qa" "$release" "$backup" cleanup > "$backup/cleanup.json"
qa=''
cat "$backup/migration-verification.json" "$backup/production-verification.json" "$backup/firebase-verification.json" "$backup/cleanup.json"
printf '\nPublished API: %s\nPrevious API: %s\n' "$release" "$previous"
