# Offline on-device model (no network)

For a laptop with no tailnet or internet (first set up on `macbook-air`,
Apple M5, 32 GB, 2026-12-07). Unlike the fleet wrappers, nothing here talks to
`macmini:8081`: a `llama-server` runs on the client itself, bound only to
`127.0.0.1`.

| Command | What it does |
|---|---|
| `bin/claude-local-llm-offline [claude args]` | Claude Code (`--bare`, apiKeyHelper, MCP off by default) against the on-device server |
| `bin/codex-local-llm-offline [codex args]` | Codex with process-only `-c` provider/catalog overrides (`--no-daemon`); `~/.codex/config.toml` untouched |
| `bin/local-llm-offline-server start\|stop\|status\|logs` | Manage the server directly |

The client wrappers start the server on demand (model load takes seconds) and
stop it when the last offline client exits, unless it was already running or
`LOCAL_LLM_OFFLINE_KEEP_SERVER=1`. On `macbook-air` they are symlinked into
`~/.local/bin`, so they run from any shell, including Claude Code's Bash tool:

```bash
claude-local-llm-offline -p 'Reply with exactly: pong'
codex-local-llm-offline exec 'Reply with exactly the word: pong'
```

## Models

Download while online into `~/.local/share/local-llm/models/`. The wrappers
prefer the first file that exists:

| File | Alias | Size | Notes |
|---|---|---:|---|
| `Qwen3-Coder-30B-A3B-Instruct-Q4_K_M.gguf` | `local/qwen3-coder-30b-a3b` | 18.6 GB | Preferred coder model (MoE, 3B active); ~22 GB resident at 64K ctx |
| `Qwen3-4B-Instruct-2507-Q4_K_M.gguf` | `local/qwen3-4b-instruct` | 2.5 GB | Small fallback; agent/tool use is noticeably weaker |

```bash
cd ~/.local/share/local-llm/models
curl -fL -C - -o Qwen3-Coder-30B-A3B-Instruct-Q4_K_M.gguf.part \
  https://huggingface.co/unsloth/Qwen3-Coder-30B-A3B-Instruct-GGUF/resolve/main/Qwen3-Coder-30B-A3B-Instruct-Q4_K_M.gguf \
  && mv Qwen3-Coder-30B-A3B-Instruct-Q4_K_M.gguf.part Qwen3-Coder-30B-A3B-Instruct-Q4_K_M.gguf
```

(`-C -` resumes a partial `.part` file.) Any other GGUF works with
`LOCAL_LLM_OFFLINE_MODEL_FILE=/path/model.gguf` (alias then defaults to
`local/<file stem>`, or set `LOCAL_LLM_OFFLINE_ALIAS`).

## Server settings

`llama-server --host 127.0.0.1 --port 8090 --ctx-size 65536 --parallel 1
--cache-type-k/v q8_0 --flash-attn on --jinja --offline`, with a bearer key
from `~/.config/local-llm/offline-api-key` (generated on first use, mode
0600, passed via `--api-key-file`, never committed). Overrides:
`LOCAL_LLM_OFFLINE_PORT`, `_CTX`, `_KV_TYPE`, `_EXTRA_ARGS`,
`_START_TIMEOUT`. State: `~/.local/state/local-llm/offline/`; log:
`~/Library/Logs/local-llm-offline-server.log`. Requires `brew "llama.cpp"`.

## Notes

- Claude Code: every built-in alias (Opus/Sonnet/Haiku, small-fast) maps to
  the one loaded model so nothing requests an unloaded model;
  `CLAUDE_CODE_MAX_CONTEXT_TOKENS` follows the server context;
  nonessential traffic and the autoupdater are disabled. Set
  `CLAUDE_LOCAL_LLM_DISABLE_MCP=0` to load `~/.claude.json` MCP servers
  (remote ones will fail offline).
- Codex: the wrapper derives a one-model catalog from
  `codex-metadata/local-router-model-catalog.json` into the state dir.
  `--no-daemon` is required because a shared app-server daemon would ignore
  per-process provider overrides.
- Pi is not wired to the offline server yet.

## Verification

2026-12-07 on `macbook-air` with Qwen3-4B-Instruct-2507 Q4_K_M (~7 GiB
resident at 64K ctx): `claude-local-llm-offline -p --max-turns 1 'Reply with
exactly: pong'` returned `pong` in 10.6 s including cold server start;
`codex-local-llm-offline --ask-for-approval never --sandbox read-only exec
'Reply with exactly the word: pong'` returned `pong` in 19 s against the
already-running server. The server correctly stayed up while another offline
session was still registered.
