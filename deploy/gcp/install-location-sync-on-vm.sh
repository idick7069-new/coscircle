#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
archive=${1:?Pass location sync archive}
expected=${2:?Pass archive SHA256}
[[ $EUID == 0 && $(hostname -s) == coscircle-free-vm ]]
[[ $archive =~ ^/tmp/coscircle-location-sync-[0-9]+\.tar\.gz$ && $expected =~ ^[a-f0-9]{64}$ ]]
printf '%s  %s\n' "$expected" "$archive" | sha256sum -c -
exec 9>/run/lock/coscircle-api-deploy.lock
flock -n 9
(( $(df --output=avail -B1 / | tail -1) > 1000000000 ))
api=/opt/coscircle/api/current
old=$(readlink -f "$api")
[[ $old == /opt/coscircle/api/releases/* ]]
backup=$(mktemp -d /var/backups/coscircle/location-sync-XXXXXXXX)
release=$(mktemp -d /opt/coscircle/api/releases/location-sync-XXXXXXXX)
stage=$(mktemp -d /tmp/coscircle-location-sync-stage-XXXXXXXX)
printf '%s\n' "$old" > "$backup/previous-api"
printf '%s\n' "$release" > "$backup/prepared-api"
cp -p /etc/coscircle/api.env "$backup/api.env"
candidate=''
switched=false
qa=''
recover(){
 result=$?;trap - EXIT
 if [[ -n $candidate ]];then kill "$candidate" 2>/dev/null || true;fi
 if [[ $result != 0 && $switched == true ]];then
  ln -s "$old" "$api.location-rollback";mv -Tf "$api.location-rollback" "$api";systemctl restart coscircle-api
 fi
 if [[ -n $qa ]];then node "$qa" "$release" "$backup" cleanup > "$backup/cleanup.json" 2>"$backup/cleanup.stderr" || echo "QA cleanup needs attention: $backup" >&2;fi
 rm -rf "$stage"
 printf 'Location sync backup: %s\nPrepared API: %s\n' "$backup" "$release"
 exit "$result"
}
trap recover EXIT
trap 'printf "Location sync deployment failed at line %s\n" "$LINENO" >&2' ERR
timeout 180 mysqldump --single-transaction --protocol=SOCKET --routines --triggers --events --hex-blob --no-tablespaces coscircle 2>"$backup/dump.stderr" | gzip > "$backup/before.sql.gz"
gzip -t "$backup/before.sql.gz"
echo 'Database/config backup verified.'
tar -xzf "$archive" -C "$stage" --no-same-owner
(cd "$old" && sha256sum -c "$stage/previous-files.sha256") > "$backup/source-preflight.txt"
ln -s "$old/node_modules" "$stage/backend/node_modules"
cp -a "$old/scripts" "$stage/backend/scripts"
(cd "$stage/backend" && nice -n 10 node --test --test-concurrency=1 src/*.test.js) > "$backup/tests.log" 2>&1
cp -a "$old/." "$release/"
for name in server.js location-sync.js location-queries.js location-queries.test.js;do
 install -m 0644 "$stage/backend/src/$name" "$release/src/$name";node --check "$release/src/$name"
done
for name in verify-user-sessions-on-vm.mjs verify-location-sync-on-vm.mjs;do install -m 0644 "$stage/deploy/gcp/$name" "$release/scripts/$name";done
chmod 0755 "$release"
qa="$release/scripts/verify-location-sync-on-vm.mjs"
node "$qa" "$release" "$backup" prepare > "$backup/qa-prepared.json"
node --input-type=module - "$backup" "$release" <<'JS'
import fs from 'node:fs';import {spawn,execFileSync} from 'node:child_process';import {createRequire} from 'node:module';
const [backup,release]=process.argv.slice(2),require=createRequire(release+'/package.json');
const env=require('dotenv').parse(fs.readFileSync('/etc/coscircle/api.env'));
const uid=Number(execFileSync('id',['-u','coscircle'],{encoding:'utf8'}).trim()),gid=Number(execFileSync('id',['-g','coscircle'],{encoding:'utf8'}).trim());
const log=fs.openSync(backup+'/candidate.log','a',0o600);
const child=spawn(process.execPath,['src/server.js'],{cwd:release,uid,gid,env:{...process.env,...env,PORT:'18080',LISTEN_HOST:'127.0.0.1',BACKGROUND_JOBS_ENABLED:'false',EVENT_SCRAPER_ENABLED:'false'},stdio:['ignore',log,log],detached:true});
fs.writeFileSync(backup+'/candidate.pid',String(child.pid));child.unref();
JS
candidate=$(cat "$backup/candidate.pid")
ready(){
 for n in {1..30};do
  if curl -fsS --max-time 3 "$1/api/health" > "$backup/health.json" 2>/dev/null;then
   node -e 'const h=JSON.parse(require("fs").readFileSync(process.argv[1]));if(!h.ok||h.database!=="ok")process.exit(1)' "$backup/health.json";return 0
  fi
  sleep 1
 done
 return 1
}
ready http://127.0.0.1:18080
node "$qa" "$release" "$backup" verify http://127.0.0.1:18080 > "$backup/candidate-verification.log"
[[ $(readlink -f "$api") == "$old" ]]
kill "$candidate";candidate=''
ln -s "$release" "$api.location-next";mv -Tf "$api.location-next" "$api";switched=true
systemctl restart coscircle-api
ready http://127.0.0.1:8080
node "$qa" "$release" "$backup" verify > "$backup/production-verification.log"
curl -fsS --max-time 20 https://coscircle.app/api/health > "$backup/public-health.json"
node "$qa" "$release" "$backup" cleanup > "$backup/cleanup.json";qa=''
cat "$backup/production-map-verification.json" "$backup/public-health.json" "$backup/cleanup.json"
printf '\nPublished location API: %s\nPrevious API: %s\n' "$release" "$old"
