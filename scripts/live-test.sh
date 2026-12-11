#!/usr/bin/env bash
# Runs LiveMacTests against Remote Display running on this Mac: a pairing link comes from the hub.
set -euo pipefail
cd "$(dirname "$0")/.."
CONTROL="$HOME/Library/Application Support/RemoteDisplay/control.json"
[[ -f "$CONTROL" ]] || { echo "Open Remote Display first." >&2; exit 1; }
read -r PORT TOKEN < <(python3 -c 'import json,sys; c=json.load(open(sys.argv[1])); print(c["port"], c["token"])' "$CONTROL")
LINK=$(curl -fsS -X POST -H "Authorization: Bearer $TOKEN" "http://127.0.0.1:$PORT/v1/pair" | python3 -c 'import json,sys,base64; d=sys.stdin.read().encode(); print("remotedisplay://pair?d="+base64.urlsafe_b64encode(d).decode().rstrip("="))')
RD_PAIRING_URL="$LINK" swift test --filter LiveMacTests "$@"
