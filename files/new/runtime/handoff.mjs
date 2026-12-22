import fs from 'node:fs';
import path from 'node:path';
import {pathToFileURL} from 'node:url';
import {createInterface} from 'node:readline';
import {scan} from './long-context.mjs';
import {atomicJson} from './usage.mjs';

// Only plain user messages and completed replies are included. Never copy tool traces.
export async function excerpts(file){
  const lines=createInterface({input:fs.createReadStream(file),crlfDelay:Infinity});
  const turns=[];let request='',answer='';
  for await(const line of lines){
    const head=line.slice(0,200);
    if(!head.includes('"message"')&&!head.includes('"task_complete"')&&!head.includes('"task_started"'))continue;
    let r;try{r=JSON.parse(line)}catch{continue}
    const p=r.payload;
    if(r.type==='event_msg'&&p?.type==='task_started'){request='';answer=''}
    if(r.type==='response_item'&&p?.type==='message'){
      if(p.role==='user'){
        let text=p.content?.filter(c=>c.type==='input_text').map(c=>c.text).join('\n').trim()||'';
        if(/^<(external_browser_tabs|in-app-browser-context|environment_context|permissions instructions|turn_aborted|send_user_message_question_reply)>|^# AGENTS\.md instructions/i.test(text))continue;
        text=text.replace(/<image\b[^>]*>[\s\S]*?<\/image>/gi,'[图片未转入]').split(/## My request(?: for Codex)?:/i).at(-1).trim();
        if(text)request=(request+'\n'+text).trim().slice(-1200);
      }else if(p.role==='assistant'&&p.phase==='final_answer')answer=p.content?.filter(c=>c.type==='output_text').map(c=>c.text).join('\n')||'';
    }
    if(r.type==='event_msg'&&p?.type==='task_complete'){
      const final=p.last_agent_message||answer;
      if(final||request){turns.push({request,answer:final.length>2200?final.slice(0,1100)+'\n…节选…\n'+final.slice(-1100):final});if(turns.length>3)turns.shift()}
      request='';answer='';
    }
  }
  return turns;
}
export async function prepare(config,id,site,at,read=scan){
  const check=()=>{const r=read(config,Date.now(),id);return r?.site===site&&r.items.find(t=>t.id===id&&t.idle&&t.at===at)};
  const t=check();if(!t||!/^[-a-f0-9]{36}$/.test(id))return 2;
  const cwd=t.cwd.replace(/^\\\\\?\\(?=[a-z]:\\)/i,'');
  if(!path.isAbsolute(cwd)||!fs.statSync(cwd,{throwIfNoEntry:false})?.isDirectory())return 3;
  const turns=await excerpts(t.file);if(!turns.length)return 4;
  if(check()?.file!==t.file)return 2;
  const file=path.join(config.dataDir,`handoff-${id}-${at}.json`);
  atomicJson(file,{id,title:t.title,cwd,at,turns});return 0;
}
if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href){
  try{const config=JSON.parse(fs.readFileSync(new URL('../installation.json',import.meta.url),'utf8').replace(/^\uFEFF/,''));
    process.exitCode=await prepare(config,process.argv[2],process.argv[3],Number(process.argv[4]));
  }catch{process.exitCode=5}
}
