#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
archive="${1:?Pass invite overlay}"
expected="${2:?Pass expected server hash}"
[[ $EUID == 0 && $(hostname -s) == coscircle-free-vm ]]
[[ $archive =~ ^/tmp/coscircle-invites-[0-9]+\.tar\.gz$ && $expected =~ ^[a-f0-9]{64}$ ]]
exec 9>/run/lock/coscircle-api-deploy.lock
flock -n 9
api=/opt/coscircle/api/current
old=$(readlink -f "$api")
[[ $old == /opt/coscircle/api/releases/* ]]
[[ $(sha256sum "$old/src/server.js" | cut -d ' ' -f 1) == "$expected" ]]
nginx=/etc/nginx/coscircle-extra/coscircle.app.conf
backup=$(mktemp -d /var/backups/coscircle/invite-links-XXXXXXXX)
stage=$(mktemp -d /tmp/coscircle-invites-stage-XXXXXXXX)
release=$(mktemp -d /opt/coscircle/api/releases/invite-links-XXXXXXXX)
cp "$nginx" "$backup/nginx.conf"
cp "$old/src/server.js" "$backup/server.js"
switched=false
nginx_changed=false
recover() {
  status=$?
  if [[ $status != 0 ]]; then
    if [[ $switched == true ]]; then
      ln -s "$old" "$api.invite-rollback"
      mv -Tf "$api.invite-rollback" "$api"
      systemctl restart coscircle-api
    fi
    if [[ $nginx_changed == true ]]; then
      cp "$backup/nginx.conf" "$nginx"
      nginx -t && systemctl reload nginx
    fi
  fi
  rm -rf "$stage"
  exit "$status"
}
trap recover EXIT
tar -xzf "$archive" -C "$stage" --no-same-owner
node --check "$stage/server.js"
node --check "$stage/circle-invite-link.js"
cp -a "$old/." "$release/"
install -m 0644 "$stage/server.js" "$release/src/server.js"
install -m 0644 "$stage/circle-invite-link.js" "$release/src/circle-invite-link.js"
nginx_changed=true
python3 - "$nginx" "$stage/invite-links.nginx.conf" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1]);s=p.read_text()
start='  # BEGIN CIRCLE INVITE LINKS\n';end='  # END CIRCLE INVITE LINKS\n'
block=start+Path(sys.argv[2]).read_text()+end
if start in s:
    a=s.index(start);b=s.index(end,a)+len(end);s=s[:a]+block+s[b:]
else:
    needle='  # BEGIN PUBLIC LEGAL PAGES'
    assert s.count(needle)==1
    s=s.replace(needle,block+'\n'+needle)
p.write_text(s)
PY
nginx_changed=true
nginx -t
systemctl reload nginx
ln -s "$release" "$api.invite-next"
mv -Tf "$api.invite-next" "$api"
switched=true
systemctl restart coscircle-api
ready=false
for attempt in {1..20}; do
  if curl -fsS --max-time 3 http://127.0.0.1:8080/api/health > "$backup/health.json"; then ready=true; break; fi
  sleep 1
done
[[ $ready == true ]]
for path in /.well-known/assetlinks.json /.well-known/apple-app-site-association /join/CC-LINKTEST; do
  curl -fsS --resolve coscircle.app:443:127.0.0.1 "https://coscircle.app$path" -o /dev/null
done
printf 'Published API: %s\nBackup: %s\n' "$release" "$backup"
