import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {createRequire} from 'node:module';
import {pathToFileURL} from 'node:url';

const [release,base='http://127.0.0.1:18080']=process.argv.slice(2);
assert(process.getuid()===0 && release.startsWith('/opt/coscircle/api/releases/'));
const require=createRequire(release+'/package.json');
Object.assign(process.env,require('dotenv').parse(await fs.readFile('/etc/coscircle/api.env')));
const {createPool}=await import(pathToFileURL(release+'/src/db.js'));
const {createPrivateMedia,mediaName}=await import(pathToFileURL(release+'/src/private-media.js'));
const uploadDir=await fs.realpath(release+'/uploads');
const pool=createPool();
const digest=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
try {
  // Read-only selection: no account/session changes and no real-user content in output.
  const [rows]=await pool.execute("SELECT avatar_url FROM users WHERE account_status='active' AND is_test_account=FALSE AND avatar_url LIKE 'https://coscircle.app/uploads/%' LIMIT 30");
  const media=createPrivateMedia(pool,{uploadDir});
  let checked=false;
  for(const row of rows){
    const name=mediaName(row.avatar_url);if(!name)continue;
    const signed=await media.grant(row.avatar_url,null);if(!signed)continue;
    const uri=new URL(signed);
    const address=base+uri.pathname+uri.search;
    const response=await fetch(address,{signal:AbortSignal.timeout(20000)});
    assert.equal(response.status,200);
    const original=Buffer.from(await response.arrayBuffer());
    assert.equal(digest(original),digest(await fs.readFile(path.join(uploadDir,name))));
    const small=await fetch(address+'&w=384',{signal:AbortSignal.timeout(20000)});
    assert.equal(small.status,200);assert.match(small.headers.get('cache-control'),/no-store/);
    const bytes=Buffer.from(await small.arrayBuffer());
    const metadata=await require('sharp')(bytes).metadata();
    assert(bytes.length<=original.length);
    if(small.headers.get('content-type')?.includes('webp'))assert(metadata.width<=384 && metadata.height<=384);
    const repeated=await fetch(address+'&w=384',{headers:{'If-None-Match':small.headers.get('etag')},signal:AbortSignal.timeout(20000)});
    assert.equal(repeated.status,304);assert.equal((await repeated.arrayBuffer()).byteLength,0);
    for(const suffix of ['&w=999999','&s=invalid']){
      const denied=await fetch(address+suffix,{headers:{'If-None-Match':small.headers.get('etag')},signal:AbortSignal.timeout(20000)});
      assert.equal(denied.status,404);
    }
    console.log(JSON.stringify({originalBytes:original.length,thumbnailBytes:bytes.length,revalidatedStatus:304,originalPreserved:true,invalidRequestsDenied:true}));
    checked=true;break;
  }
  assert(checked,'No eligible public media fixture found');
}finally{await pool.end();}
