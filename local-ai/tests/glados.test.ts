import { mock, test, expect } from 'bun:test'
import { EventEmitter } from 'node:events'
const calls: any[] = []
mock.module('@opencode/plugin', () => ({ Plugin: { define: (x: any) => x } }))
mock.module('node:child_process', () => ({
  execFileSync: () => '{}',
  spawn: () => { const c: any = new EventEmitter(); c.stdin = new EventEmitter(); c.stdin.end = (s: string) => calls.push(JSON.parse(s)); c.unref = () => {}; return c }
}))
const plugin = (await import('../.config/opencode/plugins/glados/index.ts')).default
const events = [
 {type:'session.created',data:{sessionID:'root',location:{directory:'/home/test/project'}}},
 {type:'session.created',data:{sessionID:'child',parentID:'root',location:{directory:'/home/test/project'}}},
 {type:'session.created',data:{sessionID:'other',location:{directory:'/private/other'}}},
 {type:'session.tool.failed',data:{sessionID:'root'}},
 {type:'session.execution.failed',data:{sessionID:'child'}},
 {type:'session.execution.failed',data:{sessionID:'other'}},
]
test('welcome and failure follow session location and omit child sessions', async () => {
 const ctx: any = {location:{directory:'/home/test/project'}, session:{hook:async()=>{},get:async()=>({location:{directory:'/private/other'}})}, tool:{hook:async()=>{}},permission:{hook:async()=>{}}, event:{subscribe:async function*(){yield* events}}}
 await plugin.setup(ctx)
 await new Promise(resolve=>setTimeout(resolve, 20))
 expect(calls.map(x=>[x.hook_event_name,x.session_id,x.cwd])).toEqual([['SessionStart','root','/home/test/project'],['Failure','root','/home/test/project']])
})
