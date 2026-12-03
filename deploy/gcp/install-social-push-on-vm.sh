#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
archive="${1:?Pass social-push overlay}"
expected="${2:?Pass expected previous server SHA256}"
[[ $EUID == 0 && $(hostname -s) == coscircle-free-vm ]]
[[ $archive =~ ^/tmp/coscircle-social-push-[0-9]+\.tar\.gz$ && $expected =~ ^[a-f0-9]{64}$ ]]
exec 9>/run/lock/coscircle-api-deploy.lock
flock -n 9
current=/opt/coscircle/api/current
previous=$(readlink -f "$current")
[[ $previous == /opt/coscircle/api/releases/* ]]
[[ $(sha256sum "$previous/src/server.js" | cut -d ' ' -f 1) == "$expected" ]]
backup=$(mktemp -d /var/backups/coscircle/social-push-XXXXXXXX)
release=$(mktemp -d /opt/coscircle/api/releases/social-push-XXXXXXXX)
stage=$(mktemp -d /tmp/coscircle-social-push-stage-XXXXXXXX)
printf '%s\n' "$previous" > "$backup/previous-api"
switched=false
recover() {
 result=$?
 if [[ $result != 0 && $switched == true ]]; then
  ln -s "$previous" "$current.social-push-rollback"
  mv -Tf "$current.social-push-rollback" "$current"
  systemctl restart coscircle-api
 fi
 rm -rf "$stage"
 exit "$result"
}
trap recover EXIT
timeout 600 mysqldump --single-transaction --protocol=SOCKET --routines --triggers --events --hex-blob --no-tablespaces coscircle 2>"$backup/dump.stderr" | gzip >"$backup/coscircle.sql.gz"
gzip -t "$backup/coscircle.sql.gz"
tar -xzf "$archive" -C "$stage" --no-same-owner
cp -a "$previous/." "$release/"
for file in server.js push-service.js event-notifications.js friendships.js social-feed.js social-push.js friendships.test.js social-feed.test.js social-push.test.js qa-event-safety.test.js; do
 node --check "$stage/$file"
 install -m 0644 "$stage/$file" "$release/src/$file"
done
(cd "$release" && node --test src/friendships.test.js src/social-feed.test.js src/social-push.test.js src/qa-event-safety.test.js src/qa-notification-transport.test.js) > "$backup/tests.log" 2>&1
install -m 0644 "$stage/verify-social-push-on-vm.mjs" "$release/scripts/verify-social-push-on-vm.mjs"
chmod -R a+rX "$release"
[[ $(readlink -f "$current") == "$previous" ]]
ln -s "$release" "$current.social-push-next"
mv -Tf "$current.social-push-next" "$current"
switched=true
systemctl restart coscircle-api
ready=false
for attempt in {1..30}; do
 if curl -fsS --max-time 3 http://127.0.0.1:8080/api/health > "$backup/health.json" 2>/dev/null; then ready=true; break; fi
 sleep 1
done
[[ $ready == true ]]
node -e 'if(JSON.parse(require("fs").readFileSync(process.argv[1])).ok!==true)process.exit(1)' "$backup/health.json"
mysql --batch --skip-column-names coscircle -e 'SELECT COLUMN_NAME,COLUMN_DEFAULT FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA="coscircle" AND TABLE_NAME="device_push_tokens" AND COLUMN_NAME IN ("social_enabled","event_enabled")' > "$backup/preferences-schema.txt"
[[ $(wc -l < "$backup/preferences-schema.txt") == 2 ]]
node "$release/scripts/verify-social-push-on-vm.mjs" > "$backup/live-verification.json"
printf 'Published API: %s\nPrevious API: %s\nRoot-only backup: %s\n' "$release" "$previous" "$backup"
