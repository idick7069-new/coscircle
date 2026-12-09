import test from 'node:test';
import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import crypto from 'node:crypto';
import {userSessionTableSql,issueUserSession,findSessionUser,revokeUserSession,migrateLegacySessions,
  validUserSession,sessionMediaViewer,sessionLifetimeMs} from './user-sessions.js';
import {sessionDigest,securityBoundary} from './release-security.js';
import {createLegalService,LEGAL_VERSION} from './legal-consent.js';
import {registerBrowserSessions,browserSessionBoundary} from './browser-session.js';

function fixture(t) {
  const db=new DatabaseSync(':memory:'); t.after(()=>db.close());
  let now=Date.parse('2026-12-09T00:00:00Z'); let renewals=0;
  db.function('UTC_TIMESTAMP',()=>new Date(now).toISOString());
  db.function('UNIX_TIMESTAMP',v=>Math.floor(Date.parse(v)/1000));
  db.function('CONCAT',{varargs:true},(...v)=>v.join(''));
  db.function('SHA2',(v,_bits)=>crypto.createHash('sha256').update(v).digest('hex'));
  db.exec(`PRAGMA foreign_keys=ON;CREATE TABLE users(id INTEGER PRIMARY KEY,session_token TEXT,session_expires_at TEXT,
    account_status TEXT DEFAULT 'active',is_test_account INTEGER DEFAULT 0,is_admin INTEGER DEFAULT 0,can_view_test_data INTEGER DEFAULT 0);
    CREATE TABLE device_push_tokens(user_id INTEGER,token TEXT,session_id TEXT);
    CREATE TABLE user_auth_identities(user_id INTEGER,provider TEXT,password_hash TEXT);
    CREATE TABLE user_legal_consents(user_id INTEGER,version TEXT,PRIMARY KEY(user_id,version));
    INSERT INTO users(id,session_token,session_expires_at) VALUES(1,'legacy-one','2027-01-01'),(2,'legacy-two','2027-01-01');
    INSERT INTO user_auth_identities VALUES(1,'email','verified-hash');
    INSERT INTO device_push_tokens(user_id,token)VALUES(1,'old-push');`);
  db.exec(userSessionTableSql.replace(/ CHARACTER SET ascii COLLATE ascii_bin/g,'')
    .replace(/BIGINT UNSIGNED/g,'INTEGER').replace(/UNIQUE KEY \w+/g,'UNIQUE')
    .replace(/^\s*KEY .*\n/gm,''));
  const pool={execute:async(sql,args=[])=>{
    sql=sql.replaceAll(' FOR UPDATE','').replace('INSERT IGNORE','INSERT OR IGNORE')
      .replace('ON DUPLICATE KEY UPDATE user_id = user_legal_consents.user_id','ON CONFLICT(user_id,version) DO NOTHING');
    if(sql.startsWith('UPDATE user_sessions SET last_seen_at_ms')) renewals++;
    if(sql.startsWith('UPDATE device_push_tokens t JOIN')) {
      sql=`UPDATE device_push_tokens SET session_id=(SELECT s.id FROM user_sessions s JOIN users u ON u.id=s.user_id
        WHERE u.id=device_push_tokens.user_id AND s.token_digest=u.session_token AND s.revoked_at_ms IS NULL)
        WHERE session_id IS NULL OR EXISTS(SELECT 1 FROM user_sessions bound JOIN users u ON u.id=device_push_tokens.user_id
          WHERE bound.id=device_push_tokens.session_id AND bound.account_key<>u.session_token)`;
    }
    const stmt=db.prepare(sql);
    if(stmt.columns().length)return[stmt.all(...args)];
    const result=stmt.run(...args); return[{affectedRows:Number(result.changes),insertId:Number(result.lastInsertRowid)}];
  }};
  pool.getConnection=async()=>({...pool,beginTransaction:async()=>db.exec('BEGIN'),commit:async()=>db.exec('COMMIT'),rollback:async()=>db.exec('ROLLBACK'),release(){}});
  return {db,pool,now:()=>now,advance:ms=>{now+=ms;},renewals:()=>renewals};
}

