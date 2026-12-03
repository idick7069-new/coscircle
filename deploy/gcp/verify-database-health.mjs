import assert from 'node:assert/strict';
import net from 'node:net';
import express from 'express';
import dotenv from 'dotenv';
import {createDatabaseProbe,createHealthHandler} from '../src/health.js';
import {databaseConnectionOptions} from '../src/db.js';
dotenv.config({path:'/etc/coscircle/api.env',quiet:true});
const options=databaseConnectionOptions();
const healthy=createDatabaseProbe();
assert.equal(await healthy(),true);
const sockets=new Set();
const stalled=net.createServer(socket=>{sockets.add(socket);socket.on('close',()=>sockets.delete(socket));});
await new Promise(resolve=>stalled.listen(0,'127.0.0.1',resolve));
const blocked=createDatabaseProbe({options:{...options,host:'127.0.0.1',port:stalled.address().port},timeoutMs:1200});
let probe=blocked;
const app=express();app.get('/health',createHealthHandler({probe:()=>probe(),cacheMs:0}));
const server=app.listen(0,'127.0.0.1');await new Promise(resolve=>server.once('listening',resolve));
const url='http://127.0.0.1:'+server.address().port+'/health';
try {
 const failed=await fetch(url,{signal:AbortSignal.timeout(6000)});
 assert.equal(failed.status,503);assert.equal((await failed.json()).database,'unavailable');
 console.log(JSON.stringify({check:'isolated_mysql_handshake_timeout',status:503,productionMysqlUntouched:true}));
 probe=healthy;
 const recovered=await fetch(url,{signal:AbortSignal.timeout(6000)});
 assert.equal(recovered.status,200);assert.equal((await recovered.json()).database,'ok');
 console.log(JSON.stringify({check:'recovery_with_real_mysql',status:200}));
 const production=await fetch('https://coscircle.app/api/health',{signal:AbortSignal.timeout(6000)});
 assert.equal(production.status,200);assert.equal((await production.json()).database,'ok');
 console.log(JSON.stringify({check:'production_https_health',status:200}));
} finally {
 for(const socket of sockets)socket.destroy();
 await new Promise(resolve=>stalled.close(resolve));
 await new Promise(resolve=>server.close(resolve));
}
