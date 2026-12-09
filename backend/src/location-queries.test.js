import assert from 'node:assert/strict';
import test from 'node:test';
import {DatabaseSync} from 'node:sqlite';
import {sharedLocationsQuery, updateLocationCoordinatesQuery} from './location-queries.js';
import {createLocationSync} from './location-sync.js';

function fixture() {
  const db = new DatabaseSync(':memory:');
  db.function('DATE_FORMAT', (date, _format) => date);
  db.function('LEAST', (a, b) => Math.min(a, b));
  db.function('GREATEST', (a, b) => Math.max(a, b));
  db.function('UNIX_TIMESTAMP', (date) => date == null ? null : Date.parse(`${date.replace(' ', 'T')}Z`) / 1000);
  db.exec(`CREATE TABLE users(id INTEGER,public_code TEXT,nickname TEXT,avatar_url TEXT,account_status TEXT DEFAULT 'active');
    CREATE TABLE shared_locations(event_id INTEGER,user_id INTEGER,day_index INTEGER,latitude REAL,longitude REAL,visibility TEXT,shared_at TEXT,expires_at TEXT);
    CREATE TABLE event_bookings(event_id INTEGER,user_id INTEGER,day_index INTEGER,role TEXT,work_id INTEGER,character_name TEXT,outfit_image_url TEXT,interaction_tags TEXT,available_time TEXT,presence_status TEXT);
    CREATE TABLE works(id INTEGER,name TEXT);
    CREATE TABLE follows(follower_user_id INTEGER,followed_user_id INTEGER);
    CREATE TABLE user_blocks(blocker_user_id INTEGER,blocked_user_id INTEGER);
    CREATE TABLE circle_members(circle_id INTEGER,user_id INTEGER);
    CREATE TABLE friendships(user_low_id INTEGER,user_high_id INTEGER,status TEXT);
    INSERT INTO users(id,public_code,nickname,avatar_url) VALUES (1,'one','viewer',''),(2,'two','peer','');
    INSERT INTO shared_locations VALUES (10,2,2,25,121,'circle','2026-01-01 00:00:00','2099-01-01 00:00:00');
    INSERT INTO event_bookings(event_id,user_id,day_index) VALUES (10,1,2),(10,2,2);
    INSERT INTO circle_members VALUES (1,1),(1,2),(2,1),(2,2);`);
  db.exec("ALTER TABLE users ADD COLUMN is_test_account INTEGER DEFAULT 0");
  return db;
}

function syncFixture(t,options={}) {
 const db=fixture();t.after(()=>db.close());
 const sync=createLocationSync({execute:async(sql,p)=>[db.prepare(sql).all(...p)]},options);
 const read=(extra={})=>sync({userId:1,session:'viewer-session',eventId:10,dayIndex:2,...extra});
 return {db,read};
}
test('sync sends an initial snapshot then only coordinate changes; unchanged polls are small',async t=>{
 const {db,read}=syncFixture(t);const first=await read();assert(first.reset);assert.equal(first.updates.length,1);
 const unchanged=await read({cursor:first.cursor});assert.equal(unchanged.reset,false);assert.deepEqual(unchanged.updates,[]);assert.equal(unchanged.version,first.version);
 db.exec('UPDATE shared_locations SET latitude=26');
 const changed=await read({cursor:first.cursor});assert(changed.version>first.version);assert.deepEqual(Object.keys(changed.updates[0]).sort(),['latitude','userId']);
});
for(const change of ["INSERT INTO user_blocks VALUES(1,2)","INSERT INTO user_blocks VALUES(2,1)","DELETE FROM circle_members WHERE user_id=2","UPDATE shared_locations SET expires_at='2000-01-01'","DELETE FROM shared_locations","UPDATE users SET account_status='suspended' WHERE id=2"]){
 test('sync removes previously visible locations after '+change,async t=>{
  const {db,read}=syncFixture(t);const first=await read();db.exec(change);const delta=await read({cursor:first.cursor});assert.deepEqual(delta.removed,['2']);assert.deepEqual(delta.updates,[]);
 });
}
test('sync filters in SQL, scopes day/user/session/filter and resets on eviction',async t=>{
 let now=0;const {db,read}=syncFixture(t,{now:()=>now,ttlMs:100});
 const first=await read();
 for(const filter of ['friends','followed'])assert.equal((await read({filter,cursor:first.cursor})).updates.length,0);
 db.exec("INSERT INTO friendships VALUES(1,2,'accepted');INSERT INTO follows VALUES(1,2)");
 for(const filter of ['friends','followed','circle'])assert.equal((await read({filter})).updates.length,1);
 assert.equal((await read({dayIndex:1})).updates.length,0);
 assert((await read({session:'different',cursor:first.cursor})).reset);
 assert((await read({userId:2,cursor:first.cursor})).reset);
 now=101;assert((await read({cursor:first.cursor})).reset);
 await assert.rejects(read({filter:'all;DROP TABLE users'}),{code:'invalid_location_sync'});
});
test('sync restores permitted members, detects metadata and visibility changes without coordinate movement',async t=>{
 const {db,read}=syncFixture(t);const first=await read();db.exec('DELETE FROM circle_members WHERE user_id=2');
 const hidden=await read({cursor:first.cursor});db.exec('INSERT INTO circle_members VALUES(1,2)');
 const restored=await read({cursor:hidden.cursor});assert.equal(restored.updates[0].nickname,'peer');
 db.exec("UPDATE users SET nickname='changed' WHERE id=2");const changed=await read({cursor:restored.cursor});assert.equal(changed.updates[0].nickname,'changed');
});
test('natural expiry without a write removes a marker on the next poll',async t=>{
 const {db,read}=syncFixture(t);let clock='2026-12-09 04:00:00';
 db.function('CURRENT_TIMESTAMP',()=>clock);
 db.exec("UPDATE shared_locations SET expires_at='2026-12-09 04:01:00'");
 const first=await read();assert.equal(first.updates.length,1);
 clock='2026-12-09 04:02:00';const next=await read({cursor:first.cursor});assert.deepEqual(next.removed,['2']);
});
test('bounded cache eviction resets cleanly rather than applying an unknown baseline',async t=>{
 const {read}=syncFixture(t,{maxFrames:1});const first=await read();
 await read({filter:'circle'});assert((await read({cursor:first.cursor})).reset);
});
test('1000-marker unchanged polls and single-coordinate patches avoid full profile retransmission',async()=>{
 let rows=Array.from({length:1000},(_,i)=>({userId:i+1,dayIndex:2,nickname:'測試同好',avatarUrl:'https://coscircle.app/uploads/fixture.png',latitude:25,longitude:121,workName:'測試作品'}));
 const read=createLocationSync({execute:async()=>[rows]});const options={userId:1,session:'synthetic',eventId:10,dayIndex:2};
 const first=await read(options);const empty=await read({...options,cursor:first.cursor});
 rows=rows.map((r,i)=>i===0?{...r,latitude:26}:r);
 const changed=await read({...options,cursor:first.cursor});
 assert(Buffer.byteLength(JSON.stringify(empty))<Buffer.byteLength(JSON.stringify(first))/100);
 assert(Buffer.byteLength(JSON.stringify(changed))<Buffer.byteLength(JSON.stringify(first))/100);
 assert.deepEqual(changed.updates,[{userId:1,latitude:26}]);
});

