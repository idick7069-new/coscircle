import path from 'node:path';
import {mkdir,stat,rename,unlink} from 'node:fs/promises';
import sharp from 'sharp';

sharp.concurrency(1);
sharp.cache({memory:16,files:0,items:16});
export const mediaWidths = [128,384,768,1280];

// Originals live outside the derivative directory and are never overwritten.
export function createMediaVariants(uploadDir) {
  const root=path.join(uploadDir,'.variants-v1');
  const pending=new Map();
  let tail=Promise.resolve();
  return async function variant(name,width) {
    const original=path.join(uploadDir,name);
    if(!width)return original;
    if(!mediaWidths.includes(width))throw Error('invalid_media_width');
    const source=await stat(original);
    const directory=path.join(root,name);
    const target=path.join(directory,`${width}.${source.size}.${Math.trunc(source.mtimeMs)}.webp`);
    try {await stat(target);return target;}catch(error){if(error.code!=='ENOENT')throw error;}
    if(pending.has(target))return pending.get(target);
    // Bound both concurrency and waiting work on the 1 GiB VM; busy requests use originals.
    if(pending.size>=8)return original;
    const job=tail.then(async()=>{
      const image=sharp(original,{limitInputPixels:40_000_000});
      const metadata=await image.metadata();
      if((metadata.pages??1)>1)return original;
      await mkdir(directory,{recursive:true,mode:0o700});
      const temporary=target+'.tmp';
      try {
        await image.rotate().resize({width,height:width,fit:'inside',withoutEnlargement:true})
          .webp({quality:85,effort:3}).toFile(temporary);
        if((await stat(temporary)).size>=source.size){await unlink(temporary);return original;}
        await stat(original);
        await rename(temporary,target);
        try{await stat(original);}catch(error){await unlink(target).catch(()=>{});throw error;}
        return target;
      }catch(error){await unlink(temporary).catch(()=>{});throw error;}
    });
    pending.set(target,job);
    tail=job.catch(()=>{});
    try {return await job;}finally{pending.delete(target);}
  };
}
