import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import dotenv from 'dotenv';
import {createPool} from '../src/db.js';
import {sessionDigest} from '../src/release-security.js';
import {createSocialPush} from '../src/social-push.js';
dotenv.config({path:'/etc/coscircle/api.env',quiet:true});
const pool=createPool();
const run=crypto.randomUUID();
const session=crypto.randomBytes(32).toString('hex');
const token='qa-social-'+crypto.randomBytes(32).toString('hex');
let id;let checks=0;
try {
 const [r]=await pool.execute(`INSERT INTO users(provider,provider_user_id,public_code,nickname,is_test_account,can_view_test_data,session_token,session_expires_at)
 VALUES('qa',?,?,?,TRUE,TRUE,?,DATE_ADD(UTC_TIMESTAMP(),INTERVAL 15 MINUTE))`,[run,run,'QA notification '+run,sessionDigest(session)]);
 id=r.insertId;
 const request=async body=>fetch('https://coscircle.app/api/me/push-tokens',{method:'POST',headers:{authorization:'Bearer '+session,'content-type':'application/json'},body:JSON.stringify({token,platform:'android',...body})});
 for(const [socialEnabled,eventEnabled] of [[true,false],[false,true],[true,true],[false,false]]){
  assert.equal((await request({socialEnabled,eventEnabled})).status,204);
  const [[row]]=await pool.execute('SELECT social_enabled,event_enabled FROM device_push_tokens WHERE user_id=? AND token=?',[id,token]);
  assert.equal(Boolean(row.social_enabled),socialEnabled);assert.equal(Boolean(row.event_enabled),eventEnabled);checks+=3;
 }
 assert.equal((await request({})).status,204);
 const [[legacy]]=await pool.execute('SELECT social_enabled,event_enabled FROM device_push_tokens WHERE user_id=? AND token=?',[id,token]);
 assert.equal(Number(legacy.social_enabled),0);assert.equal(Number(legacy.event_enabled),0);checks+=3;
 assert.equal((await request({socialEnabled:'true',eventEnabled:true})).status,400);checks++;
 // Exercise production recipient filtering with an injected sender; never contact FCM.
 const sent=[];const deliver=createSocialPush(pool,async p=>{sent.push(p);return {invalidTokens:[]};});
 await deliver({actorId:id,recipientId:id,type:'like'});assert.equal(sent.length,0);checks++;
 const deleted=await fetch('https://coscircle.app/api/me/push-tokens',{method:'DELETE',headers:{authorization:'Bearer '+session,'content-type':'application/json'},body:JSON.stringify({token})});
 assert.equal(deleted.status,204);checks++;
 console.log(JSON.stringify({ok:true,checks,noRealPushesSent:true}));
} finally {
 if(id){await pool.execute('DELETE FROM device_push_tokens WHERE user_id=?',[id]);await pool.execute('DELETE FROM users WHERE id=? AND provider=? AND provider_user_id=?',[id,'qa',run]);}
 await pool.end();
}