test('migration preserves valid old tokens; two new device logins never replace them or each other',async t=>{
  const f=fixture(t); await migrateLegacySessions(f.pool);
  for(const token of ['phone-a','phone-b'])await issueUserSession(f.pool,1,sessionDigest(token),{now:f.now()});
  for(const digest of ['legacy-one',sessionDigest('phone-a'),sessionDigest('phone-b')]) {
    assert.equal((await findSessionUser(f.pool,digest,{now:f.now()})).id,1);
  }
  assert.equal(await findSessionUser(f.pool,'phone-a',{now:f.now()}),null);
  assert.equal(f.db.prepare('SELECT COUNT(*) n FROM user_sessions WHERE token_digest IN (?,?)').get('phone-a','phone-b').n,0);
  assert.equal(f.db.prepare('SELECT session_token FROM users WHERE id=1').get().session_token,'legacy-one');
});
test('released mobile bearer token survives migration, another login and its original deadline without client changes',async t=>{
  const f=fixture(t),raw='c'.repeat(64),digest=sessionDigest(raw);
  const originalDeadline=f.now()+2*86400000;
  f.db.prepare('UPDATE users SET session_token=?,session_expires_at=? WHERE id=1')
    .run(digest,new Date(originalDeadline).toISOString());
  await migrateLegacySessions(f.pool);
  const req={get:name=>name==='authorization'?'Bearer '+raw:undefined};
  securityBoundary(req,{set(){}},()=>{});
  assert.equal(req.authSessionDigest,digest);
  assert.equal((await findSessionUser(f.pool,req.authSessionDigest,{now:f.now()})).id,1);
  const migratedPush=f.db.prepare('SELECT session_id FROM device_push_tokens WHERE token=?').get('old-push');
  assert.equal(migratedPush.session_id,(await findSessionUser(f.pool,digest,{now:f.now()})).auth_session_id);
  await issueUserSession(f.pool,1,sessionDigest('d'.repeat(64)),{now:f.now()});
  f.advance(86400000);
  await findSessionUser(f.pool,req.authSessionDigest,{now:f.now(),renew:true});
  f.advance(2*86400000);
  await migrateLegacySessions(f.pool);
  assert.ok(f.now()>originalDeadline);
  assert.equal((await findSessionUser(f.pool,req.authSessionDigest,{now:f.now()})).id,1);
  assert.equal(f.db.prepare('SELECT session_token FROM users WHERE id=1').get().session_token,digest);
});
test('logout revokes only one device and its push registration; migration never revives it',async t=>{
  const f=fixture(t); await migrateLegacySessions(f.pool);
  const b=await issueUserSession(f.pool,1,sessionDigest('b'),{now:f.now()});
  f.db.prepare('INSERT INTO device_push_tokens VALUES(1,?,?)').run('b-push',b.id);
  await revokeUserSession(f.pool,'legacy-one',f.now()); await migrateLegacySessions(f.pool);
  assert.equal(await findSessionUser(f.pool,'legacy-one',{now:f.now()}),null);
  assert.equal((await findSessionUser(f.pool,sessionDigest('b'),{now:f.now()})).id,1);
  assert.deepEqual(f.db.prepare('SELECT token FROM device_push_tokens').all().map(r=>r.token),['b-push']);
});
test('legacy migration does not revive expired or missing-deadline logins',async t=>{
  const f=fixture(t);
  f.db.exec("UPDATE users SET session_expires_at='2026-12-08' WHERE id=1;UPDATE users SET session_expires_at=NULL WHERE id=2");
  await migrateLegacySessions(f.pool);
  assert.equal(f.db.prepare('SELECT COUNT(*) n FROM user_sessions').get().n,0);
  for(const digest of ['legacy-one','legacy-two']) {
    assert.equal(await findSessionUser(f.pool,digest,{now:f.now(),renew:true}),null);
  }
});
test('migration retry repairs a legacy push binding after a pre-publication rollback and old-API login',async t=>{
  const f=fixture(t);await migrateLegacySessions(f.pool);
  const old=f.db.prepare('SELECT session_id FROM device_push_tokens').get().session_id;
  f.db.prepare('UPDATE users SET session_token=? WHERE id=1').run('legacy-rotated');
  await migrateLegacySessions(f.pool);
  const binding=f.db.prepare('SELECT session_id FROM device_push_tokens').get().session_id;
  assert.notEqual(binding,old);
  assert.equal(binding,(await findSessionUser(f.pool,'legacy-rotated',{now:f.now()})).auth_session_id);
  assert.equal(await findSessionUser(f.pool,'legacy-one',{now:f.now()}),null);
});
test('activity extends only the active device and is throttled; expired sessions never revive',async t=>{
  const f=fixture(t); await migrateLegacySessions(f.pool);
  const a=sessionDigest('active'),b=sessionDigest('idle');
  for(const d of [a,b])await issueUserSession(f.pool,1,d,{now:f.now()});
  for(let n=0;n<10;n++)await findSessionUser(f.pool,a,{now:f.now(),renew:true});
  assert.equal(f.renewals(),0);
  f.advance(29*86400000);
  const active=await findSessionUser(f.pool,a,{now:f.now(),renew:true});
  assert.equal(Number(active.auth_expires_at_ms),f.now()+sessionLifetimeMs); assert.equal(f.renewals(),1);
  f.advance(2*86400000);
  assert.ok(await findSessionUser(f.pool,a,{now:f.now(),renew:true}));
  assert.equal(await findSessionUser(f.pool,b,{now:f.now(),renew:true}),null);
});
test('a migrated legacy login near expiry renews on use even during the first-hour throttle',async t=>{
  const f=fixture(t);
  f.db.prepare('UPDATE users SET session_expires_at=? WHERE id=1').run(new Date(f.now()+600000).toISOString());
  await migrateLegacySessions(f.pool);
  const user=await findSessionUser(f.pool,'legacy-one',{now:f.now(),renew:true});
  assert.equal(Number(user.auth_expires_at_ms),f.now()+sessionLifetimeMs);
  assert.equal(f.renewals(),1);
  for(let n=0;n<5;n++)await findSessionUser(f.pool,'legacy-one',{now:f.now(),renew:true});
  assert.equal(f.renewals(),1);
});
test('password reset generation or suspension invalidates all devices; later login cannot revive old ones',async t=>{
  const f=fixture(t); await migrateLegacySessions(f.pool);
  const d=sessionDigest('new'); await issueUserSession(f.pool,1,d,{now:f.now()});
  f.db.exec('UPDATE users SET session_token=NULL WHERE id=1');
  for(const token of ['legacy-one',d])assert.equal(await findSessionUser(f.pool,token,{now:f.now()}),null);
  const latest=sessionDigest('after-reset');await issueUserSession(f.pool,1,latest,{now:f.now()});
  assert.ok(await findSessionUser(f.pool,latest,{now:f.now()}));
  assert.equal(await findSessionUser(f.pool,d,{now:f.now()}),null);
  f.db.exec("UPDATE users SET account_status='suspended',session_token=NULL WHERE id=1");
  assert.equal(await findSessionUser(f.pool,latest,{now:f.now()}),null);
});
test('legal acceptance and sensitive checks work from either device and reject revoked, wrong-account and wrong-case tokens',async t=>{
  const f=fixture(t);await migrateLegacySessions(f.pool);
  const d=sessionDigest('second');await issueUserSession(f.pool,1,d,{now:f.now()});
  const legal=createLegalService(f.pool);
  await legal.accept(1,{version:LEGAL_VERSION,accepted:true},d);
  assert.equal((await legal.status(1,'legacy-one')).accepted,true);
  const user=f.db.prepare('SELECT * FROM users WHERE id=1').get();
  assert.equal(await validUserSession(f.pool,user,d),true);
  assert.equal(await validUserSession(f.pool,user,d.toUpperCase()),false);
  assert.equal(await validUserSession(f.pool,user,'legacy-two'),false);
  await revokeUserSession(f.pool,d,f.now());
  await assert.rejects(legal.status(1,d),{code:'authentication_required'});
  assert.equal(await validUserSession(f.pool,user,d),false);
});
test('image viewer uses the requesting device; one logout does not invalidate the other device image session',async t=>{
  const f=fixture(t);await migrateLegacySessions(f.pool);
  const d=sessionDigest('second');const session=await issueUserSession(f.pool,1,d,{now:f.now()});
  const original=await sessionMediaViewer(f.pool,1,{digest:'legacy-one'});
  const second=await sessionMediaViewer(f.pool,1,{digest:d});
  assert.notEqual(original.media_session_id,second.media_session_id);
  assert.equal(second.media_session_id,session.id); assert.equal(second.session_token,d);
  await revokeUserSession(f.pool,'legacy-one',f.now());
  assert.equal(await sessionMediaViewer(f.pool,1,{sessionId:original.media_session_id}),null);
  assert.ok(await sessionMediaViewer(f.pool,1,{sessionId:second.media_session_id}));
  assert.equal(await sessionMediaViewer(f.pool,2,{sessionId:second.media_session_id}),null);
});
test('password verification racing a reset cannot issue a new session with the old hash',async t=>{
  const f=fixture(t);await migrateLegacySessions(f.pool);
  f.db.exec("UPDATE user_auth_identities SET password_hash='changed'");
  await assert.rejects(issueUserSession(f.pool,1,sessionDigest('racing'),{now:f.now(),expectedPasswordHash:'verified-hash'}),{code:'invalid_credentials'});
  assert.equal(await findSessionUser(f.pool,sessionDigest('racing'),{now:f.now()}),null);
});

