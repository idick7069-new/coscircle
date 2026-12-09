import crypto from 'node:crypto';
import {sharedLocationsQuery} from './location-queries.js';

// Bounded, process-local snapshots. Every poll rechecks the current database ACL.
// A restart/eviction causes a full reset, never reuse of another viewer's data.
export function createLocationSync(pool,{now=Date.now,maxBytes=16*1024*1024,maxFrames=256,ttlMs=120000}={}) {
  const frames=new Map();let bytes=0;let version=0;
  const epoch=crypto.randomBytes(12).toString('hex');
  const key=row=>String(row.userId);
  function prune(){
    for(const [cursor,f] of frames)if(f.until<=now() || bytes>maxBytes || frames.size>maxFrames){frames.delete(cursor);bytes-=f.bytes;}
  }
  return async ({userId,session,eventId,dayIndex,filter='all',cursor})=>{
    if(!Number.isInteger(dayIndex)||dayIndex<1||dayIndex>366||!['all','followed','circle','friends'].includes(filter)||
        (cursor!==undefined&&(typeof cursor!=='string'||cursor.length>128))){
      throw Object.assign(Error('invalid_location_sync'),{status:400,code:'invalid_location_sync'});
    }
    const scope=JSON.stringify([String(userId),session,String(eventId),dayIndex,filter]);
    prune();const previous=frames.get(cursor);const base=previous?.scope===scope?previous:null;
    const params=[userId,userId,userId,userId,userId,userId,userId,userId,eventId,userId];
    const [rows]=await pool.execute(sharedLocationsQuery({dayIndex,filter}),[...params,dayIndex]);
    const current=new Map(rows.map(row=>[key(row),row]));
    const updates=[],removed=[];
    for(const [id,row] of current){
      const old=base?.rows.get(id);
      if(!old){updates.push(row);continue;}
      const patch={userId:row.userId};
      for(const [field,value] of Object.entries(row))if(JSON.stringify(value)!==JSON.stringify(old[field]))patch[field]=value;
      if(Object.keys(patch).length>1)updates.push(patch);
    }
    if(base)for(const id of base.rows.keys())if(!current.has(id))removed.push(id);
    if(base&&!updates.length&&!removed.length){base.until=now()+ttlMs;return {reset:false,epoch,version:base.version,cursor,updates:[],removed:[]};}
    const next=crypto.randomBytes(24).toString('hex'),revision=++version;
    const size=Buffer.byteLength(JSON.stringify(rows));
    if(base){frames.delete(cursor);bytes-=base.bytes;}
    if(size<=maxBytes){frames.set(next,{scope,rows:current,version:revision,bytes:size,until:now()+ttlMs});bytes+=size;prune();}
    return {reset:!base,epoch,version:revision,cursor:next,updates,removed};
  };
}

export function registerLocationSync(app,pool){
  const sync=createLocationSync(pool);
  app.get('/api/events/:eventId/locations/sync',async(req,res,next)=>{
    try{res.set('Cache-Control','private, no-store');res.json(await sync({userId:req.userId,session:req.authSessionDigest,
      eventId:req.params.eventId,dayIndex:Number(req.query.dayIndex),filter:req.query.filter??'all',cursor:req.query.cursor}));}
    catch(error){if(error.code==='invalid_location_sync')return res.status(400).json({error:error.code});next(error);}
  });
}
