#!/bin/bash
# Shared settings for the on-device offline llama-server and its clients.
# Sourced, not executed directly. Nothing here touches the network beyond
# 127.0.0.1.

: "${LOCAL_LLM_CONFIG_DIR:=$HOME/.config/local-llm}"
: "${LOCAL_LLM_OFFLINE_MODEL_DIR:=$HOME/.local/share/local-llm/models}"
# Prefer the 30B coder model when it has been downloaded; otherwise fall back
# to the small Qwen3-4B model (quick download, weaker tool use).
if [ -z "${LOCAL_LLM_OFFLINE_MODEL_FILE:-}" ]; then
  if [ -f "$LOCAL_LLM_OFFLINE_MODEL_DIR/Qwen3-Coder-30B-A3B-Instruct-Q4_K_M.gguf" ]; then
    LOCAL_LLM_OFFLINE_MODEL_FILE="$LOCAL_LLM_OFFLINE_MODEL_DIR/Qwen3-Coder-30B-A3B-Instruct-Q4_K_M.gguf"
    : "${LOCAL_LLM_OFFLINE_ALIAS:=local/qwen3-coder-30b-a3b}"
  else
    LOCAL_LLM_OFFLINE_MODEL_FILE="$LOCAL_LLM_OFFLINE_MODEL_DIR/Qwen3-4B-Instruct-2507-Q4_K_M.gguf"
    : "${LOCAL_LLM_OFFLINE_ALIAS:=local/qwen3-4b-instruct}"
  fi
fi
: "${LOCAL_LLM_OFFLINE_ALIAS:=local/$(basename "$LOCAL_LLM_OFFLINE_MODEL_FILE" .gguf)}"
: "${LOCAL_LLM_OFFLINE_PORT:=8090}"
: "${LOCAL_LLM_OFFLINE_CTX:=65536}"
: "${LOCAL_LLM_OFFLINE_KV_TYPE:=q8_0}"
: "${LOCAL_LLM_OFFLINE_API_KEY_FILE:=$LOCAL_LLM_CONFIG_DIR/offline-api-key}"
: "${LOCAL_LLM_OFFLINE_STATE_DIR:=$HOME/.local/state/local-llm/offline}"
: "${LOCAL_LLM_OFFLINE_PID_FILE:=$LOCAL_LLM_OFFLINE_STATE_DIR/server.pid}"
: "${LOCAL_LLM_OFFLINE_LOG:=$HOME/Library/Logs/local-llm-offline-server.log}"

mkdir -p "$LOCAL_LLM_OFFLINE_STATE_DIR"

local_llm_offline_base_url() {
  echo "http://127.0.0.1:${LOCAL_LLM_OFFLINE_PORT}"
}

# A loopback-only server still gets a bearer key so other local users or
# browser pages cannot drive it. Generated once, mode 0600, never committed.
local_llm_offline_require_key() {
  if [ ! -s "$LOCAL_LLM_OFFLINE_API_KEY_FILE" ]; then
    install -d -m 700 "$(dirname "$LOCAL_LLM_OFFLINE_API_KEY_FILE")"
    (umask 077 && openssl rand -hex 32 >"$LOCAL_LLM_OFFLINE_API_KEY_FILE")
  fi
  LOCAL_LLM_OFFLINE_API_KEY="$(tr -d '[:space:]' <"$LOCAL_LLM_OFFLINE_API_KEY_FILE")"
  export LOCAL_LLM_OFFLINE_API_KEY
}

local_llm_offline_healthy() {
  [ "$(curl -s -o /dev/null -w '%{http_code}' -m 2 \
    "$(local_llm_offline_base_url)/health" 2>/dev/null || true)" = 200 ]
}

# Client session lifecycle. Each offline client wrapper registers its PID; the
# session that started the server stops it once no registered session remains,
# so model memory is not left resident by accident. Set
# LOCAL_LLM_OFFLINE_KEEP_SERVER=1 to leave it running. Callers must not `exec`
# their client afterwards (the EXIT trap does the cleanup).
local_llm_offline_session_begin() {
  local script_dir="$1"
  LOCAL_LLM_OFFLINE_CLIENTS_DIR="$LOCAL_LLM_OFFLINE_STATE_DIR/clients"
  LOCAL_LLM_OFFLINE_OWNER_MARK="$LOCAL_LLM_OFFLINE_STATE_DIR/started-by-wrapper"
  LOCAL_LLM_OFFLINE_SERVER_CMD="$script_dir/local-llm-offline-server"
  mkdir -p "$LOCAL_LLM_OFFLINE_CLIENTS_DIR"
  if ! local_llm_offline_healthy; then
    "$LOCAL_LLM_OFFLINE_SERVER_CMD" ensure
    : >"$LOCAL_LLM_OFFLINE_OWNER_MARK"
  fi
  touch "$LOCAL_LLM_OFFLINE_CLIENTS_DIR/$$"
  trap local_llm_offline_session_end EXIT
  trap 'exit 130' INT TERM HUP
}

local_llm_offline_session_end() {
  local f live=0
  rm -f "$LOCAL_LLM_OFFLINE_CLIENTS_DIR/$$"
  for f in "$LOCAL_LLM_OFFLINE_CLIENTS_DIR"/*; do
    [ -e "$f" ] || continue
    if kill -0 "${f##*/}" 2>/dev/null; then live=1; else rm -f "$f"; fi
  done
  if [ "$live" = 0 ] && [ -e "$LOCAL_LLM_OFFLINE_OWNER_MARK" ] \
    && [ "${LOCAL_LLM_OFFLINE_KEEP_SERVER:-0}" != 1 ]; then
    rm -f "$LOCAL_LLM_OFFLINE_OWNER_MARK"
    "$LOCAL_LLM_OFFLINE_SERVER_CMD" stop >/dev/null 2>&1 || true
  fi
}
