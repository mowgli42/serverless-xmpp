#!/usr/bin/env bash
# Start Connection Service for laptop checkout (assigned ports only).
set -euo pipefail

: "${CHECKOUT_ARTIFACTS:?}"
: "${PORT:?}"
: "${API_PORT:?}"
: "${LOOP_ROOT:?}"

# shellcheck source=/dev/null
source "${LOOP_ROOT}/scripts/checkout/_lib.sh"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
P2P_PORT="${EXTRA_PORT_3:-$((CHECKOUT_PORT_BASE + 3))}"

if [[ -x "$ROOT/.venv/bin/python" ]]; then
  PY="$ROOT/.venv/bin/python"
elif command -v python3 >/dev/null 2>&1; then
  PY=python3
else
  echo "python not found" >&2
  exit 1
fi

mkdir -p "$CHECKOUT_ARTIFACTS"
: >"$CHECKOUT_ARTIFACTS/pids.txt"

CONFIG_HOME="$CHECKOUT_ARTIFACTS/config"
CONFIG_DIR="$CONFIG_HOME/xmpp-p2p-chat"
DATA_DIR="$CHECKOUT_ARTIFACTS/data"
mkdir -p "$CONFIG_DIR"

"$PY" "$ROOT/scripts/seed-screenshot-data.py" "$DATA_DIR"

cat >"$CONFIG_DIR/config.toml" <<CFG
[data]
directory = "$DATA_DIR"

[connection]
default_transport = "direct-p2p"
api_host = "127.0.0.1"
api_port = ${API_PORT}

[p2p]
local_jid = "alice@p2p.local"
listen_host = "127.0.0.1"
listen_port = ${P2P_PORT}
mdns_enabled = false

[ui]
serve_web = true
web_host = "127.0.0.1"
web_port = ${PORT}

[security]
allow_self_signed_direct = true
CFG

WEB_DIST="$ROOT/web_ui/dist"
if [[ ! -f "$WEB_DIST/index.html" ]]; then
  if [[ -d "$ROOT/web_ui/node_modules" ]]; then
    (cd "$ROOT/web_ui" && npm run build --silent)
  else
    (cd "$ROOT/web_ui" && npm install --silent && npm run build --silent)
  fi
fi

LOG="$CHECKOUT_ARTIFACTS/service.log"
XDG_CONFIG_HOME="$CONFIG_HOME" "$PY" -m xmpp_p2p_chat.connection_service \
  >>"$LOG" 2>&1 &
echo $! >>"$CHECKOUT_ARTIFACTS/pids.txt"

wait_for_port "$API_PORT" 30
wait_for_port "$PORT" 30