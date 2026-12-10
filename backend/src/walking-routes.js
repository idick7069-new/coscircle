import fs from 'node:fs';
import path from 'node:path';
import {sharedLocationsQuery} from './location-queries.js';
import {visibleRow} from './release-security.js';

const fail=(code,status)=>Object.assign(new Error(code),{code,status});
const coordinate=p=>p && typeof p.latitude==='number' && typeof p.longitude==='number' && Number.isFinite(p.latitude) && Number.isFinite(p.longitude) && Math.abs(p.latitude)<=90 && Math.abs(p.longitude)<=180;
export function validateRouteInput(body){
  const {origin,target,dayIndex}=body??{};
  if(!coordinate(origin)||!Number.isInteger(dayIndex)||dayIndex<1||dayIndex>366||!['user','meetup'].includes(target?.kind)||!/^\d{1,16}$/.test(String(target?.id))||Number(target.id)<1)throw fail('invalid_walking_route',400);
  return {origin,target,dayIndex};
}

// Persist counts only; no user identifiers, origins, destinations or routes.
// Synchronous reservation makes the single API process's check/write atomic.
export function reserveRouteBudget(file,limit,now=new Date()){
  const day=now.toISOString().slice(0,10);
  let state={day,count:0};
  try{state=JSON.parse(fs.readFileSync(file,'utf8'));}catch(error){if(error.code!=='ENOENT')throw fail('walking_routes_unavailable',503);}
  if(typeof state.day!=='string'||!Number.isSafeInteger(state.count)||state.count<0)throw fail('walking_routes_unavailable',503);
  if(state.day!==day)state={day,count:0};
  if(state.count>=limit)throw fail('walking_routes_daily_limit',429);
  const temporary=file+'.tmp';
  try{fs.mkdirSync(path.dirname(file),{recursive:true,mode:0o700});fs.writeFileSync(temporary,JSON.stringify({...state,count:state.count+1}),{mode:0o600});fs.renameSync(temporary,file);}catch{throw fail('walking_routes_unavailable',503);}
}

export async function resolveWalkingTarget(pool,{eventId,userId,dayIndex,target}){
  if(target.kind==='user'){
    const params=[userId,userId,userId,userId,userId,userId,userId,userId,eventId,userId,dayIndex];
    const [rows]=await pool.execute(sharedLocationsQuery({dayIndex}),params);
    const row=rows.find(row=>String(row.userId)===String(target.id)&&String(row.userId)!==String(userId));
    if(!row)throw fail('walking_target_unavailable',404);
    return {latitude:Number(row.latitude),longitude:Number(row.longitude)};
  }
  const [rows]=await pool.execute(`SELECT p.latitude,p.longitude FROM event_meeting_points p
    INNER JOIN circle_members m ON m.circle_id=p.circle_id AND m.user_id=?
    INNER JOIN users u ON u.id=p.creator_user_id
    WHERE p.id=? AND p.event_id=? AND ${visibleRow('u')}
    AND DATE(CONVERT_TZ(p.meet_at,'+00:00','+08:00'))=DATE(CONVERT_TZ(UTC_TIMESTAMP(),'+00:00','+08:00'))
    AND p.meet_at>DATE_SUB(UTC_TIMESTAMP(),INTERVAL 10 MINUTE)
    AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_user_id=? AND b.blocked_user_id=p.creator_user_id) OR (b.blocker_user_id=p.creator_user_id AND b.blocked_user_id=?)) LIMIT 1`,[userId,target.id,eventId,userId,userId]);
  if(!rows.length)throw fail('walking_target_unavailable',404);
  return {latitude:Number(rows[0].latitude),longitude:Number(rows[0].longitude)};
}

export function createWalkingRoutes({pool,resolveDay,fetcher=fetch,configFile=process.env.ROUTES_CONFIG_FILE??'/etc/coscircle/routes.json',now=()=>new Date()}){
  const lastRequest=new Map();
  return async({eventId,userId,body})=>{
    const {origin,target,dayIndex}=validateRouteInput(body);
    if(!await resolveDay(eventId,userId,dayIndex))throw fail('walking_event_unavailable',403);
    const destination=await resolveWalkingTarget(pool,{eventId,userId,dayIndex,target});
    if(!coordinate(destination))throw fail('walking_target_unavailable',404);
    let config;
    try{config=JSON.parse(fs.readFileSync(configFile,'utf8'));}catch{throw fail('walking_routes_unavailable',503);}
    if(typeof config.apiKey!=='string'||!config.apiKey||!Number.isInteger(config.dailyLimit)||config.dailyLimit<1||config.dailyLimit>1000||!path.isAbsolute(config.stateFile??''))throw fail('walking_routes_unavailable',503);
    const instant=now();
    for(const [id,time] of lastRequest)if(instant.getTime()-time>30000)lastRequest.delete(id);
    if(lastRequest.has(String(userId)))throw fail('walking_routes_rate_limit',429);
    reserveRouteBudget(config.stateFile,config.dailyLimit,instant);
    lastRequest.set(String(userId),instant.getTime());
    let response,data;
    try{
      response=await fetcher('https://routes.googleapis.com/directions/v2:computeRoutes',{
        method:'POST',signal:AbortSignal.timeout(8000),headers:{'Content-Type':'application/json','X-Goog-Api-Key':config.apiKey,'X-Goog-FieldMask':'routes.distanceMeters,routes.duration,routes.polyline.encodedPolyline,routes.warnings'},
        body:JSON.stringify({origin:{location:{latLng:origin}},destination:{location:{latLng:destination}},travelMode:'WALK',computeAlternativeRoutes:false,languageCode:'zh-TW',units:'METRIC'})});
      if(!response.ok)throw Error('provider_rejected');
      data=await response.json();
    }catch{throw fail('walking_routes_unavailable',503);}
    const route=data.routes?.[0];
    if(!route)throw fail('walking_route_not_found',404);
    if(!Number.isFinite(route.distanceMeters)||!/^\d+(\.\d+)?s$/.test(route.duration??'')||typeof route.polyline?.encodedPolyline!=='string'||route.polyline.encodedPolyline.length>200000)throw fail('walking_routes_unavailable',503);
    // Recheck after the provider request so revocation during calculation fails closed.
    if(!await resolveDay(eventId,userId,dayIndex))throw fail('walking_event_unavailable',403);
    const current=await resolveWalkingTarget(pool,{eventId,userId,dayIndex,target});
    if(current.latitude!==destination.latitude||current.longitude!==destination.longitude)throw fail('walking_target_changed',409);
    return {encodedPolyline:route.polyline.encodedPolyline,distanceMeters:route.distanceMeters,durationSeconds:Number(route.duration.slice(0,-1)),destination,warnings:(route.warnings??[]).filter(v=>typeof v==='string')};
  };
}
export function registerWalkingRoutes(app,pool,resolveDay){
  const compute=createWalkingRoutes({pool,resolveDay});
  app.post('/api/events/:eventId/walking-route',async(req,res,next)=>{
    res.set('Cache-Control','private, no-store');
    try{res.json(await compute({eventId:req.params.eventId,userId:req.userId,body:req.body}));}
    catch(error){if(error.code?.startsWith('walking_')||error.code==='invalid_walking_route')return res.status(error.status).json({error:error.code});next(error);}
  });
}
