import fs from 'node:fs';
import path from 'node:path';
import {currentRelay,relayConfigPath} from './relay-balance.mjs';
import {atomicJson} from './usage.mjs';
import {allowedRollout} from './thread-speed.mjs';
const home=path.dirname(relayConfigPath), cache=new Map();
const lifetime=30*60*1000;
export function inspectTail(text){
  let idle=false;
  for(const line of text.split('\n').reverse()){
    const head=line.slice(0,170);
    if(!head.includes('"event_msg"') && !head.includes('"compacted"'))continue;
    if(line.length>1024*1024){if(head.includes('"compacted"'))return null;continue;}
    let r;try{r=JSON.parse(line)}catch{continue}
    if(r.type==='compacted')return null;
    if(r.type!=='event_msg')continue;
    const p=r.payload;
    if(['context_compacted','task_started','turn_started'].includes(p?.type))return null;
    if(['task_complete','turn_complete','turn_aborted'].includes(p?.type))idle=true;
    const input=p?.info?.last_token_usage?.input_tokens;
    if(p?.type==='token_count' && Number.isSafeInteger(input))return {input,idle,at:Date.parse(r.timestamp)};
  }
  return null;
}
function sample(file){
  const {size,mtimeMs}=fs.statSync(file),key=`${size}/${mtimeMs}`;
  if(cache.get(file)?.key===key)return cache.get(file).value;
  const buf=Buffer.alloc(Math.min(size,4*1024*1024)),fd=fs.openSync(file,'r');
  try{fs.readSync(fd,buf,0,buf.length,size-buf.length)}finally{fs.closeSync(fd)}
  const value=inspectTail(buf.toString('utf8'));
  cache.set(file,{key,value});return value;
}
export function scan(config,now=Date.now(),target=null){
  const route=currentRelay();if(!route)return null;
  const limit=config.longContextTokens;
  const threshold=Number.isSafeInteger(limit)&&limit>0?limit:272000;
  const dbName=fs.readdirSync(home).filter(x=>/^state_\d+\.sqlite$/.test(x)).sort((a,b)=>b.localeCompare(a,'en',{numeric:true}))[0];
  const {DatabaseSync}=process.getBuiltinModule('node:sqlite');
  const db=new DatabaseSync(path.join(home,dbName),{readOnly:true});let rows;
  try{rows=db.prepare(`SELECT id,cwd,rollout_path FROM threads WHERE archived=0 AND model_provider=? AND updated_at>=? AND source NOT LIKE '%subagent%' ORDER BY updated_at DESC LIMIT 64`).all(route.provider,Math.floor((now-lifetime)/1000))}finally{db.close()}
  const names=new Map();
  try{for(const line of fs.readFileSync(path.join(home,'session_index.jsonl'),'utf8').split('\n')){
    try{const r=JSON.parse(line);if(r.thread_name)names.set(r.id,String(r.thread_name).replace(/\s+/g,' ').slice(0,100))}catch{}
  }}catch{}
  const items=[],files=new Set();
  for(const {id,cwd,rollout_path} of rows){
    const file=allowedRollout(rollout_path.replace(/^\\\\\?\\(?=[a-z]:\\)/i,""),home);if(!file||!file.endsWith(id+'.jsonl'))continue;
    files.add(file);
    try{const s=sample(file);if(s?.input>=threshold && s.at>=now-lifetime && s.at<=now+5000)items.push({id,title:names.get(id)||'对话 '+id.slice(-6),...s,...(id===target?{file,cwd}:{})})}catch{}
  }
  for(const f of cache.keys())if(!files.has(f))cache.delete(f);
  return {site:new URL(route.endpoint).host,provider:route.provider,threshold,at:now,items:items.sort((a,b)=>b.at-a.at)};
}
let next=0;
export function tickContext(config,active,now){
  if(now<next)return;next=now+4000;
  const file=path.join(config.dataDir,'long-context.json');
  try{const report=active&&scan(config,now);if(report?.items.length)atomicJson(file,report);else if(fs.existsSync(file))fs.unlinkSync(file)}catch{}
}


