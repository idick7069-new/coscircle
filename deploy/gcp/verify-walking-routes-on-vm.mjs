import fs from 'node:fs/promises';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {pathToFileURL} from 'node:url';
const [release,backup,base='http://127.0.0.1:8080']=process.argv.slice(2);
assert(process.getuid()===0&&/^\/opt\/coscircle\/api\/releases\/[a-zA-Z0-9-]+$/.test(release));
assert(/^\/var\/backups\/coscircle\/location-sync-[a-zA-Z0-9]+$/.test(backup));
const require=createRequire(release+'/package.json');Object.assign(process.env,require('dotenv').parse(await fs.readFile('/etc/coscircle/api.env')));
const {createPool}=await import(pathToFileURL(release+'/src/db.js'));const db=createPool();
const state=JSON.parse(await fs.readFile(backup+'/map-state.json'));
const root='/api/events/'+state.eventId;
async function call(route,{token=state.raw,method='POST',body,status=200}={}){
 const r=await fetch(base+route,{method,headers:{'X-Forwarded-Proto':'https',...(token?{Authorization:'Bearer '+token}:{}),'Content-Type':'application/json'},body:JSON.stringify(body??{}),signal:AbortSignal.timeout(15000)});
 const data=r.status===204?null:await r.json();assert.equal(r.status,status,route+' '+(data?.error??''));return {data,response:r};
}
const origin={latitude:25.0334,longitude:121.5635};
try{
 // Only isolated fixture users: public landmark coordinates, never device GPS.
 const personBody={dayIndex:2,origin,target:{kind:'user',id:state.actor}};
 await call(root+'/walking-route',{token:null,body:personBody,status:401});
 await call(root+'/location',{token:state.actorRaw,method:'PUT',body:{dayIndex:2,latitude:25.0342,longitude:121.5638,visibility:'public',expiresInMinutes:15},status:204});
 await call(root+'/walking-route',{body:{...personBody,dayIndex:1},status:403});
 const {data:route,response}=await call(root+'/walking-route',{body:personBody});
 assert(route.distanceMeters>0&&route.durationSeconds>0&&route.encodedPolyline.length>3);assert.match(response.headers.get('cache-control'),/no-store/);
 await db.execute('INSERT INTO user_blocks(blocker_user_id,blocked_user_id) VALUES (?,?)',[state.actor,state.owner]);
 await call(root+'/walking-route',{body:personBody,status:404});
 await db.execute('DELETE FROM user_blocks WHERE blocker_user_id=? AND blocked_user_id=?',[state.actor,state.owner]);
 await db.execute('UPDATE shared_locations SET expires_at=DATE_SUB(UTC_TIMESTAMP(),INTERVAL 1 MINUTE) WHERE event_id=? AND user_id=?',[state.eventId,state.actor]);
 await call(root+'/walking-route',{body:personBody,status:404});
 const meetAt=new Date(Date.now()+30*60000).toISOString();
 const {data:meetup}=await call(root+'/meetups',{token:state.actorRaw,body:{circleId:state.circleId,latitude:25.0339,longitude:121.563,description:'隔離路線驗證',meetAt},status:201});
 assert(meetup.id);
 const meetingBody={dayIndex:2,origin,target:{kind:'meetup',id:meetup.id}};
 const {data:meetingRoute}=await call(root+'/walking-route',{token:state.actorRaw,body:meetingBody});assert(meetingRoute.distanceMeters>0);
 await call(root+'/walking-route',{token:state.actorRaw,body:meetingBody,status:429});
 await db.execute('DELETE FROM circle_members WHERE circle_id=? AND user_id=?',[state.circleId,state.owner]);
 await call(root+'/walking-route',{body:meetingBody,status:404});
 await db.execute('INSERT INTO circle_members(circle_id,user_id) VALUES (?,?)',[state.circleId,state.owner]);
 await call(root+'/meetups/'+meetup.id,{token:state.actorRaw,method:'DELETE',status:204});
 await call(root+'/walking-route',{body:meetingBody,status:404});
 const report={googleWalkingRoute:true,meetupRoute:true,noStore:true,unauthenticatedDenied:true,wrongDayDenied:true,blockedTargetDenied:true,expiredTargetDenied:true,removedCircleDenied:true,deletedMeetupDenied:true,rateLimited:true,syntheticCoordinatesOnly:true};
 await fs.writeFile(backup+'/'+(base.endsWith(':18080')?'candidate':'production')+'-walking-verification.json',JSON.stringify(report),{mode:0o600});console.log(JSON.stringify(report));
}finally{await db.end();}
