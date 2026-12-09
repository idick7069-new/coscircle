import fs from 'node:fs/promises';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {pathToFileURL} from 'node:url';
import {execFileSync} from 'node:child_process';
const [release,backup,action,base='http://127.0.0.1:8080']=process.argv.slice(2);
assert(process.getuid()===0 && /^\/opt\/coscircle\/api\/releases\/[a-zA-Z0-9-]+$/.test(release));
assert(/^\/var\/backups\/coscircle\/location-sync-[a-zA-Z0-9]+$/.test(backup));
const require=createRequire(release+'/package.json');
Object.assign(process.env,require('dotenv').parse(await fs.readFile('/etc/coscircle/api.env')));
const load=name=>import(pathToFileURL(release+'/src/'+name));
const {createPool}=await load('db.js');const db=createPool();
let state;
try{state=JSON.parse(await fs.readFile(backup+'/map-state.json'));}catch(error){if(error.code!=='ENOENT')throw error;}
const save=()=>fs.writeFile(backup+'/map-state.json',JSON.stringify(state),{mode:0o600});
const call=async(route,{token,method='GET',body,status=200}={})=>{
 const r=await fetch(base+route,{method,headers:{'X-Forwarded-Proto':'https',...(token?{Authorization:'Bearer '+token}:{}),...(body?{'Content-Type':'application/json'}:{})},...(body?{body:JSON.stringify(body)}:{}),signal:AbortSignal.timeout(15000)});
 const data=r.status===204?null:await r.json();assert.equal(r.status,status,route+' '+(data?.error??''));return data;
};
try{
 if(action==='prepare'){
  assert(!state);
  execFileSync(process.execPath,[release+'/scripts/verify-user-sessions-on-vm.mjs',release,backup,'device-prepare',base],{stdio:['ignore','ignore','inherit']});
  const qa=JSON.parse(await fs.readFile(backup+'/qa-state.json'));
  state={owner:qa.ids[0],actor:qa.ids[1],raw:qa.raw,actorRaw:crypto.randomBytes(32).toString('hex'),run:crypto.randomUUID()};await save();
  const {issueUserSession}=await load('user-sessions.js'),{sessionDigest}=await load('release-security.js'),{inTransaction}=await load('db-transaction.js');
  await inTransaction(db,c=>issueUserSession(c,state.actor,sessionDigest(state.actorRaw)));
  await db.execute("INSERT INTO user_legal_consents(user_id,version) VALUES (?,'2026-10-28')",[state.actor]);
  const [event]=await db.execute(`INSERT INTO events(source_key,source_type,source_name,category,name,start_date,end_date,venue,description,status,is_test_event)
   VALUES (?,3,'隔離驗證','其他','[隔離QA] 位置同步',DATE_SUB(DATE(CONVERT_TZ(UTC_TIMESTAMP(),'+00:00','+08:00')),INTERVAL 1 DAY),DATE(CONVERT_TZ(UTC_TIMESTAMP(),'+00:00','+08:00')),'非真實場地','非真實活動；驗證後移除','approved',TRUE)`,['map-sync:'+state.run]);
  state.eventId=event.insertId;await save();
  for(const id of [state.owner,state.actor])await db.execute("INSERT INTO event_bookings(event_id,user_id,day_index,role) VALUES (?,?,2,'coser')",[state.eventId,id]);
  const [circle]=await db.execute("INSERT INTO circles(owner_user_id,name,invite_code,invite_url,is_test_circle) VALUES (?,'[隔離QA] 地圖同步',?,'',TRUE)",[state.owner,crypto.randomBytes(16).toString('hex')]);
  state.circleId=circle.insertId;await save();
  for(const id of [state.owner,state.actor])await db.execute('INSERT INTO circle_members(circle_id,user_id) VALUES (?,?)',[state.circleId,id]);
  console.log(JSON.stringify({prepared:true,isolated:true}));
 }else if(action==='verify'){
  assert(state?.eventId);const root='/api/events/'+state.eventId;const cursors=new Map();
  const sync=async(filter='all',day=2)=>{
   const key=filter+':'+day;const params=new URLSearchParams({dayIndex:String(day),filter,...(cursors.has(key)?{cursor:cursors.get(key)}:{})});
   const result=await call(root+'/locations/sync?'+params,{token:state.raw});cursors.set(key,result.cursor);return result;
  };
  await db.execute('DELETE FROM user_blocks WHERE (blocker_user_id=? AND blocked_user_id=?) OR (blocker_user_id=? AND blocked_user_id=?)',[state.owner,state.actor,state.actor,state.owner]);
  await db.execute('INSERT IGNORE INTO circle_members(circle_id,user_id) VALUES (?,?)',[state.circleId,state.actor]);
  const share=()=>call(root+'/location',{token:state.actorRaw,method:'PUT',status:204,body:{dayIndex:2,latitude:25,longitude:121,visibility:'circle',expiresInMinutes:30}});
  await share();
  const old=await call(root+'/locations',{token:state.raw});assert(Array.isArray(old));assert.equal(old.length,1);
  const first=await sync();assert(first.reset);assert.equal(first.updates.length,1);
  const unchanged=await sync();assert.equal(unchanged.reset,false);assert.equal(unchanged.updates.length,0);assert.equal(unchanged.removed.length,0);
  await call(root+'/location/coordinates',{token:state.actorRaw,method:'PUT',status:204,body:{dayIndex:2,latitude:25.01,longitude:121}});
  const changed=await sync();assert.equal(changed.updates.length,1);assert('latitude' in changed.updates[0]);assert(!('nickname' in changed.updates[0]));assert(!('avatarUrl' in changed.updates[0]));assert(changed.version>first.version);
  assert.equal((await sync('all',1)).updates.length,0);
  await db.execute('DELETE FROM follows WHERE follower_user_id=? AND followed_user_id=?',[state.owner,state.actor]);
  await db.execute('DELETE FROM friendships WHERE user_low_id=LEAST(?,?) AND user_high_id=GREATEST(?,?)',[state.owner,state.actor,state.owner,state.actor]);
  assert.equal((await sync('friends')).updates.length,0);assert.equal((await sync('followed')).updates.length,0);
  await db.execute('INSERT INTO follows(follower_user_id,followed_user_id) VALUES (?,?)',[state.owner,state.actor]);assert.equal((await sync('followed')).updates.length,1);
  await db.execute("INSERT INTO friendships(user_low_id,user_high_id,requester_id,recipient_id,status,introduction) VALUES (LEAST(?,?),GREATEST(?,?),?,?,'accepted','隔離測試')",[state.owner,state.actor,state.owner,state.actor,state.actor,state.owner]);
  assert.equal((await sync('friends')).updates.length,1);assert.equal((await sync('circle')).updates.length,1);
  for(const [blocker,blocked] of [[state.owner,state.actor],[state.actor,state.owner]]){
   await db.execute('INSERT INTO user_blocks(blocker_user_id,blocked_user_id) VALUES (?,?)',[blocker,blocked]);
   assert.deepEqual((await sync()).removed,[String(state.actor)]);assert.equal((await call(root+'/locations',{token:state.raw})).length,0);
   await db.execute('DELETE FROM user_blocks WHERE blocker_user_id=? AND blocked_user_id=?',[blocker,blocked]);assert.equal((await sync()).updates.length,1);
  }
  await db.execute('DELETE FROM circle_members WHERE circle_id=? AND user_id=?',[state.circleId,state.actor]);assert.deepEqual((await sync()).removed,[String(state.actor)]);
  await db.execute('INSERT INTO circle_members(circle_id,user_id) VALUES (?,?)',[state.circleId,state.actor]);assert.equal((await sync()).updates.length,1);
  await db.execute('UPDATE shared_locations SET expires_at=DATE_ADD(UTC_TIMESTAMP(),INTERVAL 2 SECOND) WHERE event_id=? AND user_id=?',[state.eventId,state.actor]);await sync();
  await new Promise(resolve=>setTimeout(resolve,2400));assert.deepEqual((await sync()).removed,[String(state.actor)]);
  await call(root+'/location/coordinates',{token:state.actorRaw,method:'PUT',body:{dayIndex:2,latitude:25,longitude:121},status:409});
  await share();assert.equal((await sync()).updates.length,1);
  await call(root+'/location',{token:state.actorRaw,method:'DELETE',body:{},status:204});assert.deepEqual((await sync()).removed,[String(state.actor)]);
  await call(root+'/locations/sync?dayIndex=2&filter=unknown',{token:state.raw,status:400});await call(root+'/locations/sync?dayIndex=2',{status:401});
  const report={legacyArrayCompatible:true,initialAndUnchanged:true,sparseCoordinates:true,serverDayAndFilters:true,bidirectionalBlocks:true,circleRemoval:true,naturalExpiry:true,expiredUpdateRejected:true,stopSharing:true,invalidFiltersDenied:true};
  const filename=base.endsWith(':18080')?'candidate-map-verification.json':'production-map-verification.json';
  await fs.writeFile(backup+'/'+filename,JSON.stringify(report),{mode:0o600});console.log(JSON.stringify(report));
 }else if(action==='cleanup'){
  if(state){
   if(state.eventId)await db.execute('DELETE FROM events WHERE id=? AND is_test_event=TRUE AND source_key=?',[state.eventId,'map-sync:'+state.run]);
   if(state.circleId)await db.execute('DELETE FROM circles WHERE id=? AND owner_user_id=? AND is_test_circle=TRUE',[state.circleId,state.owner]);
   await fs.rm(backup+'/map-state.json',{force:true});
  }
  execFileSync(process.execPath,[release+'/scripts/verify-user-sessions-on-vm.mjs',release,backup,'cleanup',base],{stdio:['ignore','ignore','inherit']});
  console.log(JSON.stringify({cleaned:true,credentialsDeleted:true}));
 }else throw Error('Unknown action');
}finally{await db.end();}
