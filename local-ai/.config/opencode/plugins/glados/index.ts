import { Plugin } from "@opencode/plugin"
import { execFileSync, spawn } from "node:child_process"
import { appendFileSync, mkdirSync } from "node:fs"
import { homedir } from "node:os"
import { join } from "node:path"

const AGENT = "opencode"
const INPUT_TOOLS = /(^|[._])(?:request_user_input|question)(?:_async)?$/
const SESSION_EVENTS = {
  "session.created": "SessionStart",
  "session.execution.started": "SessionStart",
  "session.execution.succeeded": "Stop",
  "session.execution.failed": "Failure",
} as const
const HOME = homedir()
const BIN = join(HOME, ".local", "bin", "glados-agent")
const STATE_DIR = join(HOME, ".local", "state", "opencode")
const LOG_FILE = join(STATE_DIR, "glados.log")

function log(message: string) {
  try {
    mkdirSync(STATE_DIR, { recursive: true })
    appendFileSync(LOG_FILE, `${new Date().toISOString()} ${message}\n`)
  } catch {
    // Logging must never break the session.
  }
}

function payload(
  event: string,
  sessionID: string | undefined,
  cwd: string,
  extra: Record<string, unknown> = {},
) {
  return JSON.stringify({
    hook_event_name: event,
    session_id: sessionID,
    cwd,
    ...extra,
  })
}

function hookSync(
  event: string,
  sessionID: string | undefined,
  cwd: string,
  extra: Record<string, unknown> = {},
) {
  try {
    const output = execFileSync(BIN, ["--agent", AGENT, "hook"], {
      input: payload(event, sessionID, cwd, extra),
      encoding: "utf8",
      timeout: 15_000,
      stdio: ["pipe", "pipe", "pipe"],
    })
    return output.trim() ? JSON.parse(output) : {}
  } catch (error) {
    log(`hook ${event} failed: ${error instanceof Error ? error.message : String(error)}`)
    return {}
  }
}

function hookAsync(
  event: string,
  sessionID: string | undefined,
  cwd: string,
  extra: Record<string, unknown> = {},
) {
  try {
    const child = spawn(BIN, ["--agent", AGENT, "hook"], {
      detached: true,
      stdio: ["pipe", "ignore", "ignore"],
    })
    child.on("error", (error) => log(`hook ${event} spawn failed: ${error.message}`))
    child.stdin?.on("error", (error) => log(`hook ${event} stdin failed: ${error.message}`))
    child.stdin?.end(payload(event, sessionID, cwd, extra))
    child.unref()
  } catch (error) {
    log(`hook ${event} failed: ${error instanceof Error ? error.message : String(error)}`)
  }
}

export default Plugin.define({
  id: "glados",
  async setup(ctx) {
    const cwd = ctx.location.directory

    // Codex UserPromptSubmit: inject the daily renewal reminder into the prompt.
    await ctx.session.hook("prompt", (event) => {
      const result = hookSync("UserPromptSubmit", event.sessionID, cwd)
      const context = result?.hookSpecificOutput?.additionalContext
      if (typeof context === "string" && context.length > 0) {
        event.prompt.text = `${event.prompt.text}\n\n${context}`
      }
    })

    // Codex PreToolUse(request_user_input): speak the input alert before asking.
    await ctx.tool.hook("execute.before", (event) => {
      if (!INPUT_TOOLS.test(event.tool)) return
      hookAsync("PreToolUse", event.sessionID, cwd, { tool_name: event.tool })
    })

    // Codex PermissionRequest: speak only when a native approval prompt is required.
    await ctx.permission.hook("evaluate", (event) => {
      if (event.effect !== "ask") return
      hookAsync("PermissionRequest", event.sessionID, cwd)
    })

    const welcomed = new Set<string>()
    const controller = new AbortController()
    void (async () => {
      try {
        for await (const event of ctx.event.subscribe({
          types: [
            "session.created",
            "session.execution.started",
            "session.execution.succeeded",
            "session.execution.failed",
          ],
          signal: controller.signal,
        })) {
          const record = event as unknown as {
            sessionID?: string
            data?: { sessionID?: string }
          }
          const sessionID = record.sessionID ?? record.data?.sessionID
          if (!sessionID) continue
          const hook = SESSION_EVENTS[event.type]
          if (!hook || (hook === "SessionStart" && welcomed.has(sessionID))) continue
          void (async () => {
            try {
              // The event stream also carries sessions from other locations.
              const session = await ctx.session.get({ sessionID })
              if (session.parentID || session.location?.directory !== cwd) return
              if (hook === "SessionStart") {
                // Standalone and resumed sessions may start before the plugin subscribes.
                if (welcomed.has(sessionID)) return
                welcomed.add(sessionID)
              }
              hookAsync(hook, sessionID, cwd)
            } catch (error) {
              log(`session event handling failed: ${error instanceof Error ? error.message : String(error)}`)
            }
          })()
        }
      } catch (error) {
        if (!controller.signal.aborted) {
          log(
            `event subscription failed: ${
              error instanceof Error ? error.message : String(error)
            }`,
          )
        }
      }
    })()

    return () => controller.abort()
  },
})
