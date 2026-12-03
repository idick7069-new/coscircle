#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
archive="${1:?Pass the health/maintenance archive}"
expected="${2:?Pass its SHA256}"
[[ $EUID == 0 && $(hostname -s) == coscircle-free-vm ]]
[[ $archive =~ ^/tmp/coscircle-health-maintenance-[0-9]+\.tar\.gz$ && $expected =~ ^[a-f0-9]{64}$ ]]
printf '%s  %s\n' "$expected" "$archive" | sha256sum -c -
exec 9>/run/lock/coscircle-api-deploy.lock
flock -n 9
for unit in apt-daily.service apt-daily-upgrade.service; do
 [[ $(systemctl show "$unit" -p ActiveState --value) == inactive ]]
done
current=/opt/coscircle/api/current
previous=$(readlink -f "$current")
[[ $previous == /opt/coscircle/api/releases/* ]]
[[ $(sha256sum "$previous/src/server.js" | cut -d ' ' -f 1) == b9ced5532f4cf4b0228333dd5814589e3233f032f60ad768ae0b61276d0543aa ]]
[[ $(sha256sum "$previous/src/db.js" | cut -d ' ' -f 1) == 009aa3b1db7cfa0714108bc5b0a750cb9d17e274d274b6682d195ea7b545b366 ]]
backup=$(mktemp -d /var/backups/coscircle/health-maintenance-XXXXXXXX)
release=$(mktemp -d /opt/coscircle/api/releases/health-maintenance-XXXXXXXX)
stage=$(mktemp -d /tmp/coscircle-health-stage-XXXXXXXX)
printf '%s\n' "$previous" > "$backup/previous-api"
apiSwitched=false
timersChanged=false
recover() {
 result=$?
 trap - EXIT
 if [[ $result != 0 ]]; then
  if [[ $apiSwitched == true ]]; then
   ln -s "$previous" "$current.health-rollback"
   mv -Tf "$current.health-rollback" "$current"
   systemctl restart coscircle-api
  fi
  if [[ $timersChanged == true ]]; then
   for timer in apt-daily apt-daily-upgrade; do
    destination="/etc/systemd/system/$timer.timer.d/90-coscircle-offpeak.conf"
    if [[ -f "$backup/$timer.conf" ]]; then install -m 0644 "$backup/$timer.conf" "$destination"; else rm -f "$destination"; fi
   done
   systemctl daemon-reload
   systemctl restart apt-daily.timer apt-daily-upgrade.timer
  fi
 fi
 rm -rf "$stage"
 exit "$result"
}
trap recover EXIT
tar -xzf "$archive" -C "$stage" --no-same-owner
for file in server.js db.js health.js health.test.js; do node --check "$stage/$file"; done
# Validate explicit time zones before touching active timers.
systemd-analyze calendar '*-*-* 03:30:00 Asia/Taipei' > "$backup/refresh-calendar.txt"
systemd-analyze calendar '*-*-* 04:00:00 Asia/Taipei' > "$backup/upgrade-calendar.txt"
cp -a "$previous/." "$release/"
for file in server.js db.js health.js health.test.js; do install -m 0644 "$stage/$file" "$release/src/$file"; done
install -m 0644 "$stage/verify-database-health.mjs" "$release/scripts/verify-database-health.mjs"
chmod 0755 "$release"
(cd "$release" && node --test src/health.test.js src/qa-notification-transport.test.js) > "$backup/tests.log" 2>&1
systemctl cat apt-daily.timer apt-daily-upgrade.timer > "$backup/previous-timers.txt"
apt-config dump > "$backup/apt-config-before.txt"
for timer in apt-daily apt-daily-upgrade; do
 destination="/etc/systemd/system/$timer.timer.d/90-coscircle-offpeak.conf"
 if [[ -f "$destination" ]]; then cp -a "$destination" "$backup/$timer.conf"; fi
 install -d -m 0755 "/etc/systemd/system/$timer.timer.d"
done
timersChanged=true
for timer in apt-daily apt-daily-upgrade; do
 install -m 0644 "$stage/$timer.conf" "/etc/systemd/system/$timer.timer.d/90-coscircle-offpeak.conf"
done
systemctl daemon-reload
systemd-analyze verify apt-daily.timer apt-daily-upgrade.timer > "$backup/timer-verification.txt" 2>&1
systemctl restart apt-daily.timer apt-daily-upgrade.timer
[[ $(systemctl show apt-daily.timer -p Persistent --value) == no ]]
[[ $(systemctl show apt-daily-upgrade.timer -p Persistent --value) == no ]]
systemctl show apt-daily.timer apt-daily-upgrade.timer -p TimersCalendar -p RandomizedDelayUSec -p Persistent -p NextElapseUSecRealtime > "$backup/installed-timers.txt"
grep -q '03:30:00 Asia/Taipei' "$backup/installed-timers.txt"
grep -q '04:00:00 Asia/Taipei' "$backup/installed-timers.txt"
apt-config dump > "$backup/apt-config-after.txt"
cmp "$backup/apt-config-before.txt" "$backup/apt-config-after.txt"
[[ $(readlink -f "$current") == "$previous" ]]
ln -s "$release" "$current.health-next"
mv -Tf "$current.health-next" "$current"
apiSwitched=true
systemctl restart coscircle-api
ready=false
for attempt in {1..30}; do
 if curl -fsS --max-time 4 http://127.0.0.1:8080/api/health > "$backup/health.json" 2>/dev/null; then ready=true; break; fi
 sleep 1
done
[[ $ready == true ]]
node -e 'const h=JSON.parse(require("fs").readFileSync(process.argv[1]));if(h.ok!==true||h.database!=="ok")process.exit(1)' "$backup/health.json"
(cd "$release" && node scripts/verify-database-health.mjs) > "$backup/live-verification.jsonl"
printf 'Published API: %s\nPrevious API: %s\nRoot-only rollback backup: %s\n' "$release" "$previous" "$backup"
cat "$backup/health.json" "$backup/installed-timers.txt" "$backup/live-verification.jsonl"
