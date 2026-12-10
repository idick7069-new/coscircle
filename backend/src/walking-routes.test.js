import {test} from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {validateRouteInput,reserveRouteBudget,createWalkingRoutes,resolveWalkingTarget} from './walking-routes.js';
const body={dayIndex:1,origin:{latitude:25,longitude:121},target:{kind:'user',id:'2'}};
function setup(t){
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'coscircle-routes-test-'));t.after(()=>fs.rmSync(dir,{recursive:true,force:true}));
 const configFile=path.join(dir,'config.json');fs.writeFileSync(configFile,JSON.stringify({apiKey:'synthetic-key',stateFile:path.join(dir,'count.json'),dailyLimit:3}));
 return {dir,configFile};
}
test('invalid origins, days and arbitrary destinations are rejected',()=>{
 assert.deepEqual(validateRouteInput(body),body);
 for(const patch of [{origin:{latitude:NaN,longitude:1}},{origin:{latitude:'25',longitude:121}},{dayIndex:0},{dayIndex:1.2},{target:{kind:'coordinate',id:2}},{target:{kind:'meetup',id:'x'}}])assert.throws(()=>validateRouteInput({...body,...patch}),{code:'invalid_walking_route'});
});
test('durable budget survives recreation, resets next day and fails closed on corruption',t=>{
 const {dir}=setup(t),file=path.join(dir,'count.json'),date=new Date('2026-12-10T02:00Z');
 reserveRouteBudget(file,1,date);assert.throws(()=>reserveRouteBudget(file,1,date),{code:'walking_routes_daily_limit'});
 reserveRouteBudget(file,1,new Date('2026-12-11T02:00Z'));assert.equal(fs.statSync(file).mode&0o777,0o600);
 fs.writeFileSync(file,'broken');assert.throws(()=>reserveRouteBudget(file,1,date),{code:'walking_routes_unavailable'});
});
test('unauthorized or expired targets never reach provider or quota counter',async t=>{
 const {configFile,dir}=setup(t);let calls=0;
 const compute=createWalkingRoutes({pool:{execute:async()=>[[]]},resolveDay:async()=>1,configFile,fetcher:async()=>{calls++;}});
 await assert.rejects(compute({eventId:1,userId:1,body}),{code:'walking_target_unavailable'});assert.equal(calls,0);assert.equal(fs.existsSync(path.join(dir,'count.json')),false);
});
test('only current event participants can calculate routes',async t=>{
 const {configFile}=setup(t);const compute=createWalkingRoutes({pool:{execute:()=>{throw Error('must not query target');}},resolveDay:async()=>null,configFile});
 await assert.rejects(compute({eventId:1,userId:1,body}),{code:'walking_event_unavailable'});
});
test('route uses WALK minimal fields and no share write; rechecks target after response',async t=>{
 const {configFile}=setup(t);let queries=0,calls=0;
 const pool={execute:async(sql,params)=>{assert.match(sql,/SELECT/);assert.doesNotMatch(sql,/INSERT|UPDATE|DELETE/);assert.equal(params.length,11);queries++;return [[{userId:2,latitude:25.001,longitude:121.001}]];}};
 const compute=createWalkingRoutes({pool,resolveDay:async()=>1,configFile,fetcher:async(url,options)=>{
 calls++;assert.equal(JSON.parse(options.body).travelMode,'WALK');assert.equal(options.headers['X-Goog-FieldMask'],'routes.distanceMeters,routes.duration,routes.polyline.encodedPolyline,routes.warnings');
 return {ok:true,json:async()=>({routes:[{distanceMeters:100,duration:'90s',polyline:{encodedPolyline:'_p~iF~ps|U_ulLnnqC_mqNvxq`@'},warnings:['test warning']}]})};}});
 const result=await compute({eventId:1,userId:1,body});assert.equal(result.durationSeconds,90);assert.equal(queries,2);assert.equal(calls,1);
 await assert.rejects(compute({eventId:1,userId:1,body}),{code:'walking_routes_rate_limit'});assert.equal(calls,1);
});
test('revocation during provider call never returns a route',async t=>{
 const {configFile}=setup(t);let query=0;
 const compute=createWalkingRoutes({pool:{execute:async()=>[++query===1?[{userId:2,latitude:25,longitude:121}]:[]]},resolveDay:async()=>1,configFile,fetcher:async()=>({ok:true,json:async()=>({routes:[{distanceMeters:100,duration:'90s',polyline:{encodedPolyline:'abcd'}}]})})});
 await assert.rejects(compute({eventId:1,userId:1,body}),{code:'walking_target_unavailable'});
});
test('meetup query requires membership, active date, active account and mutual block check',async()=>{
 await resolveWalkingTarget({execute:async(sql,params)=>{
 assert.match(sql,/circle_members/);assert.match(sql,/user_blocks/);assert.match(sql,/account_status='active'/);assert.match(sql,/p.meet_at>DATE_SUB/);assert.deepEqual(params,[1,3,4,1,1]);return [[{latitude:25,longitude:121}]];
 }},{eventId:4,userId:1,dayIndex:1,target:{kind:'meetup',id:3}});
});
test('provider errors are sanitized and consume only one bounded attempt',async t=>{
 const {configFile}=setup(t);const compute=createWalkingRoutes({pool:{execute:async()=>[[{userId:2,latitude:25,longitude:121}]]},resolveDay:async()=>1,configFile,fetcher:async()=>{throw Error('private-key-and-coordinates');}});
 await assert.rejects(compute({eventId:1,userId:1,body}),{code:'walking_routes_unavailable',message:'walking_routes_unavailable'});
});
