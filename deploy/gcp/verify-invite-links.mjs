import fs from 'node:fs';
import assert from 'node:assert/strict';
import os from 'node:os';
assert.equal(os.hostname().split('.')[0], 'coscircle-free-vm');
assert.equal(process.getuid(), 0);
const config = JSON.parse(fs.readFileSync('/etc/coscircle/google-play-review-accounts.json'));
const account = config.accounts.find(a => /backup/i.test(a.key)) ?? config.accounts.at(-1);
const base = 'http://127.0.0.1:8080/api';
let token;
try {
  const login = await fetch(base + '/auth/login', {method:'POST', headers:{'Content-Type':'application/json'}, body:JSON.stringify({email:account.email,password:account.password})});
  assert.equal(login.status, 200, 'Dedicated review fixture login');
  token = (await login.json()).token;
  assert.equal(typeof token, 'string');
  const response = await fetch(base + '/circles', {headers:{Authorization:`Bearer ${token}`}});
  assert.equal(response.status, 200, 'Authenticated circles access');
  const circles = await response.json();
  assert.ok(circles.length > 0, 'Review fixtures include at least one circle');
  for (const c of circles) {
    assert.equal(c.inviteUrl, 'https://coscircle.app/join/' + encodeURIComponent(c.inviteCode));
  }
  console.log(JSON.stringify({login:true,circleCount:circles.length,canonicalInviteUrls:true,membershipMutations:0}));
} finally {
  if (token) await fetch(base + '/auth/logout', {method:'POST',headers:{Authorization:`Bearer ${token}`}});
}
