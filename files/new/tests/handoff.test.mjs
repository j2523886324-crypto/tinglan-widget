import {test} from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {prepare} from '../runtime/handoff.mjs';
test('handoff selects only recent completed text and checks the target twice',async()=>{
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'niang-handoff-')),file=path.join(dir,'sample.jsonl'),id='00000000-0000-0000-0000-000000000001';
 const send=(type,payload)=>fs.appendFileSync(file,JSON.stringify({type,payload})+'\n');
 const user=text=>send('response_item',{type:'message',role:'user',content:[{type:'input_text',text}]});
 for(let i=1;i<=4;i++){
   send('event_msg',{type:'task_started'});user('<external_browser_tabs>skip');user('## My request:\n需求'+i);
   send('response_item',{type:'function_call_output',output:'skip'});send('event_msg',{type:'task_complete',last_agent_message:'完成'+i});
 }
 const cfg={dataDir:dir},row={file,id,title:'测试',cwd:dir,at:1,idle:true},read=()=>({site:'example',items:[row]});
 let count=0;assert.equal(await prepare(cfg,id,'example',1,()=>++count===2?null:read()),2);
 assert.equal(await prepare(cfg,id,'example',1,read),0);
 const result=JSON.parse(fs.readFileSync(path.join(dir,`handoff-${id}-1.json`),'utf8'));
 assert.deepEqual(result.turns,[2,3,4].map(i=>({request:'需求'+i,answer:'完成'+i})));
});
