import test from 'node:test';
import assert from 'node:assert/strict';
import {EventEmitter} from 'node:events';
import express from 'express';
import {createDatabaseProbe, createHealthHandler} from './health.js';

function connection(run) {
  const db = new EventEmitter();
  db.destroyed = 0;
  db.destroy = () => {db.destroyed++;};
  db.query = (options, callback) => {assert.equal(options.sql, 'SELECT 1 AS ready'); run?.(db, callback);};
  return db;
}
function response() {
  return {code:200, headers:{}, set(name,value){this.headers[name]=value;return this;},
    status(code){this.code=code;return this;},json(body){this.body=body;return this;}};
}

test('database probe performs a real SELECT with the configured database and always destroys the connection', async () => {
  const db=connection((_,cb)=>cb(null,[{ready:1}]));
  let options;
  const probe=createDatabaseProbe({connect:value=>{options=value;return db;},options:{host:'db.invalid',database:'coscircle',password:'fixture-only'},timeoutMs:100});
  assert.equal(await probe(),true);assert.equal(options.database,'coscircle');assert.equal(options.connectTimeout,100);assert.equal(db.destroyed,1);
});
for (const kind of ['refused','query_error','socket_error','invalid_result']) {
 test('database probe fails closed without leaking connection details: '+kind, async () => {
  const db=connection((conn,cb)=>{
   if(kind==='socket_error')conn.emit('error',Error('secret credentials'));
   else if(kind==='invalid_result')cb(null,[{ready:0}]);
   else cb(Object.assign(Error('secret credentials'),{code:kind==='refused'?'ECONNREFUSED':'ER_ACCESS_DENIED_ERROR'}));
  });
  assert.equal(await createDatabaseProbe({connect:()=>db,timeoutMs:100})(),false);assert.equal(db.destroyed,1);
 });
}
test('hung connect/query is bounded and its connection is destroyed before a late callback',async()=>{
 let callback;const db=connection((_,cb)=>{callback=cb;});
 assert.equal(await createDatabaseProbe({connect:()=>db,timeoutMs:15})(),false);assert.equal(db.destroyed,1);
 callback(null,[{ready:1}]);db.emit('error',Error('late socket failure'));assert.equal(db.destroyed,1);
});
test('synchronous connect failure is unavailable and does not leave the deadline running',async()=>{
 assert.equal(await createDatabaseProbe({connect:()=>{throw Error('invalid config');},timeoutMs:15})(),false);
});
test('health returns 503, no-store and Retry-After when DB is unavailable, and recovers after cache expiry',async()=>{
 let clock=0,healthy=false;
 const handler=createHealthHandler({probe:async()=>healthy,now:()=>clock,cacheMs:10});
 const failed=response();await handler({},failed);
 assert.equal(failed.code,503);assert.deepEqual(failed.body,{ok:false,name:'CosCircle API',database:'unavailable'});
 assert.equal(failed.headers['Cache-Control'],'no-store');assert.equal(failed.headers['Retry-After'],'5');
 healthy=true;clock=11;const good=response();await handler({},good);
 assert.equal(good.code,200);assert.deepEqual(good.body,{ok:true,name:'CosCircle API',database:'ok'});
});
test('concurrent requests share one probe and a short result cache',async()=>{
 let finish,calls=0,clock=0;
 const handler=createHealthHandler({probe:()=>{calls++;return new Promise(resolve=>{finish=resolve;});},now:()=>clock,cacheMs:10});
 const responses=Array.from({length:30},response);
 const pending=responses.map(res=>handler({},res));await Promise.resolve();finish(true);await Promise.all(pending);
 assert.equal(calls,1);assert(responses.every(res=>res.code===200));
 await handler({},response());assert.equal(calls,1);
 clock=11;const next=handler({},response());await Promise.resolve();finish(false);await next;assert.equal(calls,2);
});
test('unexpected probe exceptions produce a generic 503 response',async()=>{
 const handler=createHealthHandler({probe:async()=>{throw Error('password and host must not leak');}});
 const res=response();await handler({},res);assert.equal(res.code,503);assert.equal(JSON.stringify(res.body).includes('password'),false);
});
test('HTTP health reflects DB failure instead of reporting a live process as healthy',async t=>{
 const app=express();app.get('/api/health',createHealthHandler({probe:async()=>false,cacheMs:0}));
 const server=app.listen(0,'127.0.0.1');await new Promise(resolve=>server.once('listening',resolve));t.after(()=>server.close());
 const r=await fetch('http://127.0.0.1:'+server.address().port+'/api/health');assert.equal(r.status,503);assert.equal((await r.json()).ok,false);
});
