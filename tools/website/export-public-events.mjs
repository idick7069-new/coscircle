import fs from 'node:fs/promises';
import {execFileSync} from 'node:child_process';
import {createPool} from '/opt/coscircle/api/current/src/db.js';
const pool=createPool();const dir=await fs.mkdtemp('/tmp/coscircle-event-cards-');const events=[];
try{
 const [rows]=await pool.query(`SELECT id,name,category,DATE_FORMAT(start_date,'%Y-%m-%d') AS startDate,DATE_FORMAT(end_date,'%Y-%m-%d') AS endDate,venue,image_url AS imageUrl,source_name AS sourceName,source_url AS sourceUrl FROM events WHERE status='approved' AND is_test_event=FALSE AND end_date>=DATE(CONVERT_TZ(UTC_TIMESTAMP(),'+00:00','+08:00')) AND image_url LIKE 'https://%' ORDER BY start_date,id LIMIT 12`);
 for(const row of rows){
  if(events.length===6)break;
  try{const r=await fetch(row.imageUrl,{signal:AbortSignal.timeout(12000)});if(!r.ok)continue;
   const bytes=Buffer.from(await r.arrayBuffer());if(bytes.length>5000000||!r.headers.get('content-type')?.startsWith('image/'))continue;
   await fs.writeFile(`${dir}/${row.id}.image`,bytes);events.push(row);
  }catch{}
 }
 if(events.length<3)throw Error('Too few readable public event images; do not publish empty cards');
 await fs.writeFile(`${dir}/events.json`,JSON.stringify({updatedAt:new Date().toISOString(),events}));
 execFileSync('tar',['-czf','/tmp/coscircle-official-events.tar.gz','-C',dir,'.']);
 console.log(JSON.stringify({events:events.length,ids:events.map(e=>e.id)}));
}finally{await pool.end();await fs.rm(dir,{recursive:true,force:true});}
