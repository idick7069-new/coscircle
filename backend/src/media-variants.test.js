import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,readFile,writeFile,rm} from 'node:fs/promises';
import path from 'node:path';
import os from 'node:os';
import sharp from 'sharp';
import {createMediaVariants} from './media-variants.js';

test('derivatives preserve orientation and alpha, keep original bytes, and coalesce concurrent generation',async t=>{
  const directory=await mkdtemp(path.join(os.tmpdir(),'coscircle-variants-'));
  t.after(()=>rm(directory,{recursive:true,force:true}));
  const original=await sharp({create:{width:1200,height:800,channels:4,background:{r:200,g:100,b:50,alpha:0.5}}}).png().withMetadata({orientation:6}).toBuffer();
  await writeFile(path.join(directory,'image.png'),original);
  const variant=createMediaVariants(directory);
  const outputs=await Promise.all(Array.from({length:12},()=>variant('image.png',384)));
  assert(outputs.every(value=>value===outputs[0]));
  const small=await readFile(outputs[0]),info=await sharp(small).metadata();
  assert.equal(info.width,256);assert.equal(info.height,384);assert.equal(info.hasAlpha,true);
  assert(small.length<original.length);
  assert.deepEqual(await readFile(path.join(directory,'image.png')),original);
  assert.equal(await variant('image.png',0),path.join(directory,'image.png'));
  await assert.rejects(variant('image.png',999999),/invalid_media_width/);
});
