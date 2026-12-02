#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
archive="${1:?Pass meetup overlay}"
expected="${2:?Pass previous server SHA256}"
[[ $EUID == 0 && $(hostname -s) == coscircle-free-vm ]]
[[ $archive =~ ^/tmp/coscircle-meetup-[0-9]+\.tar\.gz$ && $expected =~ ^[a-f0-9]{64}$ ]]
exec 9>/run/lock/coscircle-api-deploy.lock
flock -n 9
current=/opt/coscircle/api/current
previous=$(readlink -f "$current")
[[ $previous == /opt/coscircle/api/releases/* ]]
[[ $(sha256sum "$previous/src/server.js" | cut -d ' ' -f 1) == "$expected" ]]
backup=$(mktemp -d /var/backups/coscircle/meetup-validation-XXXXXXXX)
release=$(mktemp -d /opt/coscircle/api/releases/meetup-validation-XXXXXXXX)
stage=$(mktemp -d /tmp/coscircle-meetup-stage-XXXXXXXX)
cp "$previous/src/server.js" "$backup/server.js"
printf '%s\n' "$previous" > "$backup/previous-api"
switched=false
recover() {
 status=$?
 if [[ $status != 0 && $switched == true ]]; then
  ln -s "$previous" "$current.meetup-rollback"
  mv -Tf "$current.meetup-rollback" "$current"
  systemctl restart coscircle-api
 fi
 rm -rf "$stage"
 exit "$status"
}
trap recover EXIT
tar -xzf "$archive" -C "$stage" --no-same-owner
node --check "$stage/server.js"
node --check "$stage/meetup-validation.js"
cp -a "$previous/." "$release/"
for file in server.js meetup-validation.js meetup-validation.test.js; do
 install -m 0644 "$stage/$file" "$release/src/$file"
done
node --test "$release/src/meetup-validation.test.js" > "$backup/validation-tests.log" 2>&1
[[ $(readlink -f "$current") == "$previous" ]]
ln -s "$release" "$current.meetup-next"
mv -Tf "$current.meetup-next" "$current"
switched=true
systemctl restart coscircle-api
ready=false
for attempt in {1..20}; do
 if curl -fsS --max-time 3 http://127.0.0.1:8080/api/health > "$backup/health.json" 2>/dev/null; then ready=true; break; fi
 sleep 1
done
[[ $ready == true ]]
node -e 'if(JSON.parse(require("fs").readFileSync(process.argv[1])).ok!==true)process.exit(1)' "$backup/health.json"
printf 'Published API: %s\nPrevious API: %s\nBackup: %s\n' "$release" "$previous" "$backup"
