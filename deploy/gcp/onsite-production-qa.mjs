import fs from 'node:fs';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import os from 'node:os';
import {createRequire} from 'node:module';
assert.equal(process.getuid(),0);
assert.equal(os.hostname().split('.')[0],'coscircle-free-vm');
const require=createRequire(process.cwd()+'/package.json');
const env=require('dotenv').parse(fs.readFileSync('/etc/coscircle/api.env'));
const db=await require('mysql2/promise').createConnection({host:env.MYSQL_HOST||'127.0.0.1',user:env.MYSQL_USER,password:env.MYSQL_PASSWORD,database:env.MYSQL_DATABASE||'coscircle',timezone:'Z'});
await db.query("SET time_zone='+00:00'");
const run=crypto.randomUUID();
const users=[];let circleId,eventId,dayIndex;
const results=[];
const selected=new Set(process.argv.slice(2));
async function call(actor,path,{method='GET',body}={}){
 const r=await fetch('https://coscircle.app/api'+path,{method,headers:{'Content-Type':'application/json',...(actor?{Authorization:'Bearer '+actor.token}:{})},body:body===undefined?undefined:JSON.stringify(body),signal:AbortSignal.timeout(15000)});
 const text=await r.text();let data=null;try{data=JSON.parse(text);}catch{}
 return {status:r.status,data};
}
async function check(name,fn){if(selected.size&&!selected.has(name))return;try{await fn();results.push({name,ok:true});}catch(e){results.push({name,ok:false,reason:e instanceof assert.AssertionError?'assertion_failed':e.name,...(e instanceof assert.AssertionError?{actual:e.actual,expected:e.expected}:{})});}}
const paths=(suffix)=>'/events/'+eventId+suffix;
const pos={latitude:25.033,longitude:121.565}; // Synthetic landmark, never device GPS.
try{
 const [[event]]=await db.query("SELECT id,DATEDIFF(DATE(CONVERT_TZ(UTC_TIMESTAMP(),'+00:00','+08:00')),start_date)+1 AS dayIndex FROM events WHERE is_test_event=TRUE AND status='approved' AND DATE(CONVERT_TZ(UTC_TIMESTAMP(),'+00:00','+08:00')) BETWEEN start_date AND end_date ORDER BY id DESC LIMIT 1");
 assert.ok(event,'An active isolated demo event is required');eventId=event.id;dayIndex=event.dayIndex;
 for(const role of ['owner','member','outsider']){
  const token=crypto.randomBytes(32).toString('hex');const code=crypto.randomBytes(12).toString('hex');
  const [u]=await db.execute("INSERT INTO users(provider,provider_user_id,public_code,nickname,bio,onboarding_completed,is_test_account,can_view_test_data,session_token,session_expires_at) VALUES('onsite-qa',?,?,?,'',TRUE,TRUE,TRUE,?,DATE_ADD(UTC_TIMESTAMP(),INTERVAL 15 MINUTE))",[run+'-'+role,code,'[隔離QA] 現場 '+role,'sha256:'+crypto.createHash('sha256').update(token).digest('hex')]);
  const a={id:u.insertId,token,role};users.push(a);
  await db.execute("INSERT INTO event_bookings(event_id,user_id,day_index,role) VALUES(?,?,?,'self')",[eventId,a.id,dayIndex]);
  const legal=await call(a,'/me/legal',{method:'POST',body:{version:'2026-10-28',accepted:true}});assert.equal(legal.status,200);
 }
 const [owner,member,outsider]=users;
 const invite='QA-'+crypto.randomBytes(12).toString('hex');
 const [c]=await db.execute("INSERT INTO circles(owner_user_id,name,invite_code,invite_url,is_test_circle) VALUES(?, '[隔離QA] 現場功能',?,'',TRUE)",[owner.id,invite]);circleId=c.insertId;
 await db.execute('INSERT INTO circle_members(circle_id,user_id) VALUES(?,?),(?,?)',[circleId,owner.id,circleId,member.id]);
 const share=(visibility='circle')=>call(owner,paths('/location'),{method:'PUT',body:{...pos,dayIndex,visibility,expiresInMinutes:15}});
 const locations=async actor=>(await call(actor,paths('/locations'))).data;
 await check('unauthenticated_access_denied',async()=>assert.equal((await call(null,paths('/locations'))).status,401));
 await check('share_today_location',async()=>{assert.equal((await share()).status,204);assert.ok((await locations(owner)).some(l=>String(l.userId)===String(owner.id)));});
 await check('circle_visibility',async()=>{assert.ok((await locations(member)).some(l=>String(l.userId)===String(owner.id)));assert.ok(!(await locations(outsider)).some(l=>String(l.userId)===String(owner.id)));});
 await check('coordinate_update_preserves_expiry_and_visibility',async()=>{
  const [[before]]=await db.execute('SELECT expires_at,visibility FROM shared_locations WHERE event_id=? AND user_id=?',[eventId,owner.id]);
  assert.equal((await call(owner,paths('/location/coordinates'),{method:'PUT',body:{dayIndex,latitude:25.034,longitude:121.566}})).status,204);
  const [[after]]=await db.execute('SELECT expires_at,visibility,latitude FROM shared_locations WHERE event_id=? AND user_id=?',[eventId,owner.id]);
  assert.equal(String(after.expires_at),String(before.expires_at));assert.equal(after.visibility,before.visibility);assert.equal(Number(after.latitude),25.034);
 });
 await check('wrong_day_share_denied',async()=>assert.equal((await call(owner,paths('/location'),{method:'PUT',body:{...pos,dayIndex:dayIndex+1,visibility:'public',expiresInMinutes:15}})).status,403));
 await check('invalid_location_coordinates_rejected',async()=>assert.equal((await call(owner,paths('/location'),{method:'PUT',body:{latitude:91,longitude:121,dayIndex,visibility:'public'}})).status,400));
 await check('public_location_requires_same_day_booking',async()=>{assert.equal((await share('public')).status,204);assert.ok((await locations(outsider)).some(l=>String(l.userId)===String(owner.id)));await db.execute('DELETE FROM event_bookings WHERE event_id=? AND user_id=?',[eventId,outsider.id]);assert.ok(!(await locations(outsider)).some(l=>String(l.userId)===String(owner.id)));});
 await check('followed_location_requires_follow',async()=>{assert.equal((await share('followed')).status,204);assert.ok(!(await locations(member)).some(l=>String(l.userId)===String(owner.id)));await db.execute('INSERT INTO follows(follower_user_id,followed_user_id) VALUES(?,?)',[member.id,owner.id]);assert.ok((await locations(member)).some(l=>String(l.userId)===String(owner.id)));});
 await check('block_hides_shared_location',async()=>{await db.execute('INSERT INTO user_blocks(blocker_user_id,blocked_user_id) VALUES(?,?)',[owner.id,member.id]);assert.ok(!(await locations(member)).some(l=>String(l.userId)===String(owner.id)));await db.execute('DELETE FROM user_blocks WHERE blocker_user_id=? AND blocked_user_id=?',[owner.id,member.id]);});
 await check('expired_location_hidden_and_cannot_update',async()=>{await db.execute('UPDATE shared_locations SET expires_at=DATE_SUB(UTC_TIMESTAMP(),INTERVAL 1 MINUTE) WHERE event_id=? AND user_id=?',[eventId,owner.id]);assert.ok(!(await locations(member)).some(l=>String(l.userId)===String(owner.id)));assert.equal((await call(owner,paths('/location/coordinates'),{method:'PUT',body:{...pos,dayIndex}})).status,409);});
 await check('stop_share_removes_location',async()=>{await share();assert.equal((await call(owner,paths('/location'),{method:'DELETE'})).status,204);assert.ok(!(await locations(owner)).some(l=>String(l.userId)===String(owner.id)));});
 const meetAt=new Date(Date.now()+20*60000).toISOString();const meeting={circleId,...pos,description:'[隔離QA] 地標測試，非真實集合',meetAt};let meetupId;
 await check('create_meetup',async()=>{const r=await call(owner,paths('/meetups'),{method:'POST',body:meeting});assert.equal(r.status,201);meetupId=r.data.id;assert.ok(meetupId);});
 await check('meetup_visible_only_to_circle',async()=>{assert.ok((await call(member,paths('/meetups'))).data.some(m=>m.id===meetupId));assert.ok(!(await call(outsider,paths('/meetups'))).data.some(m=>m.id===meetupId));});
 await check('meetup_time_retains_utc_instant',async()=>{const m=(await call(member,paths('/meetups'))).data.find(m=>m.id===meetupId);assert.ok(Math.abs(Date.parse(m.meetAt)-Date.parse(meetAt))<1000);});
 await check('non_creator_cannot_update',async()=>assert.equal((await call(member,paths('/meetups/'+meetupId),{method:'PUT',body:{...meeting,description:'not allowed'}})).status,404));
 await check('owner_updates_meetup',async()=>{assert.equal((await call(owner,paths('/meetups/'+meetupId),{method:'PUT',body:{...meeting,latitude:25.035,description:'[隔離QA] 更新後集合點'}})).status,204);const m=(await call(member,paths('/meetups'))).data.find(m=>m.id===meetupId);assert.equal(Number(m.latitude),25.035);});
 await check('non_creator_delete_does_not_remove',async()=>{await call(member,paths('/meetups/'+meetupId),{method:'DELETE'});assert.ok((await call(owner,paths('/meetups'))).data.some(m=>m.id===meetupId));});
 await check('outsider_cannot_create_meetup',async()=>assert.equal((await call(outsider,paths('/meetups'),{method:'POST',body:meeting})).status,403));
 await check('block_hides_meetup',async()=>{await db.execute('INSERT INTO user_blocks(blocker_user_id,blocked_user_id) VALUES(?,?)',[owner.id,member.id]);assert.ok(!(await call(member,paths('/meetups'))).data.some(m=>m.id===meetupId));await db.execute('DELETE FROM user_blocks WHERE blocker_user_id=? AND blocked_user_id=?',[owner.id,member.id]);});
 await check('invalid_update_does_not_change_meetup',async()=>{
  const r=await call(owner,paths('/meetups/'+meetupId),{method:'PUT',body:{...meeting,latitude:999}});
  assert.equal(r.status,400);
  const m=(await call(member,paths('/meetups'))).data.find(m=>m.id===meetupId);
  assert.equal(Number(m.latitude),25.035);
 });
 await check('unchanged_past_meetup_time_can_update_coordinates',async()=>{
  const past=new Date(Math.floor((Date.now()-120000)/1000)*1000).toISOString();
  await db.execute("UPDATE event_meeting_points SET meet_at=? WHERE id=? AND creator_user_id=?",[past.slice(0,19).replace('T',' '),meetupId,owner.id]);
  assert.equal((await call(owner,paths('/meetups/'+meetupId),{method:'PUT',body:{...meeting,meetAt:past,latitude:25.036}})).status,204);
  assert.equal((await call(owner,paths('/meetups/'+meetupId),{method:'PUT',body:{...meeting,meetAt:new Date(Date.parse(past)-60000).toISOString()}})).status,400);
 });
 await check('cancel_meetup',async()=>{assert.equal((await call(owner,paths('/meetups/'+meetupId),{method:'DELETE'})).status,204);assert.ok(!(await call(member,paths('/meetups'))).data.some(m=>m.id===meetupId));});
 await check('tomorrow_meetup_rejected_instead_of_disappearing',async()=>{
  const tomorrow=new Date(Date.now()+86400000).toISOString();
  const r=await call(owner,paths('/meetups'),{method:'POST',body:{...meeting,meetAt:tomorrow}});
  assert.equal(r.status,400);assert.equal(r.data.error,'meetup_time_not_today');
 });
 await check('new_past_meetup_rejected',async()=>{
  const r=await call(owner,paths('/meetups'),{method:'POST',body:{...meeting,meetAt:new Date(Date.now()-120000).toISOString()}});
  assert.equal(r.status,400);assert.equal(r.data.error,'meetup_time_in_past');
 });
 await check('formal_venue_coordinates_available_for_default',async()=>{
  const [[formal]]=await db.execute("SELECT id FROM events WHERE is_test_event=FALSE AND status='approved' ORDER BY id DESC LIMIT 1");
  const r=await call(owner,'/events/'+formal.id+'/venue-location');
  assert.equal(r.status,200);assert.equal(r.data.status,'success');
  assert.ok(Number.isFinite(r.data.latitude)&&Math.abs(r.data.latitude)<=90);
  assert.ok(Number.isFinite(r.data.longitude)&&Math.abs(r.data.longitude)<=180);
 });
 await check('invalid_meetup_coordinates_rejected',async()=>{const r=await call(owner,paths('/meetups'),{method:'POST',body:{...meeting,latitude:999}});assert.equal(r.status,400);});
 await check('invalid_meetup_time_returns_validation_error',async()=>{const r=await call(owner,paths('/meetups'),{method:'POST',body:{...meeting,meetAt:'not-a-date'}});assert.equal(r.status,400);});
}catch(e){
 results.push({name:'qa_setup_or_execution',ok:false,reason:e.code||e.name});
}finally{
 if(circleId)await db.execute('DELETE FROM circles WHERE id=? AND is_test_circle=TRUE AND owner_user_id=?',[circleId,users[0].id]);
 for(const u of users)await db.execute("DELETE FROM users WHERE id=? AND provider='onsite-qa' AND provider_user_id=?",[u.id,run+'-'+u.role]);
 const [[left]]=await db.execute("SELECT COUNT(*) AS n FROM users WHERE provider='onsite-qa' AND provider_user_id LIKE ?",[run+'%']);
 await db.end();
 const report={date:new Date().toISOString(),eventId,dayIndex,syntheticCoordinates:true,existingUserSessionsChanged:false,realPushRecipients:0,temporaryUsersRemoved:left.n===0,passed:results.filter(r=>r.ok).length,failed:results.filter(r=>!r.ok).length,results};
 console.log(JSON.stringify(report,null,2));
 if(report.failed)process.exitCode=2;
}
