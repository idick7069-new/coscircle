import {seedLegacySessions} from '../test-support/legacy-sessions.js';
import test from 'node:test';
import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import {createSocialPush,pushPreferences} from './social-push.js';

test('per-device social preference, block, suspension, expired session and fixture isolation filter delivery',async()=>{
 const db=new DatabaseSync(':memory:');db.function('UTC_TIMESTAMP',()=> '2026-12-02');
 db.exec(`CREATE TABLE users(id INTEGER PRIMARY KEY,account_status TEXT DEFAULT 'active',session_token TEXT DEFAULT 'digest',session_expires_at TEXT DEFAULT '2027',is_test_account INTEGER DEFAULT 0,is_admin INTEGER DEFAULT 0,can_view_test_data INTEGER DEFAULT 0);
 CREATE TABLE device_push_tokens(user_id INTEGER, token TEXT, social_enabled INTEGER,event_enabled INTEGER);
 CREATE TABLE user_blocks(blocker_user_id INTEGER,blocked_user_id INTEGER);
 INSERT INTO users(id)VALUES(1),(2);
 INSERT INTO device_push_tokens VALUES(2,'social-on',1,0),(2,'event-only',0,1);`);
 seedLegacySessions(db);
 const pool={execute:async(sql,args)=>{const stmt=db.prepare(sql);return stmt.columns().length?[stmt.all(...args)]:[stmt.run(...args)];}};
 const sent=[];const notify=createSocialPush(pool,async p=>{sent.push(p);return {invalidTokens:[]};});
 const data={actorId:1,recipientId:2,type:'friend_invite'};
 try{
 await notify(data);assert.deepEqual(sent[0].tokens,['social-on']);
 await notify({...data,recipientId:1});assert.equal(sent.length,1);
 db.exec('INSERT INTO user_blocks VALUES(2,1)');await notify(data);assert.equal(sent.length,1);
 db.exec("DELETE FROM user_blocks;UPDATE users SET account_status='suspended' WHERE id=1");await notify(data);assert.equal(sent.length,1);
 db.exec("UPDATE users SET account_status='active',is_test_account=1 WHERE id=1");await notify(data);assert.equal(sent.length,1);
 db.exec('UPDATE users SET can_view_test_data=1 WHERE id=2');await notify(data);assert.equal(sent.length,2);
 db.exec("UPDATE user_sessions SET expires_at_ms=0 WHERE user_id=2");await notify(data);assert.equal(sent.length,2);
 }finally{db.close();}
});

test('preferences require two booleans; legacy registration leaves existing choices unchanged',()=>{
 assert.equal(pushPreferences({}),null);
 for(const socialEnabled of [true,false])for(const eventEnabled of [true,false])assert.deepEqual(pushPreferences({socialEnabled,eventEnabled}),[socialEnabled,eventEnabled]);
 for(const body of [{socialEnabled:true},{socialEnabled:'false',eventEnabled:true}])assert.throws(()=>pushPreferences(body),{code:'invalid_push_preferences'});
});
