#!/usr/bin/env bash
WEBHOOK_URL="<DISCORD_WEBHOOK_URL>"

send_alert() {
  local raw_msg="$1"
  local timestamp title color

  timestamp=$(date "+%Y-%m-%d %H:%M:%S")

  if echo "$raw_msg" | grep -qi "got paired"; then
    title="🟢 RustDesk Connected"
    color=3066993
  elif echo "$raw_msg" | grep -qi "closed"; then
    title="🔴 RustDesk Disconnected"
    color=15158332
  elif echo "$raw_msg" | grep -qi "relay request"; then
    title="🟡 RustDesk Relay Requested"
    color=16776960
  else
    return 0
  fi

  payload=$(python3 -c '
import json, sys
title, color, ts, raw = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
print(json.dumps({
    "username": "RustDesk Watchdog",
    "embeds": [{
        "title": title,
        "color": color,
        "fields": [
            {"name": "Time", "value": ts, "inline": True},
            {"name": "Raw Log", "value": f"```{raw}```", "inline": False}
        ]
    }]
}))
' "$title" "$color" "$timestamp" "$raw_msg")

  curl -s -o /dev/null -H "Content-Type: application/json" \
    -X POST \
    -d "$payload" \
    "$WEBHOOK_URL"
}

docker logs -f --since 0s hbbr 2>&1 | while IFS= read -r line; do
  if echo "$line" | grep -qiE "got paired|relay request|closed"; then
    send_alert "$line"
  fi
done
