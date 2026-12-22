import test from 'node:test';
import assert from 'node:assert/strict';
import {selectRelay,parseRelayBalance,createRelayReader,relayStats} from '../runtime/relay-balance.mjs';
import {mergeUsageSnapshot} from '../runtime/refresh-queue.mjs';

const example=[
  'model_provider = "active"',
  '[model_providers.other]',
  'base_url = "https://other.example"',
  'experimental_bearer_token = "inactive-value"',
  '[model_providers.active]',
  'base_url = "https://relay.example/v1" # selected',
  'experimental_bearer_token = "active-value"',
  '[profiles.official]',
  'model_provider = "openai"'
].join('\n');
const wallet={balance:4.56,unit:'USD',usage:{today:{actual_cost:0,cost:2},total:{actual_cost:10}}};
test('token hit rate counts cache writes as input and excludes output',()=>{
  const usage={requests:25,input_tokens:5,cache_read_tokens:90,cache_creation_tokens:5,output_tokens:50,total_tokens:150};
  assert.equal(relayStats(usage).hitRate,90);
  assert.equal(relayStats({...usage,cache_read_tokens:0,total_tokens:60}).hitRate,0);
  assert.equal(relayStats({...usage,total_tokens:55}).hitRate,null);
  assert.equal(relayStats({...usage,input_tokens:null}).hitRate,null);
  assert.equal(relayStats({input_tokens:0,cache_read_tokens:0,cache_creation_tokens:0}).hitRate,null);
  const result=parseRelayBalance({...wallet,usage:{today:usage,total:{...usage,requests:100}}});
  assert.equal(result.stats.daily.requests,25);
  assert.equal(result.stats.lifetime.requests,100);
  assert.equal(result.stats.daily.tokens,150);
});
test('choose only the active provider, refuse unsafe URLs and respect official profiles',()=>{
  assert.equal(selectRelay(example).endpoint,'https://relay.example/v1/usage');
  assert.equal(selectRelay('profile = "official"\n'+example),null);
  assert.equal(selectRelay(example.replace('"active-value"','""')),null);
  for(const url of ['http://localhost:8080','https://bad.example/?key=hidden','https://login@host.example','https://api.openai.com/v1']){
    assert.equal(selectRelay(example.replace('https://relay.example/v1',url)),null);
  }
});
test('separate wallet, key and subscription amounts and never infer missing values',()=>{
  assert.deepEqual(parseRelayBalance(wallet),{kind:'wallet',unit:'USD',remaining:4.56,today:0,total:10});
  assert.equal(parseRelayBalance({quota:{unit:'USD',remaining:0}}).remaining,0);
  assert.equal(parseRelayBalance({subscription:{},remaining:'0.004',unit:'USD'}).kind,'subscription');
  for(const balance of [null,'',true,'unlimited',Infinity])assert.equal(parseRelayBalance({balance,unit:'USD'}),null);
  assert.equal(parseRelayBalance({remaining:32}),null);
  assert.equal(parseRelayBalance({isValid:false,...wallet}),null);
});
test('one same-origin read, sanitized snapshots and isolation after switching keys',async()=>{
  let route=selectRelay(example),ok=true;
  const read=createRelayReader({select:()=>route,request:async(url,options)=>{
    assert.equal(options.redirect,'error');assert.equal(url,route.endpoint);
    assert.equal(options.headers.Authorization,'Bearer '+route.token);
    return ok?Response.json({...wallet,debug:route.token}):new Response(route.token,{status:503});
  }});
  const first=await read();assert.equal(first.ok,true);ok=false;
  const stale=mergeUsageSnapshot(first,await read());assert.equal(stale.queryOk,false);assert.equal(stale.balance.remaining,4.56);
  route={...route,token:'next-value'};
  const next=mergeUsageSnapshot(first,await read());assert.equal(next.balance,undefined);
  assert.doesNotMatch(JSON.stringify([first,stale,next]),/active-value|next-value/);
});
test('retry a reset, never retry a rejected credential or display data after a switch',async()=>{
  let calls=0,route=selectRelay(example);
  const read=createRelayReader({select:()=>route,pause:async()=>{},request:async()=>{
    if(++calls===1)throw new Error('reset',{cause:{code:'ECONNRESET'}});
    if(calls===2)return new Response(null,{status:401});
    route=null;return Response.json(wallet);
  }});
  assert.equal((await read()).errorCode,'RELAY_AUTH');assert.equal(calls,2);
  assert.equal((await read()).errorCode,'RELAY_CHANGED');assert.equal(await read(),null);
});
