import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {createHash,randomUUID} from 'node:crypto';
import {setTimeout as delay} from 'node:timers/promises';

export const relayConfigPath=path.join(process.env.CODEX_HOME || path.join(os.homedir(),'.codex'),'config.toml');

// Read only plain string assignments in the active user configuration. Never
// borrow credentials from auth.json, other providers, or project settings.
export function selectRelay(text) {
  if(/"""|'''/.test(text))return null;
  const tables=new Map();
  let table=new Map();
  tables.set('',table);
  for(const line of text.replace(/^\uFEFF/,'').split(/\r?\n/)){
    if(/^\s*\[/.test(line)){
      const name=line.match(/^\s*\[((?:profiles|model_providers)\.[\w-]+)\]\s*(?:#.*)?$/)?.[1];
      table=null;
      if(name){
        if(tables.has(name))return null;
        table=new Map();tables.set(name,table);
      }
      continue;
    }
    if(!table)continue;
    const match=line.match(/^\s*(model_provider|profile|base_url|experimental_bearer_token)\s*=\s*(?:"([^"\\]*)"|'([^']*)')\s*(?:#.*)?$/);
    if(!match)continue;
    if(table.has(match[1]))return null;
    table.set(match[1],match[2]??match[3]);
  }
  const root=tables.get(''),profile=root.get('profile');
  const selected=profile?tables.get('profiles.'+profile):root;
  if(!selected)return null;
  const provider=selected.get('model_provider')??root.get('model_provider');
  if(!provider || provider==='openai')return null;
  const fields=tables.get('model_providers.'+provider);
  const base=fields?.get('base_url'),token=fields?.get('experimental_bearer_token');
  if(!base || !token || !/^[\x21-\x7e]{1,4096}$/.test(token))return null;
  let url;
  try{url=new URL(base);}catch{return null;}
  if(url.protocol!=='https:' || url.username || url.password || url.search || url.hash ||
      !/^\/(?:v1\/?)?$/.test(url.pathname) || url.hostname==='api.openai.com')return null;
  const label=({'api.relaycore.cn':'RelayCore','www.qudongapi.top':'驱动 AI'})[url.hostname] || url.hostname;
  return {endpoint:new URL('/v1/usage',url).href,token,label,provider};
}

function amount(value) {
  if(typeof value==='string' && /^-?\d+(?:\.\d+)?$/.test(value))value=Number(value);
  return Number.isFinite(value) && Math.abs(value)<1e15?value:null;
}

function count(value){
  const n=amount(value);
  return Number.isSafeInteger(n) && n>=0?n:null;
}

// Sub2API records fresh input, cache reads and writes separately. Reject
// incompatible totals rather than counting cached tokens twice.
export function relayStats(raw){
  if(!raw)return null;
  const input=count(raw.input_tokens),output=count(raw.output_tokens),read=count(raw.cache_read_tokens);
  const write=count(raw.cache_creation_tokens??raw.cache_write_tokens),tokens=count(raw.total_tokens);
  const requests=count(raw.requests);
  if([input,output,read,write,tokens,requests].every(n=>n===null))return null;
  const prompt=input!==null && read!==null && write!==null?input+read+write:null;
  const consistent=tokens===null || output===null || tokens===prompt+output;
  const hitRate=prompt>0 && consistent?100*read/prompt:null;
  return {requests,tokens,input,output,read,write,hitRate};
}

// Sub2API's usage totals refer to the API key, not the entire wallet.
export function parseRelayBalance(body) {
  if(!body || body.isValid===false || body.error || body.success===false)return null;
  const kind=body.quota?'key':body.subscription?'subscription':body.balance!=null?'wallet':'remaining';
  const unit=body.quota?.unit??body.unit;
  const remaining=amount(kind==='key'?body.quota.remaining:kind==='wallet'?body.balance:body.remaining);
  if(remaining===null || !['USD','CNY'].includes(unit))return null;
  const daily=relayStats(body.usage?.today),lifetime=relayStats(body.usage?.total);
  return {kind,unit,remaining,today:amount(body.usage?.today?.actual_cost),total:amount(body.usage?.total?.actual_cost),
    ...(daily || lifetime?{stats:{daily,lifetime}}:{})};
}

export function currentRelay(file=relayConfigPath) {
  try{return selectRelay(fs.readFileSync(file,'utf8'));}catch{return null;}
}

// A random per-session id lets the existing queue retain a stale snapshot
// only across transient failures for the same key. No token hash goes to disk.
export function createRelayReader({request=fetch,select=currentRelay,pause=delay}={}) {
  let fingerprint,accountKey;
  return async function readRelay(onAccount) {
    const route=select();
    if(!route){fingerprint=null;return null;}
    const {endpoint,token,label}=route;
    const identity=createHash('sha256').update(JSON.stringify([endpoint,token])).digest('hex');
    if(identity!==fingerprint){fingerprint=identity;accountKey=randomUUID();}
    const meta={source:'relay',planLabel:label,site:new URL(endpoint).host,accountKey,windows:[]};
    onAccount?.(meta);
    const failure=(errorCode,error,retryable=false)=>({...meta,ok:false,queryOk:false,errorCode,error,retryable,clearPrevious:!retryable});
    const signal=AbortSignal.timeout(10500);
    for(let attempt=0;attempt<3;attempt++){
      try{
        const response=await request(endpoint,{signal,redirect:'error',headers:{Accept:'application/json',Authorization:'Bearer '+token}});
        if(!response.ok || !response.headers.get('content-type')?.includes('application/json')){
          await response.body?.cancel();
          if([401,403].includes(response.status))return failure('RELAY_AUTH','站点拒绝查询，请检查密钥权限');
          if(response.status===429)return failure('RELAY_BUSY','查询过于频繁，请稍后刷新',true);
          if(response.status>=500)return failure('RELAY_BUSY','中转站暂时不可用',true);
          return failure('RELAY_UNSUPPORTED','站点未提供兼容的余额接口');
        }
        const balance=parseRelayBalance(await response.json());
        if(!balance)return failure('RELAY_NO_BALANCE','站点未返回可识别的余额');
        const active=select();
        if(active?.endpoint!==endpoint || active.token!==token)return failure('RELAY_CHANGED','站点已切换，正在重新读取');
        return {...meta,ok:true,queryOk:true,observedAt:Date.now(),balance};
      }catch(error){
        if(!signal.aborted && attempt<2 && ['ECONNRESET','UND_ERR_SOCKET','EAI_AGAIN'].includes(error.cause?.code)){
          await pause(300*(attempt+1));
          continue;
        }
        return failure('RELAY_CONNECTION',signal.aborted?'余额查询超时，稍后自动重试':'余额查询失败，请稍后刷新',true);
      }
    }
  };
}