test('an active Web session refreshes the secure cookie while extending only its own DB session',async t=>{
 const f=fixture(t);await migrateLegacySessions(f.pool);
 const raw='a'.repeat(64),digest=sessionDigest(raw);
 await issueUserSession(f.pool,1,digest,{now:f.now()});
 // Use real current time for this route; the service clock is ordinarily the VM clock.
 f.db.prepare('UPDATE user_sessions SET last_seen_at_ms=0,expires_at_ms=? WHERE token_digest=?').run(Date.now()+86400000,digest);
 const routes={};registerBrowserSessions({get:(path,handler)=>routes[path]=handler,post:()=>{}},f.pool);
 const headers={cookie:'__Host-coscircle-session='+raw,origin:'https://coscircle.app'};
 const res={headers:{},code:200,append(k,v){this.headers[k]=v;},set(){return this;},status(n){this.code=n;return this;},json(v){this.body=v;return this;}};
 const req={method:'GET',get:n=>headers[n],res};browserSessionBoundary(req,res,()=>{});
 await routes['/api/auth/session'](req,res,error=>{throw error;});
 assert.equal(res.code,200);assert.equal(res.body.authenticated,true);
 assert.match(res.headers['Set-Cookie'],/Secure; HttpOnly; SameSite=Strict; Max-Age=2592000/);
 assert.equal(res.body.token,undefined);
});
