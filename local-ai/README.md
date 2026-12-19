# Local AI and OpenCode

`applicationModules.ai` in nix-systems owns the Codex, Claude Code, OpenCode,
Gemini CLI and llama.cpp switches. Stow deploys this package into the user's home.
Public configuration lives here; identities, journals and speech catalogs stay in
`~/.vaults/amgmt`. Authentication is runtime-private and must never be committed.

## Usage

```sh
ai-server                         # foreground llama.cpp router; only one instance
ai                                # OpenCode mini with the local-first router
ai --model flash "Explain DNS"     # smallest local model, thinking disabled
ai --model fast                    # interactive Qwen3 4B
ai --model coder "Explain this code"
ai --model reasoning "Compare these designs"
```

Outer Heaven sets `my.apps.llama.profile = "qwen27b"` in Nix. The
`applicationModules.ai` bundle adds the matching `local-ai-qwen27b` Stow
package on any host that selects this profile. Its two presets
are Qwen3.5 0.8B Q4_K_M (`local/flash`, 32,768 tokens) and Qwen3.8 27B Q4_K_M
(`local/reasoning`, 65,536 tokens). The 27B weights need about 19.4 GB of disk
space and are downloaded on first use. The service is bound to localhost and
keeps at most one model loaded. Run `ai-route "Explain DNS"` to preview the
route, `ai "Explain DNS"` to use it, or `ai --model reasoning "Review this code"`
to pin the larger model for a request.

When replacing or removing an existing profile, unstow its package before
activation so the old overlay does not remain in the home directory.

The `qwen27b` router tries the small model first for quick questions and
the 27B model first for coding or reasoning. It tries compatible local models
before the native OpenAI Codex fallback. This policy excludes free OpenCode
models. Independently, `my.apps.opencode.disableFreeModels = true` hides free
models in OpenCode and excludes them from automatic routing on any host.
Connect OpenAI with ChatGPT in
OpenCode using `/connect` to enable the Codex fallback. Explicit local model
selection keeps the request local. Automatic fallback can send the prompt and
session context to OpenAI after local errors.

### Default presets

The router loads at most one model at a time and downloads missing Q4_K_M weights
from Hugging Face on demand. Flash uses Qwen3 0.6B, fast uses Qwen3 4B, coder uses
Qwen2.5 Coder 7B, and reasoning uses Qwen3 8B. Flash is a local quick-question
profile; it does not use Gemini Flash or any cloud inference API.

Chat presets and OpenCode agree on context limits: coder/reasoning use 131,072
tokens with YaRN 4, fast uses 65,536 with YaRN 2, and flash retains its native
32,768. Quantized KV caches and one loaded model limit memory use. Automatic
compaction keeps 8,192 recent tokens with an 8,192-token buffer. This does not expand the
model's trained context; compaction can discard detail. Small models cannot
provide the same reasoning or instruction-following reliability as Codex models.
Qwen3 thinking is disabled for fast/flash requests and retained for reasoning.

OpenCode reads the shared SOUL and OpenCode JOURNAL instructions. It discovers
portable skills through `~/.agents/skills` and `~/.claude/skills`; Codex-only app
connectors and plugin tools are not transferred. The GLaDOS plugin maps native
OpenCode events to the shared Codex adapter for prompt admission, welcome, user
input, approval, and successful completion. A session gets one welcome when
created or first run after the plugin loads. Only a failed top-level turn
triggers a failure alert. Tool errors, retries, and interruptions stay silent.

When the Nix llama router service is enabled, do not also start `ai-server`.
Standalone heavy commands share `~/.local/state/ai/heavy.lock`; do not delete an
active lock. After a crash, verify no heavy job is running before removing a stale
empty lock directory. Keep client URLs in sync if changing the server bind/port.
Do not bind to a public interface without adding authentication and network controls.

`opencode/service.json` is generated private state. It is ignored even when the
configuration directory is a Stow symlink. A previously published service password
must be rotated through the owner's service lifecycle; removing a tracked file
does not remove earlier Git history.

The native `model-router` plugin defaults to `local/auto`, classifies the task
using `~/.config/ai/routing.json`, skips models with insufficient reported context,
and tries all eligible local alternatives before cloud providers. The default
policy can try available free OpenCode models before `openai/gpt-6.1-sol`. It switches
models through the native retry hook within the same conversation and rechecks
local models on the next user prompt. Explicit model choices bypass the router.
The OpenAI fallback uses the current user's existing `/connect` authentication;
no credentials are copied or committed. Availability fallback does not detect a
successful but incorrect answer. Larger context consumes additional RAM and can
reduce short-prompt quality; inference on the actual hardware remains necessary.

Run `python3 local-ai/check.py` from the repository root to check CLI arguments,
unknown-model rejection and published client/server context agreement. These
checks use command stubs and do not download weights or exercise model inference.

Run `node --test local-ai/tests/router.test.mjs` for routing policy checks and
`python3 local-ai/tests/native-router.py --qwen27b` for an isolated native OpenCode test
using only mock localhost providers. The latter proves local-before-cloud ordering
without downloading models or calling a real cloud API.
