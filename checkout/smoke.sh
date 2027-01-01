#!/usr/bin/env bash
set -euo pipefail

: "${PORT:?}"
: "${API_PORT:?}"
: "${CHECKOUT_ARTIFACTS:?}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [[ -x "$ROOT/.venv/bin/python" ]]; then
  PY="$ROOT/.venv/bin/python"
else
  PY=python3
fi

curl -fsS "http://127.0.0.1:${PORT}/" | grep -qiE 'Serverless XMPP|<!DOCTYPE html>|<html'

"$PY" - "$API_PORT" <<'PY'
import asyncio
import json
import sys

import websockets


async def main(api_port: int) -> None:
    uri = f"ws://127.0.0.1:{api_port}/rpc"
    async with websockets.connect(uri) as ws:
        await ws.send(
            json.dumps(
                {"jsonrpc": "2.0", "id": "1", "method": "addressbook.status", "params": {}}
            )
        )
        raw = await asyncio.wait_for(ws.recv(), timeout=10)
        msg = json.loads(raw)
        if "error" in msg:
            raise SystemExit(msg["error"])
        result = msg.get("result") or {}
        if "content_hash" not in result and "contact_count" not in result:
            raise SystemExit(f"unexpected addressbook.status: {result!r}")


asyncio.run(main(int(sys.argv[1])))
PY

cd "$ROOT"
"$PY" -m pytest tests/ -q --tb=no