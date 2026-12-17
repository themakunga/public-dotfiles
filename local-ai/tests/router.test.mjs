import assert from "node:assert/strict"
import { test } from "node:test"
import { readFile } from "node:fs/promises"
import { candidates, installRouter } from "../.config/opencode/plugins/model-router/lib/router.mjs"

const policy = JSON.parse(await readFile(new URL("../.config/ai/routing.json", import.meta.url)))
const qwen27b = {
  ...policy,
  ...JSON.parse(await readFile(new URL("../../local-ai-qwen27b/.config/ai/host/routing.json", import.meta.url))),
}

function fixture(model = {providerID:"local",id:"auto"}, tokens = 0) {
  const hooks = {}; const switches = []; const storage = new Map()
  const session = { model, tokens: {input:tokens} }
  const ctx = {
    storage: {get:async key=>storage.get(key),set:async(key,value)=>storage.set(key,value)},
    model: {default: async()=>({data:{providerID:"local",id:"auto"}}),list: async () => ({data:["flash","fast","coder","reasoning","auto"].map(id => ({providerID:"local",id,enabled:true,limit:{context:id==="flash"?32768:id==="fast"?65536:131072}})).concat([{...policy.fallback,enabled:true,limit:{context:500000}}])})},
    session: {
      hook: async (name, callback) => { hooks[name] = callback },
      get: async () => session,
      switchModel: async ({model}) => { switches.push(model); session.model = model },
    },
  }
  return {ctx,hooks,switches,session}
}

test("routes questions, code and reasoning locally before OpenAI", () => {
  for(const [text,first] of [["Explain DNS","flash"],["Implement a TypeScript function","coder"],["Review concurrency security","reasoning"],["Implementa una funcion en Python","coder"],["Depura un problema de concurrencia","reasoning"],["What is OpenCode?","flash"]]) {
    const chain=candidates(policy,text)
    assert.equal(chain[0].id,first)
    assert.ok(chain.slice(0,-1).every(model=>model.providerID==="local"))
    assert.deepEqual(chain.at(-1),policy.fallback)
  }
})
test("tries every local candidate before the single cloud fallback",async()=>{
  const f=fixture(); await installRouter(f.ctx,policy)
  await f.hooks.prompt({sessionID:"test",prompt:{text:"Explain DNS"}})
  for(let i=0;i<policy.models.text.length;i++) await f.hooks.retry({sessionID:"test",model:f.session.model,error:{type:"provider.internal"}})
  assert.deepEqual(f.switches.map(m=>m.providerID),policy.models.text.map(()=>"local").concat("openai"))
  const count=f.switches.length
  await f.hooks.retry({sessionID:"test",model:f.session.model,error:{type:"provider.internal"}})
  assert.equal(f.switches.length,count)
  await f.hooks.prompt({sessionID:"test",prompt:{text:"Explain DNS"}})
  assert.equal(f.switches.at(-1).id,"flash")
})
test("skips insufficient contexts and respects explicit model selection",async()=>{
  const f=fixture(undefined,70000); await installRouter(f.ctx,policy)
  await f.hooks.prompt({sessionID:"test",prompt:{text:"Explain DNS"}})
  assert.ok(["reasoning","coder"].includes(f.switches[0].id))
  const explicit=fixture({providerID:"local",id:"coder"}); await installRouter(explicit.ctx,policy)
  await explicit.hooks.prompt({sessionID:"test",prompt:{text:"Explain DNS"}})
  assert.deepEqual(explicit.switches,[])
})
test("does not route cancellations or permission failures to a cloud model",async()=>{
  const f=fixture(); await installRouter(f.ctx,policy)
  await f.hooks.prompt({sessionID:"test",prompt:{text:"Explain DNS"}})
  await f.hooks.retry({sessionID:"test",model:f.session.model,error:{type:"session.cancelled"}})
  assert.equal(f.switches.length,1)
})

test("rechecks local priority after a plugin reload and an initially unset model",async()=>{
  const f=fixture(); f.session.model=undefined; await installRouter(f.ctx,policy)
  await f.hooks.prompt({sessionID:"test",prompt:{text:"Explain DNS"}})
  for(let i=0;i<policy.models.text.length;i++) await f.hooks.retry({sessionID:"test",model:f.session.model,error:{type:"provider.internal"}})
  assert.equal(f.session.model.providerID,"openai")
  await installRouter(f.ctx,policy)
  await f.hooks.prompt({sessionID:"test",prompt:{text:"Explain DNS"}})
  assert.equal(f.session.model.id,"flash")
})

test("a conservative context estimate never sends the first attempt straight to OpenAI",async()=>{
  const f=fixture(undefined,600000); await installRouter(f.ctx,policy)
  await f.hooks.prompt({sessionID:"test",prompt:{text:"Explain DNS"}})
  assert.equal(f.switches[0].providerID,"local")
  assert.ok(["coder","reasoning"].includes(f.switches[0].id))
})

const FREE = {input:0,output:0,cache:{read:0,write:0}}
const freeModel = (id,context=1048576,providerID="opencode") => ({providerID,id,enabled:true,limit:{context},cost:[FREE]})

