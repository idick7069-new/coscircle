import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import fs from 'node:fs';
const loader=fs.readFileSync(new URL('../../web/maps-loader.js',import.meta.url),'utf8');
function browser({failedFirst=false}={}){
 let fetches=0,scripts=0;
 const context=vm.createContext({URL,URLSearchParams,AbortSignal,setTimeout,clearTimeout,Promise,Date,
  fetch:async()=>({ok:!(failedFirst&&++fetches===1),json:async()=>({apiKey:'AIzaSyntheticRestrictedKey'})}),
  document:{baseURI:'https://coscircle.app/app/',createElement:()=>({remove(){}}),head:{appendChild(script){
   scripts++;const url=new URL(script.src);assert.equal(url.hostname,'maps.googleapis.com');
   queueMicrotask(()=>{context.google={maps:{Map:function(){}}};context[url.searchParams.get('callback')]();});
  }}},
 });
 if(!failedFirst)context.fetch=async()=>{fetches++;return {ok:true,json:async()=>({apiKey:'AIzaSyntheticRestrictedKey'})};};
 vm.runInContext(loader,context);return {context,counts:()=>({fetches,scripts})};
}
test('SDK is lazy and shared between simultaneous map requests',async()=>{
 const b=browser();assert.deepEqual(b.counts(),{fetches:0,scripts:0});
 const results=await Promise.all([b.context.coscircleLoadMaps(),b.context.coscircleLoadMaps()]);
 assert.deepEqual(results,[true,true]);assert.deepEqual(b.counts(),{fetches:1,scripts:1});
 assert.equal(await b.context.coscircleLoadMaps(),true);assert.equal(b.counts().fetches,1);
});
test('missing configuration fails safely and can be retried',async()=>{
 const b=browser({failedFirst:true});assert.equal(await b.context.coscircleLoadMaps(),false);
 assert.equal(await b.context.coscircleLoadMaps(),true);assert.equal(b.counts().scripts,1);
});