test('two shared circles still produce exactly one location per peer/day', () => {
  const db = fixture();
  try {
    const rows = db.prepare(sharedLocationsQuery()).all(1,1,1,1,1,1,1,1,10,1);
    assert.equal(rows.length, 1);
    assert.equal(rows[0].userId, 2);
    assert.equal(rows[0].dayIndex, 2);
  } finally {db.close();}
});

test('suspended accounts no longer appear on the live map', () => {
  const db = fixture();
  try {
    assert.equal(db.prepare(sharedLocationsQuery()).all(1,1,1,1,1,1,1,1,10,1).length, 1);
    db.exec("UPDATE users SET account_status='suspended' WHERE id=2");
    assert.equal(db.prepare(sharedLocationsQuery()).all(1,1,1,1,1,1,1,1,10,1).length, 0);
  } finally { db.close(); }
});

test('blocks and public-location same-day attendance remain enforced', () => {
  const db = fixture();
  try {
    db.exec("UPDATE shared_locations SET visibility='public'; DELETE FROM event_bookings WHERE user_id=1;");
    assert.equal(db.prepare(sharedLocationsQuery()).all(1,1,1,1,1,1,1,1,10,1).length, 0);
    db.exec('INSERT INTO event_bookings(event_id,user_id,day_index) VALUES(10,1,2); INSERT INTO user_blocks VALUES(2,1);');
    assert.equal(db.prepare(sharedLocationsQuery()).all(1,1,1,1,1,1,1,1,10,1).length, 0);
  } finally {db.close();}
});

test('friend filter metadata never grants private circle or followed visibility', () => {
  const db = fixture();
  try {
    db.exec("INSERT INTO friendships VALUES(1,2,'accepted'); DELETE FROM circle_members;");
    const read = () => db.prepare(sharedLocationsQuery()).all(1,1,1,1,1,1,1,1,10,1);
    assert.equal(read().length, 0);
    db.exec("UPDATE shared_locations SET visibility='followed'");
    assert.equal(read().length, 0);
    db.exec("UPDATE shared_locations SET visibility='public'");
    assert.equal(read()[0].isFriend, 1);
    db.exec("UPDATE friendships SET status='pending'");
    assert.equal(read()[0].isFriend, 0);
  } finally { db.close(); }
});

test('coordinate updates preserve visibility, date and expiry; expired rows stay unchanged', () => {
  const db = fixture();
  try {
    assert.equal(db.prepare(updateLocationCoordinatesQuery).run(24,120,10,2,2).changes, 1);
    const row = db.prepare('SELECT * FROM shared_locations').get();
    assert.equal(row.visibility, 'circle');
    assert.equal(row.day_index, 2);
    assert.equal(row.expires_at, '2099-01-01 00:00:00');
    db.exec("UPDATE shared_locations SET expires_at='2000-01-01 00:00:00'");
    assert.equal(db.prepare(updateLocationCoordinatesQuery).run(23,119,10,2,2).changes, 0);
  } finally {db.close();}
});
