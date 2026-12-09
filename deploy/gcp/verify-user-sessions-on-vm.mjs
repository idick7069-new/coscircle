import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {pathToFileURL} from 'node:url';

const [release,backup,action,base='http://127.0.0.1:8080']=process.argv.slice(2);
assert(process.getuid()===0 && /^\/opt\/coscircle\/api\/releases\/[a-zA-Z0-9-]+$/.test(release));
assert(/^\/var\/backups\/coscircle\/(?:sessions|location-sync)-[a-zA-Z0-9]+$/.test(backup));
const require=createRequire(release+'/package.json');
Object.assign(process.env,require('dotenv').parse(await fs.readFile('/etc/coscircle/api.env')));
const load=name=>import(pathToFileURL(release+'/src/'+name));
const {createPool}=await load('db.js');
const {sessionDigest}=await load('release-security.js');
const pool=createPool();
const statePath=backup+'/qa-state.json';
let state;
try{state=JSON.parse(await fs.readFile(statePath));}catch(error){if(error.code!=='ENOENT')throw error;}
const save=()=>fs.writeFile(statePath,JSON.stringify(state),{mode:0o600});
const call=async(route,{token,method='GET',body,cookie,web=false,status=200}={})=>{
 const response=await fetch(base+route,{method,headers:{'X-Forwarded-Proto':'https',
  ...(token?{Authorization:'Bearer '+token}:{}),...(body?{'Content-Type':'application/json'}:{}),
  ...(cookie?{Cookie:cookie}:{}),...(web?{Origin:'https://coscircle.app','X-CosCircle-Client':'web'}:{})},
  ...(body?{body:JSON.stringify(body)}:{}),signal:AbortSignal.timeout(15000)});
 const data=response.status===204?null:await response.json();
 assert.equal(response.status,status,route+' '+(data?.error??''));
 return {response,data};
};
const digest=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
async function image(url,expected=200){
 const u=new URL(url);const r=await fetch(base+u.pathname+u.search,{signal:AbortSignal.timeout(15000)});
 assert.equal(r.status,expected,'image download');return r;
}
try {
 if(action==='prepare' || action==='device-prepare'){
  assert(!state,'QA state already exists');
  state={run:crypto.randomUUID(),ids:[],uploads:[],raw:crypto.randomBytes(32).toString('hex'),password:crypto.randomBytes(24).toString('base64url')};await save();
  state.email='sessions-'+state.run+'@example.invalid';
  const salt=crypto.randomBytes(16).toString('hex'),hash=salt+':'+crypto.scryptSync(state.password,salt,64).toString('hex');
  for(const role of ['owner','actor']){
   const identifier=role==='owner'?state.email:role+'-'+state.run;
   const [r]=await pool.execute(`INSERT INTO users(provider,provider_user_id,public_code,email,password_hash,nickname,bio,onboarding_completed,is_test_account,can_view_test_data,session_token,session_expires_at)
    VALUES ('qa_sessions',?,?,?,?,'[隔離QA] 登入相容驗證','僅供發布驗證，完成後移除',TRUE,TRUE,TRUE,?,DATE_ADD(UTC_TIMESTAMP(),INTERVAL 1 DAY))`,
    [identifier,crypto.randomBytes(16).toString('hex'),role==='owner'?state.email:null,role==='owner'?hash:null,role==='owner'?sessionDigest(state.raw):null]);
   state.ids.push(r.insertId);await save();
  }
  await pool.execute("INSERT INTO user_auth_identities(user_id,provider,provider_user_id,password_hash,verified_at) VALUES (?,'email',?,?,UTC_TIMESTAMP())",[state.ids[0],state.email,hash]);
  if(action==='device-prepare'){
   const {issueUserSession}=await load('user-sessions.js');
   const {inTransaction}=await load('db-transaction.js');
   await inTransaction(pool,db=>issueUserSession(db,state.ids[0],sessionDigest(state.raw)));
  }
  await pool.execute("INSERT INTO user_legal_consents(user_id,version) VALUES (?,'2026-10-28')",[state.ids[0]]);
  const {data:profile}=await call('/api/me',{token:state.raw});assert.equal(Number(profile.id),state.ids[0]);
  const bytes=await require('sharp')({create:{width:512,height:512,channels:3,background:'#a799dc'}}).png().toBuffer();
  const {data:upload}=await call('/api/uploads/image',{token:state.raw,method:'POST',body:{mimeType:'image/png',bytesBase64:bytes.toString('base64')},status:201});
  state.image=upload.url.split('?')[0];state.uploads.push(new URL(state.image).pathname.split('/').at(-1));state.imageDigest=digest(bytes);await save();
  await pool.execute('UPDATE users SET avatar_url=? WHERE id=?',[state.image,state.ids[0]]);
  state.oldImage=(await call('/api/media/sign',{token:state.raw,method:'POST',body:{url:state.image}})).data.url;await save();
  assert.equal(digest(Buffer.from(await (await image(state.oldImage)).arrayBuffer())),state.imageDigest);
  state.pushA='qa-session-a-'+crypto.randomBytes(32).toString('hex');
  state.pushB='qa-session-b-'+crypto.randomBytes(32).toString('hex');await save();
  for(const token of [state.pushA,state.pushB]) await call('/api/me/push-tokens',{token:state.raw,method:'POST',body:{token,platform:'android',socialEnabled:true,eventEnabled:true},status:204});
  await fs.writeFile(backup+'/qa-prepared.json',JSON.stringify({oldBearerVerified:true,oldImageVerified:true,oldPushRegistrations:2}),{mode:0o600});
  console.log(JSON.stringify({oldBearerVerified:true,oldImageVerified:true,oldPushRegistrations:2}));
 }else if(action==='snapshot'){
  const [sessions]=await pool.execute("SELECT id,session_token,session_expires_at FROM users WHERE account_status='active' AND session_token IS NOT NULL AND session_expires_at>UTC_TIMESTAMP()");
  const [push]=await pool.execute('SELECT user_id,token FROM device_push_tokens');
  await fs.writeFile(backup+'/legacy-snapshot.json',JSON.stringify({sessions,push,qaUserIds:state?.ids??[]}),{mode:0o600});
  console.log(JSON.stringify({validSessions:sessions.length,pushRegistrations:push.length}));
 }else if(action==='migration'){
  const snapshot=JSON.parse(await fs.readFile(backup+'/legacy-snapshot.json'));
  const qaIds=new Set([...(snapshot.qaUserIds??[]),...snapshot.push.filter(p=>p.token.startsWith('qa-session-')).map(p=>p.user_id)].map(Number));
  const originalSessions=snapshot.sessions.filter(s=>!qaIds.has(Number(s.id)));
  const originalPush=snapshot.push.filter(p=>!qaIds.has(Number(p.user_id)));
  let preserved=0;
  for(const previous of originalSessions){
   const [[row]]=await pool.execute(`SELECT s.id FROM user_sessions s JOIN users u ON u.id=s.user_id
    WHERE u.id=? AND s.token_digest=? AND s.account_key=u.session_token AND s.revoked_at_ms IS NULL AND s.expires_at_ms>?`,[previous.id,previous.session_token,Date.now()]);
   if(new Date(previous.session_expires_at).getTime()>Date.now()){assert(row,'valid legacy session missing');preserved++;}
  }
  for(const previous of originalPush){
   const [[row]]=await pool.execute('SELECT session_id FROM device_push_tokens WHERE user_id=? AND token=?',[previous.user_id,previous.token]);
   assert(row,'push registration missing');
   if(snapshot.sessions.some(s=>Number(s.id)===Number(previous.user_id)))assert(row.session_id,'active legacy push not linked');
  }
  const result={preservedLegacySessions:preserved,originalLegacySessions:originalSessions.length,preservedPushRegistrations:originalPush.length};
  await fs.writeFile(backup+'/migration-verification.json',JSON.stringify(result),{mode:0o600});console.log(JSON.stringify(result));
 }else if(action==='verify'){
  assert(state?.ids.length===2);
  const id=state.ids[0],raw=state.raw;
  const before=(await call('/api/me',{token:raw})).data;assert.equal(Number(before.id),id);assert(Boolean(before.onboardingCompleted));
  assert.equal((await call('/api/me/legal',{token:raw})).data.accepted,true);
  assert.equal(digest(Buffer.from(await (await image(state.oldImage)).arrayBuffer())),state.imageDigest);
  const originalKey=(await pool.execute('SELECT session_token FROM users WHERE id=?',[id]))[0][0].session_token;
  const login=(await call('/api/auth/login',{method:'POST',body:{email:state.email,password:state.password}})).data;
  assert.match(login.token,/^[a-f0-9]{64}$/);assert.equal(Number(login.user.id),id);assert.equal(login.isNewUser,false);
  assert.equal(Number((await call('/api/me',{token:raw})).data.id),id);
  const [[legacy]]=await pool.execute('SELECT id,expires_at_ms FROM user_sessions WHERE token_digest=?',[sessionDigest(raw)]);
  await pool.execute('UPDATE user_sessions SET last_seen_at_ms=?,expires_at_ms=? WHERE id=?',[Date.now(),Date.now()+600000,legacy.id]);
  await call('/api/me',{token:raw});
  const [[renewed]]=await pool.execute('SELECT expires_at_ms FROM user_sessions WHERE id=?',[legacy.id]);assert(Number(renewed.expires_at_ms)>Date.now()+29*86400000);
  assert.equal((await pool.execute('SELECT session_token FROM users WHERE id=?',[id]))[0][0].session_token,originalKey);
  await call('/api/me/push-tokens',{method:'POST',token:login.token,body:{token:state.pushB,platform:'android',socialEnabled:true,eventEnabled:true},status:204});
  const {createSocialPush}=await load('social-push.js');let sent=[];
  const notify=createSocialPush(pool,async payload=>{assert(payload.tokens.every(t=>[state.pushA,state.pushB].includes(t)));sent.push(...payload.tokens);return {invalidTokens:[]};});
  await notify({recipientId:id,actorId:state.ids[1],type:'like'});assert.deepEqual(new Set(sent),new Set([state.pushA,state.pushB]));
  await call('/api/me/push-tokens',{method:'POST',token:raw,body:{token:state.pushA,platform:'android',socialEnabled:false,eventEnabled:true},status:204});
  sent=[];await notify({recipientId:id,actorId:state.ids[1],type:'like'});assert.deepEqual(sent,[state.pushB]);
  await call('/api/me/push-tokens',{method:'POST',token:raw,body:{token:state.pushA,platform:'android',socialEnabled:true,eventEnabled:true},status:204});
  const signed=(await call('/api/media/sign',{method:'POST',token:raw,body:{url:state.image}})).data.url;
  assert(new URL(signed).searchParams.get('sid'));
  const original=await image(signed);assert.equal(digest(Buffer.from(await original.arrayBuffer())),state.imageDigest);
  const thumb=await image(signed+'&w=384');await thumb.arrayBuffer();
  const u=new URL(signed);const repeated=await fetch(base+u.pathname+u.search+'&w=384',{headers:{'If-None-Match':thumb.headers.get('etag')},signal:AbortSignal.timeout(15000)});assert.equal(repeated.status,304);
  await call('/api/auth/logout',{method:'POST',token:login.token,body:{pushToken:state.pushB},status:204});
  await call('/api/me',{token:login.token,status:401});await call('/api/me',{token:raw});
  sent=[];await notify({recipientId:id,actorId:state.ids[1],type:'comment'});assert.deepEqual(sent,[state.pushA]);
  assert.equal((await image(signed)).status,200);
  const web=await call('/api/auth/login',{method:'POST',web:true,body:{email:state.email,password:state.password}});
  assert.equal(web.data.token,'cookie-session');const header=web.response.headers.get('set-cookie');assert.match(header,/HttpOnly/);assert.match(header,/Secure/);const cookie=header.split(';')[0];
  const check=await call('/api/auth/session',{cookie});assert.equal(check.data.authenticated,true);assert.match(check.response.headers.get('set-cookie'),/Max-Age=2592000/);
  await call('/api/me',{cookie});await call('/api/auth/logout',{method:'POST',web:true,cookie,body:{},status:204});await call('/api/me',{token:raw});
  await call('/api/me',{token:originalKey,status:401});
  const result={oldBearerPreserved:true,multiDeviceLogin:true,slidingExpiry:true,nearExpiryRenewal:true,oldImageUrl:true,newImageAndThumbnail:true,revalidated304:true,pushRegistrationAndPreferences:true,pushSessionIsolation:true,logoutOnlyCurrentDevice:true,webCookieLoginAndRenewal:true,databaseDigestRejected:true,noRealNotificationsSent:true};
  await fs.writeFile(backup+(base.endsWith(':18080')?'/candidate-verification.json':'/production-verification.json'),JSON.stringify(result),{mode:0o600});console.log(JSON.stringify(result));
 }else if(action==='firebase'){
  const {pushSessionPredicate}=await load('user-sessions.js');
  const [rows]=await pool.execute(`SELECT t.token,t.platform FROM device_push_tokens t JOIN users u ON u.id=t.user_id
   WHERE u.account_status='active' AND ${pushSessionPredicate('u')} AND t.token NOT LIKE 'qa-%' ORDER BY t.updated_at DESC LIMIT 20`);
  assert(rows.length,'No eligible push devices');
  const app=require('firebase-admin/app'),messaging=require('firebase-admin/messaging');
  const credential=process.env.FIREBASE_SERVICE_ACCOUNT_JSON?app.cert(JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT_JSON)):app.applicationDefault();
  const firebase=app.initializeApp({credential,projectId:process.env.FIREBASE_PROJECT_ID||'coscircle'},'sessions-release-dry-run');
  const result={dryRun:true,noRealNotificationsSent:true,checked:0,accepted:0,platforms:[],errors:{}};
  for(const row of rows){
   if(result.platforms.includes(row.platform))continue;
   result.checked++;
   try{await messaging.getMessaging(firebase).send({token:row.token,notification:{title:'CosCircle',body:'登入更新驗證'},data:{type:'like'},android:{priority:'high',notification:{channelId:'social_interactions'}}},true);result.accepted++;result.platforms.push(row.platform);}
   catch(error){const code=error.code||'unknown';result.errors[code]=(result.errors[code]||0)+1;}
  }
  await app.deleteApp(firebase);
  await fs.writeFile(backup+'/firebase-verification.json',JSON.stringify(result),{mode:0o600});console.log(JSON.stringify(result));
  assert(result.accepted>0,'FCM dry run rejected all devices');
 }else if(action==='device-push'){
  assert(state?.ids.length===2);
  const [rows]=await pool.execute("SELECT token FROM device_push_tokens WHERE user_id=? AND platform='android' AND token NOT LIKE 'qa-%'",[state.ids[0]]);
  assert.equal(rows.length,1,'Must target only the single isolated QA Android phone');
  await pool.execute('UPDATE device_push_tokens SET social_enabled=TRUE WHERE user_id=? AND token=?',[state.ids[0],rows[0].token]);
  const {createSocialPush}=await load('social-push.js');
  const {sendSocialPush}=await load('push-service.js');let sent=0,failed=0;
  const notify=createSocialPush(pool,async payload=>{
   const tokens=payload.tokens.filter(t=>t===rows[0].token);
   assert.equal(tokens.length,1);
   const result=await sendSocialPush({...payload,tokens});sent+=result.successCount;failed+=result.failureCount;return result;
  });
  await notify({recipientId:state.ids[0],actorId:state.ids[1],type:'comment'});
  assert.equal(sent,1);assert.equal(failed,0);
  const result={sent,failed,onlyIsolatedQaPhone:true};
  await fs.writeFile(backup+'/device-push-verification.json',JSON.stringify(result),{mode:0o600});console.log(JSON.stringify(result));
 }else if(action==='cleanup'){
  if(state){
   for(const id of state.ids)await pool.execute("DELETE FROM users WHERE id=? AND provider='qa_sessions' AND (provider_user_id=? OR provider_user_id=?)",[id,state.email,'actor-'+state.run]);
   for(const name of state.uploads){
    assert(/^[0-9a-f-]{36}\.png$/.test(name));
    await pool.execute('DELETE FROM account_uploads WHERE file_name=? AND user_id IS NULL',[name]);
    await pool.execute('DELETE FROM account_upload_cleanup WHERE file_name=?',[name]);
    await fs.rm('/var/lib/coscircle/uploads/'+name,{force:true});
    await fs.rm('/var/lib/coscircle/uploads/.variants-v1/'+name,{recursive:true,force:true});
   }
   const [[remaining]]=await pool.execute("SELECT COUNT(*) n FROM users WHERE provider='qa_sessions' AND (provider_user_id=? OR provider_user_id=?)",[state.email,'actor-'+state.run]);assert.equal(Number(remaining.n),0);
   await fs.rm(statePath,{force:true});
  }
  console.log(JSON.stringify({cleaned:true,temporaryCredentialsDeleted:true}));
 }else throw Error('Unknown action');
}finally{await pool.end();}
