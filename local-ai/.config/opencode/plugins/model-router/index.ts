import { Plugin } from "@opencode/plugin"
import { readFile } from "node:fs/promises"
import { homedir } from "node:os"
import { join } from "node:path"
import { installRouter } from "./lib/router.mjs"

export default Plugin.define({
  id: "local-first-router",
  async setup(ctx) {
    const config = join(process.env.XDG_CONFIG_HOME ?? join(homedir(), ".config"), "ai")
    const policy = JSON.parse(await readFile(join(config, "routing.json"), "utf8"))
    const host = await readFile(join(config, "host/routing.json"), "utf8").catch((error) => {
      if (error.code !== "ENOENT") throw error
      return "{}"
    })
    Object.assign(policy, JSON.parse(host))
    if (/^(1|true)$/i.test(process.env.OPENCODE_DISABLE_FREE_MODELS ?? "")) policy.freeFallback = false
    await installRouter(ctx, policy)
  },
})