test("rotates among free OpenCode models before any paid fallback",async()=>{
  const f=fixture(); await installRouter(f.ctx,policy)
  const original=f.ctx.model.list
  f.ctx.model.list=async()=>({data:(await original()).data.concat([
    freeModel("hy4-flash-free",1048576),
    freeModel("big-pickle",200000),
    {...freeModel("paid-flash",1048576),cost:[{input:1,output:1,cache:{read:0,write:0}}]},
    {...freeModel("off-free",1048576),enabled:false},
  ])})
  await f.hooks.prompt({sessionID:"test",prompt:{text:"Explain DNS"}})
  const chain=[]; const count=f.switches.length
  while(true){
    const event={sessionID:"test",model:f.session.model,error:{type:"provider.internal"}}
    await f.hooks.retry(event)
    if(event.decision?.retry!==true) break
    chain.push(f.switches.at(-1))
  }
  const ids=chain.map(m=>m.providerID+"/"+m.id)
  assert.ok(ids.includes("opencode/hy4-flash-free"), ids.join(","))
  assert.ok(ids.includes("opencode/big-pickle"), ids.join(","))
  assert.ok(!ids.some(id=>id.startsWith("opencode/paid-flash")), ids.join(","))
  assert.ok(!ids.some(id=>id.startsWith("opencode/off-free")), ids.join(","))
  // free OpenCode models come before the paid cloud fallback
  assert.ok(ids.indexOf("opencode/hy4-flash-free")<ids.indexOf(policy.fallback.providerID+"/"+policy.fallback.id))
  // widest free OpenCode context first
  assert.ok(ids.indexOf("opencode/hy4-flash-free")<ids.indexOf("opencode/big-pickle"))
  // nothing after the final candidate
  assert.equal(f.switches.length, count+ids.length)
})

test("rescues a session pinned to a model that no longer exists",async()=>{
  const f=fixture({providerID:"opencode",id:"removed-model"}); await installRouter(f.ctx,policy)
  const original=f.ctx.model.list
  f.ctx.model.list=async()=>({data:(await original()).data.concat([freeModel("hy4-flash-free")])})
  await f.hooks.prompt({sessionID:"test",prompt:{text:"Explain DNS"}})
  assert.equal(f.switches.at(-1).providerID,"local")
  assert.ok(f.session.model)
})

test("a failure on a free OpenCode model advances to the next candidate",async()=>{
  const f=fixture(); await installRouter(f.ctx,policy)
  const original=f.ctx.model.list
  f.ctx.model.list=async()=>({data:(await original()).data.concat([freeModel("hy4-flash-free"),freeModel("big-pickle",200000)])})
  await f.hooks.prompt({sessionID:"test",prompt:{text:"Explain DNS"}})
  for(const id of policy.models.text.slice(1).concat("hy4-flash-free")){
    await f.hooks.retry({sessionID:"test",model:f.session.model,error:{type:"provider.internal"}})
    assert.equal(f.session.model.id,id)
  }
  const first=f.switches.at(-1)
  const event={sessionID:"test",model:first,error:{type:"provider.rate_limit",message:"out of tokens"}}
  await f.hooks.retry(event)
  assert.equal(event.decision.retry,true)
  assert.equal(f.switches.at(-1).providerID,"opencode")
  assert.notEqual(f.switches.at(-1).id,first.id)
})

test("qwen27b uses its two local models before Codex even if free models are available", async () => {
  for (const [text, ids] of [
    ["¿Qué es DNS?", ["flash", "reasoning"]],
    ["Implementa una función en Python", ["reasoning", "flash"]],
  ]) {
    const f = fixture()
    const list = f.ctx.model.list
    f.ctx.model.list = async () => ({data: (await list()).data.concat(freeModel("hy4-flash-free"))})
    await installRouter(f.ctx, qwen27b)
    await f.hooks.prompt({sessionID: "test", prompt: {text}})
    for (const id of ids) {
      assert.deepEqual(f.session.model, {providerID: "local", id})
      await f.hooks.retry({sessionID: "test", model: f.session.model, error: {type: "provider.internal"}})
    }
    assert.deepEqual(f.session.model, policy.fallback)
  }
})

test("an explicit model choice clears retry routing from the previous prompt", async () => {
  const f = fixture()
  await installRouter(f.ctx, qwen27b)
  await f.hooks.prompt({sessionID: "test", prompt: {text: "Explain DNS"}})
  f.session.model = {providerID: "local", id: "reasoning"}
  await f.hooks.prompt({sessionID: "test", prompt: {text: "Explain DNS"}})
  await f.hooks.retry({sessionID: "test", model: f.session.model, error: {type: "provider.internal"}})
  assert.deepEqual(f.switches, [{providerID: "local", id: "flash"}])
})

test("freeFallback false and a null fallback keep only local models",async()=>{
  const f=fixture(); await installRouter(f.ctx,{...policy,freeFallback:false,fallback:null})
  const original=f.ctx.model.list
  f.ctx.model.list=async()=>({data:(await original()).data.filter(m=>m.providerID==="local").concat([freeModel("hy4-flash-free")])})
  await f.hooks.prompt({sessionID:"test",prompt:{text:"Explain DNS"}})
  let guard=0
  while(guard++<10){ const event={sessionID:"test",model:f.session.model,error:{type:"provider.internal"}}; await f.hooks.retry(event); if(event.decision?.retry!==true) break }
  assert.ok(f.switches.every(m=>m.providerID==="local"), JSON.stringify(f.switches))
})
