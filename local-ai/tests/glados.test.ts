import { expect, mock, test } from "bun:test"
import { EventEmitter } from "node:events"

type Payload = { hook_event_name: string; session_id: string; cwd: string; tool_name?: string }
const calls: Payload[] = []

mock.module("@opencode/plugin", () => ({ Plugin: { define: (plugin: unknown) => plugin } }))
mock.module("node:child_process", () => ({
  execFileSync: (_bin: string, _args: string[], { input }: { input: string }) => {
    calls.push(JSON.parse(input))
    return JSON.stringify({ hookSpecificOutput: { additionalContext: "Renew the catalog." } })
  },
  spawn: () => Object.assign(new EventEmitter(), {
    stdin: Object.assign(new EventEmitter(), { end: (input: string) => calls.push(JSON.parse(input)) }),
    unref() {},
  }),
}))

const plugin = (await import("../.config/opencode/plugins/glados/index.ts")).default
const cwd = "/home/test/project"

function runtime() {
  let emit: (type: string, sessionID: string) => void
  let subscriptions: string[]
  const callbacks = new Map<string, (event: any) => void>()
  const hook = async (name: string, callback: (event: any) => void) => { callbacks.set(name, callback) }
  const sessions = new Map([
    ["root", { location: { directory: cwd } }],
    ["resumed", { location: { directory: cwd } }],
    ["child", { parentID: "root", location: { directory: cwd } }],
    ["other", { location: { directory: "/private/other" } }],
  ])
  const ctx = {
    location: { directory: cwd },
    session: { hook, get: async ({ sessionID }: { sessionID: string }) => sessions.get(sessionID) },
    tool: { hook },
    permission: { hook },
    event: {
      async *subscribe({ types, signal }: { types: string[]; signal: AbortSignal }) {
        subscriptions = types
        while (!signal.aborted) {
          const event = await new Promise<{ type: string; data: { sessionID: string } } | undefined>((resolve) => {
            emit = (type, sessionID) => { if (types.includes(type)) resolve({ type, data: { sessionID } }) }
            signal.onabort = () => resolve(undefined)
          })
          if (event) yield event
        }
      },
    },
  }
  return {
    ctx,
    callbacks,
    async event(type: string, sessionID: string) {
      emit(type, sessionID)
      await new Promise((resolve) => setTimeout(resolve, 0))
    },
    subscriptions: () => subscriptions,
  }
}

test("only top-level session lifecycle events trigger welcome, completion, and failure", async () => {
  calls.length = 0
  const fixture = runtime()
  const dispose = await plugin.setup(fixture.ctx)
  try {
    await fixture.event("session.created", "root")
    await fixture.event("session.execution.started", "root")
    await fixture.event("session.tool.failed", "root")
    await fixture.event("session.step.failed", "root")
    await fixture.event("session.execution.interrupted", "root")
    await fixture.event("session.execution.succeeded", "root")
    await fixture.event("session.execution.started", "resumed")
    await fixture.event("session.execution.started", "resumed")
    await fixture.event("session.execution.failed", "resumed")
    await fixture.event("session.created", "child")
    await fixture.event("session.execution.failed", "child")
    await fixture.event("session.execution.failed", "other")
    expect(fixture.subscriptions()).not.toContain("session.tool.failed")
    expect(calls.map(({ hook_event_name, session_id }) => [hook_event_name, session_id])).toEqual([
      ["SessionStart", "root"],
      ["Stop", "root"],
      ["SessionStart", "resumed"],
      ["Failure", "resumed"],
    ])
    expect(calls.every((call) => call.cwd === cwd)).toBe(true)
  } finally {
    dispose()
  }
})

test("prompt, input, and approval use the same GLaDOS hook payloads as Codex", async () => {
  calls.length = 0
  const fixture = runtime()
  const dispose = await plugin.setup(fixture.ctx)
  try {
    const prompt = { text: "Hello" }
    fixture.callbacks.get("prompt")!({ sessionID: "root", prompt })
    fixture.callbacks.get("execute.before")!({ sessionID: "root", tool: "mcp.request_user_input_async" })
    fixture.callbacks.get("execute.before")!({ sessionID: "root", tool: "shell" })
    fixture.callbacks.get("evaluate")!({ sessionID: "root", effect: "allow" })
    fixture.callbacks.get("evaluate")!({ sessionID: "root", effect: "ask" })
    expect(prompt.text).toBe("Hello\n\nRenew the catalog.")
    expect(calls).toEqual([
      { hook_event_name: "UserPromptSubmit", session_id: "root", cwd },
      { hook_event_name: "PreToolUse", session_id: "root", cwd, tool_name: "mcp.request_user_input_async" },
      { hook_event_name: "PermissionRequest", session_id: "root", cwd },
    ])
  } finally {
    dispose()
  }
})
