import { Plugin } from "@opencode/plugin"
import { execFile } from "node:child_process"
import { createHash } from "node:crypto"
import { appendFileSync, existsSync, mkdirSync } from "node:fs"
import { readFile, stat, unlink, writeFile } from "node:fs/promises"
import { homedir, hostname as osHostname, tmpdir } from "node:os"
import { join } from "node:path"
import { promisify } from "node:util"

const execFileAsync = promisify(execFile)

const HOME = homedir()
const AGENT = "OpenCode"
const LOCAL_BIN = join(HOME, ".local", "bin", "journal-maintenance")
const BIN = existsSync(LOCAL_BIN) ? LOCAL_BIN : "journal-maintenance"
const STATE_DIR = join(HOME, ".local", "state", "opencode")
const LOG_FILE = join(STATE_DIR, "journal.log")
const REMINDER = [
  "Journal policy: when this turn produced meaningful work, append one entry with",
  "`journal-maintenance entry OpenCode <file>` and publish it with",
  "`journal-maintenance publish entry journal-current.md` before the final answer.",
  "Use the host's local clock (not UTC) for the entry heading.",
  "Do not record greetings or work the user asked to skip.",
].join(" ")
const FILE_TOOLS = /^(edit|write|patch|multiedit|apply_patch)$/
const TOOL_EVIDENCE = /^(shell|execute|edit|write|patch|multiedit|apply_patch)$/
const SKIP_TEXT = /^(?:<|\[SYSTEM|# AGENTS\.md|Caveat:|This session is being continued)/
const SKIP_JOURNAL =
  /(?:no|sin)\s+(?:actualices|registres|guardes|escribas|anotes|agregues|hagas)\s+(?:el\s+)?(?:journal|diario)|skip\s+(?:the\s+)?journal/i

type Message = {
  id?: string
  type?: string
  text?: string
  parentID?: string
  time?: { created?: number }
  content?: Array<{
    type?: string
    name?: string
    state?: { status?: string; input?: Record<string, unknown> }
  }>
}

function log(message: string) {
  try {
    mkdirSync(STATE_DIR, { recursive: true })
    appendFileSync(LOG_FILE, `${new Date().toISOString()} ${message}\n`)
  } catch {
    // Logging must never break a session.
  }
}

function clip(text: string, limit = 160) {
  const line = text.replace(/\s+/g, " ").trim()
  return line.length > limit ? `${line.slice(0, limit - 1)}…` : line
}

function isSubstantive(text: string) {
  const line = text.trim()
  if (line.length <= 3) return false
  if (SKIP_TEXT.test(line)) return false
  if (line.includes("task-notification")) return false
  return true
}

function pathFromInput(input: Record<string, unknown> | undefined) {
  if (!input) return undefined
  for (const key of ["filePath", "file_path", "path", "filename", "file"]) {
    const value = input[key]
    if (typeof value === "string" && value.length > 0) return value
  }
  return undefined
}

async function journalVault() {
  try {
    const value = (await readFile(join(HOME, ".obsidian-journal-vault"), "utf8")).trim()
    return value.length > 0 ? value : undefined
  } catch {
    return undefined
  }
}

function clock(date = new Date()) {
  return `${String(date.getHours()).padStart(2, "0")}:${String(date.getMinutes()).padStart(2, "0")}`
}

function sessionHash(sessionID: string) {
  return createHash("sha256").update(sessionID).digest("hex").slice(0, 8)
}

function relativeFile(file: string, cwd: string) {
  const prefix = cwd.endsWith("/") ? cwd : `${cwd}/`
  return file.startsWith(prefix) ? file.slice(prefix.length) : file
}

function entryText(input: {
  sessionID: string
  host: string
  cwd: string
  users: string[]
  files: string[]
}) {
  const work = input.users.length
    ? input.users.map((text) => `- ${text}`).join("\n")
    : "- Session executed tool calls without a substantive user request."
  const files = input.files.length
    ? input.files.map((file) => `- ${relativeFile(file, input.cwd)}`).join("\n")
    : "- none"
  return [
    `### ${clock()} - ${sessionHash(input.sessionID)} - ${AGENT} - ${input.host}`,
    "",
    "**Work:**",
    work,
    "",
    `**CWD:** ${input.cwd}`,
    "",
    "**Files:**",
    files,
    "",
    "**Verification:**",
    "Auto-captured by the OpenCode journal plugin after the turn; results were not independently verified.",
    "",
    "**Pending:**",
    "none",
    "",
  ].join("\n")
}

async function hostname() {
  return osHostname().split(".")[0] || "local"
}

async function publish(entry: string) {
  const file = join(tmpdir(), `opencode-journal-${process.pid}-${Date.now()}.md`)
  await writeFile(file, entry, "utf8")
  try {
    await execFileAsync(BIN, ["entry", AGENT, file], { timeout: 90_000, cwd: HOME })
    await execFileAsync(BIN, ["publish", "entry", "journal-current.md"], {
      timeout: 120_000,
      cwd: HOME,
    })
  } finally {
    await unlink(file).catch(() => undefined)
  }
}

export default Plugin.define({
  id: "journal",
  async setup(ctx) {
    if (!(await journalVault())) {
      log("disabled: no selected journal vault")
      return
    }
    mkdirSync(join(STATE_DIR, "journal-claims"), { recursive: true })

    const chains = new Map<string, Promise<void>>()
    const controller = new AbortController()

    // Keep the agent's own entries as the quality path. This reminder restates the
    // journal rule close to the final answer, where long sessions tend to forget it.
    await ctx.session.hook("context", (event) => {
      const kind = (event as unknown as { kind?: string }).kind
      if (kind && kind !== "primary") return
      const present = event.system.some(
        (part) => typeof part === "object" && part.type === "text" && part.text === REMINDER,
      )
      if (!present) event.system.push({ type: "text", text: REMINDER })
    })

    void (async () => {
      try {
        for await (const event of ctx.event.subscribe({
          types: ["session.execution.succeeded"],
          signal: controller.signal,
        })) {
          const record = event as unknown as {
            sessionID?: string
            data?: { sessionID?: string }
            location?: { directory?: string }
          }
          const sessionID = record.sessionID ?? record.data?.sessionID
          if (!sessionID) continue

          const previous = chains.get(sessionID) ?? Promise.resolve()
          const next = previous
            .then(async () => {
              const info = await ctx.session.get({ sessionID })
              const directory = info.location?.directory
              if (!directory) return
              if (info.parentID) return

              const messages = (await ctx.session.context({ sessionID })) as Message[]
              let lastUser = -1
              for (let index = messages.length - 1; index >= 0; index -= 1) {
                if (messages[index]?.type === "user") {
                  lastUser = index
                  break
                }
              }
              if (lastUser < 0) return

              const prompt = messages[lastUser]?.text ?? ""
              if (SKIP_JOURNAL.test(prompt)) return

              const stateKey = `journal/${sessionID}`
              const state = (await ctx.storage.get(stateKey)) as
                | { lastMessageID?: string; lastCapturedAt?: number }
                | undefined
              const lastID = messages[messages.length - 1]?.id
              if (lastID && state?.lastMessageID === lastID) return

              const users: string[] = []
              const files: string[] = []
              let tools = 0
              for (const message of messages.slice(lastUser)) {
                if (message.type === "user") {
                  const text = message.text ?? ""
                  if (isSubstantive(text)) users.push(clip(text))
                  continue
                }
                if (message.type !== "assistant") continue
                for (const part of message.content ?? []) {
                  if (part.type !== "tool" || !part.name) continue
                  if (TOOL_EVIDENCE.test(part.name)) tools += 1
                  if (!FILE_TOOLS.test(part.name)) continue
                  const file = pathFromInput(part.state?.input)
                  if (file && !files.includes(file)) files.push(file)
                }
              }
              if (files.length === 0 && tools === 0) return

              // The agent already appended or published this turn's entry: the
              // journal was written after the user prompt that started the turn.
              const vault = await journalVault()
              const started = messages[lastUser]?.time?.created ?? 0
              if (vault && started > 0) {
                try {
                  const current = (await stat(join(vault, "journal-current.md"))).mtimeMs
                  if (current > started) {
                    await ctx.storage.set(stateKey, {
                      lastMessageID: lastID,
                      lastCapturedAt: state?.lastCapturedAt ?? 0,
                    })
                    log(`skip ${sessionID}: agent already published this turn`)
                    return
                  }
                } catch {
                  // A missing current file means the day rolled over; let entry.lua report it.
                }
              }

              const entry = entryText({
                sessionID,
                host: await hostname(),
                cwd: directory,
                users,
                files,
              })
              // Cross-instance guard: only the first plugin instance publishes this turn.
              const claim = join(STATE_DIR, "journal-claims", `${sessionID}-${lastID ?? "unknown"}`)
              try {
                mkdirSync(claim, { recursive: false })
              } catch (error) {
                if ((error as NodeJS.ErrnoException).code === "EEXIST") {
                  log(`skip ${sessionID}: another instance already published this turn`)
                  return
                }
                throw error
              }
              await publish(entry)
              await ctx.storage.set(stateKey, {
                lastMessageID: lastID,
                lastCapturedAt: Date.now(),
              })
              log(`captured ${sessionID} in ${directory}`)
            })
            .catch((error) => {
              const message = error instanceof Error ? error.message : String(error)
              log(`capture ${sessionID} failed: ${message}`)
            })
          chains.set(sessionID, next)
          await next
        }
      } catch (error) {
        if (!controller.signal.aborted) {
          log(`event subscription failed: ${error instanceof Error ? error.message : String(error)}`)
        }
      }
    })()

    return () => controller.abort()
  },
})
