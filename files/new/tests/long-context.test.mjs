import test from 'node:test';
import assert from 'node:assert/strict';
import {inspectTail} from '../runtime/long-context.mjs';
const event=(type,info)=>JSON.stringify({timestamp:'2026-12-22T00:00:00Z',type:'event_msg',payload:{type,info}})+'\n';
const sample=event('token_count',{last_token_usage:{input_tokens:272000,cached_input_tokens:100000},total_token_usage:{input_tokens:999999}});
test('single request, idle, resume and compaction boundaries',()=>{
 assert.equal(inspectTail(sample).input,272000);assert.equal(inspectTail(sample).idle,false);
 const done=sample+event('task_complete');assert.equal(inspectTail(done).idle,true);
 assert.equal(inspectTail(done+event('task_started')),null);assert.equal(inspectTail(done+event('context_compacted')),null);
 assert.equal(inspectTail(done+JSON.stringify({type:'compacted'})),null);
 assert.equal(inspectTail(done+event('token_count',{last_token_usage:{input_tokens:10}})).input,10);
});
