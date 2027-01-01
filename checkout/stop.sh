#!/usr/bin/env bash
set -euo pipefail

ART="${CHECKOUT_ARTIFACTS:-}"
PIDS_FILE="${ART:+$ART/pids.txt}"

if [[ -z "$PIDS_FILE" ]] || [[ ! -f "$PIDS_FILE" ]]; then
  exit 0
fi

while read -r pid; do
  [[ -n "$pid" ]] || continue
  if kill -0 "$pid" 2>/dev/null; then
    kill "$pid" 2>/dev/null || true
    pkill -P "$pid" 2>/dev/null || true
  fi
done <"$PIDS_FILE"

sleep 0.5

while read -r pid; do
  [[ -n "$pid" ]] || continue
  kill -9 "$pid" 2>/dev/null || true
  pkill -9 -P "$pid" 2>/dev/null || true
done <"$PIDS_FILE" || true