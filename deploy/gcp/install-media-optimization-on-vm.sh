#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
archive="${1:?Pass media optimization archive}"
expected="${2:?Pass archive SHA256}"
[[ $EUID == 0 && $(hostname -s) == coscircle-free-vm ]]
[[ $archive =~ ^/tmp/coscircle-media-[0-9]+\.tar\.gz$ && $expected =~ ^[a-f0-9]{64}$ ]]
printf '%s  %s\n' "$expected" "$archive" | sha256sum -c -
exec 9>/run/lock/coscircle-api-deploy.lock
flock -n 9
(( $(df --output=avail -B1 / | tail -1) > 1200000000 ))
api=/opt/coscircle/api/current
web=/var/www/coscircle/current
oldApi=$(readlink -f "$api")
oldWeb=$(readlink -f "$web")
[[ $oldApi == /opt/coscircle/api/releases/* && $oldWeb == /var/www/coscircle/releases/* ]]
[[ -d $oldApi/node_modules && ! -L $oldApi/node_modules ]]
[[ $(sha256sum "$oldApi/src/private-media.js" | cut -d ' ' -f 1) == 3e533e6b29d98cc21c2360e4099864617823285340e0052b0cb1d057256ebf71 ]]
[[ $(sha256sum "$oldApi/src/account-deletion.js" | cut -d ' ' -f 1) == 7579ed0edffd35fb8a3608990726b07148a1d68bc7875b28df4f5afbee86a489 ]]
backup=$(mktemp -d /var/backups/coscircle/media-XXXXXXXX)
release=$(mktemp -d /opt/coscircle/api/releases/media-XXXXXXXX)
website=$(mktemp -d /var/www/coscircle/releases/media-XXXXXXXX)
stage=$(mktemp -d /tmp/coscircle-media-stage-XXXXXXXX)
printf '%s\n' "$oldApi" > "$backup/previous-api"
printf '%s\n' "$oldWeb" > "$backup/previous-web"
printf '%s\n' "$release" > "$backup/prepared-api"
printf '%s\n' "$website" > "$backup/prepared-web"
changed=false
candidate=''
configs=("$(readlink -f /etc/nginx/sites-enabled/coscircle)" /etc/nginx/coscircle-extra/coscircle.app.conf)
cp -a "${configs[0]}" "$backup/nginx-site"
cp -a "${configs[1]}" "$backup/nginx-domain"
recover() {
 result=$?
 trap - EXIT
 if [[ -n $candidate ]]; then kill "$candidate" 2>/dev/null || true; fi
 if [[ $result != 0 && $changed == true ]]; then
  ln -s "$oldApi" "$api.media-rollback"; mv -Tf "$api.media-rollback" "$api"
  ln -s "$oldWeb" "$web.media-rollback"; mv -Tf "$web.media-rollback" "$web"
  cp -a "$backup/nginx-site" "${configs[0]}"
  cp -a "$backup/nginx-domain" "${configs[1]}"
  systemctl restart coscircle-api
  nginx -t && systemctl reload nginx
  echo "Rolled back. Root-only backup: $backup" >&2
 fi
 rm -rf "$stage"
 exit "$result"
}
trap recover EXIT
trap 'printf "Failed command at line %s: %s\n" "$LINENO" "$BASH_COMMAND" >&2' ERR
timeout 600 mysqldump --single-transaction --protocol=SOCKET --routines --triggers --events --hex-blob --no-tablespaces coscircle 2>"$backup/dump.stderr" | gzip >"$backup/coscircle.sql.gz"
gzip -t "$backup/coscircle.sql.gz"
tar -xzf "$archive" -C "$stage" --no-same-owner
cp -a "$oldApi/." "$release/"
for name in private-media.js media-variants.js media-variants.test.js account-deletion.js release-security.test.js account-deletion.test.js; do
 install -m 0644 "$stage/backend/src/$name" "$release/src/$name"
 node --check "$release/src/$name"
done
install -m 0644 "$stage/backend/package.json" "$release/package.json"
install -m 0644 "$stage/backend/package-lock.json" "$release/package-lock.json"
install -m 0644 "$stage/deploy/gcp/verify-media-on-vm.mjs" "$release/scripts/verify-media-on-vm.mjs"
chmod 0755 "$release"
(cd "$release" && nice -n 10 npm ci --omit=dev --no-audit --no-fund > "$backup/npm.log" 2>&1)
chmod -R a+rX "$release/node_modules"
(cd "$release" && node --test src/media-variants.test.js src/release-security.test.js src/account-deletion.test.js > "$backup/tests.log" 2>&1)
cp -a "$oldWeb/." "$website/"
rm -rf "$website/app"
cp -a "$stage/app" "$website/app"
chmod -R a+rX "$website"
nice -n 10 python3 "$stage/deploy/gcp/precompress-public.py" "$website" > "$backup/compression.json"
# No crawler or scheduled cleanup runs in the loopback-only candidate.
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
ready() {
 for attempt in {1..40}; do
  if curl -fsS --max-time 3 "$1/api/health" > "$backup/health.json" 2>/dev/null; then
   node -e 'const h=JSON.parse(require("fs").readFileSync(process.argv[1]));if(!h.ok||h.database!=="ok")process.exit(1)' "$backup/health.json"
   return 0
  fi
  sleep 1
 done
 return 1
}
ready http://127.0.0.1:18080
node "$release/scripts/verify-media-on-vm.mjs" "$release" > "$backup/candidate-verification.json"
echo 'Candidate API and media verified.'
[[ $(readlink -f "$api") == "$oldApi" && $(readlink -f "$web") == "$oldWeb" ]]
changed=true
python3 "$stage/deploy/gcp/enable-public-compression.py" "${configs[@]}"
nginx -t
ln -s "$release" "$api.media-next"; mv -Tf "$api.media-next" "$api"
systemctl restart coscircle-api
ready http://127.0.0.1:8080
ln -s "$website" "$web.media-next"; mv -Tf "$web.media-next" "$web"
systemctl reload nginx
node "$release/scripts/verify-media-on-vm.mjs" "$release" http://127.0.0.1:8080 > "$backup/production-verification.json"
echo 'Production API and media verified.'
for asset in /app/main.dart.js /official/assets/pixel-v1/fusion-pixel-12px-proportional-zh_hant.ttf; do
 # Reload is asynchronous; wait for workers using the new configuration.
 encoded=false
 for attempt in {1..15}; do
  if curl -fsS --max-time 30 --resolve coscircle.app:443:127.0.0.1 -H 'Accept-Encoding: gzip' -D "$backup/asset-headers" "https://coscircle.app$asset" -o "$stage/encoded.gz" && grep -qi '^Content-Encoding: gzip' "$backup/asset-headers" && grep -qi '^Vary: Accept-Encoding' "$backup/asset-headers"; then encoded=true; break; fi
  sleep 1
 done
 [[ $encoded == true ]]
 gzip -dc "$stage/encoded.gz" | cmp - "$website$asset"
 curl -fsS --max-time 30 --resolve coscircle.app:443:127.0.0.1 -H 'Accept-Encoding: identity' "https://coscircle.app$asset" -o "$stage/identity"
 cmp "$stage/identity" "$website$asset"
done
curl -fsS --max-time 15 --resolve coscircle.app:443:127.0.0.1 https://coscircle.app/api/health > "$backup/https-health.json"
install -d -m 0755 /usr/local/lib/coscircle
install -m 0644 "$stage/deploy/gcp/precompress-public.py" /usr/local/lib/coscircle/precompress-public.py
cat "$backup/compression.json" "$backup/production-verification.json"
printf 'API: %s\nWeb: %s\nRoot-only backup: %s\n' "$release" "$website" "$backup"
