# Centralized RustDesk Connection Alerting via Discord Webhooks

* **Date:** 2027-01-01
* **Category:** Security Monitoring - Automation - Containerization
* **Tools Used:** Docker Compose, RustDesk (`hbbs`/`hbbr`), Bash, Python 3, `systemd`, Discord Webhooks, Tailscale
* **Status:** Completed

## Associated Files
* **Docker Compose:** [`compose.yml`](../projects/rustdesk-discord-alerts/compose.yml)  Configures `hbbs` and `hbbr` with `ALWAYS_USE_RELAY=Y` and explicit Tailscale relay advertisement (`-r`).
* **Alert Script:** [`rustdesk-alert.sh`](../projects/rustdesk-discord-alerts/rustdesk-alert.sh) Watches live `hbbr` logs, filters strictly for `"got paired"`, `"relay request"`, and `"closed"`, and sends color-coded Discord embeds via Python JSON escaping.
* **Systemd Service:** [`rustdesk-alert.service`](../projects/rustdesk-discord-alerts/rustdesk-alert.service) Runs the watcher persistently on boot with `SupplementaryGroups=docker`.

## Objective
Replace per-device Windows RDP Event Viewer alerting with a centralized, **$0** real-time monitoring solution for a self-hosted RustDesk stack. The goal is to receive clean, color-coded Discord notifications (🟡 Relay Requested, 🟢 Connected, 🔴 Disconnected) whenever any device in the private Tailscale mesh connects to or disconnects from another endpoint.

## Architecture & Environment
* **Central Monitoring Host:** Raspberry Pi 5 (8GB, Ubuntu Desktop ARM64) running Docker Engine and hosting `hbbs` and `hbbr`
* **Monitored Clients:** Windows 11 Pro desktop, two laptops, and the Raspberry Pi 5
* **Network Exposure:** Private only (Tailscale mesh VPN; zero public ports forwarded)

## Challenges & Root Causes

### 1. Docker Socket Permission Denied in `systemd`
Running the script as a non-root `systemd` service repeatedly sent `permission denied while trying to connect to the docker API at unix:///var/run/docker.sock` to Discord.
* **Root Cause:** The non-interactive `systemd` service lacked Docker socket group access, and the word `connect` in Docker's error message matched the initial broad `grep` filter.
* **Fix:** Added `SupplementaryGroups=docker` to [`rustdesk-alert.service`](../projects/rustdesk-discord-alerts/rustdesk-alert.service) and tightened the `grep` pattern to match only RustDesk session events.

### 2. Missing Alerts on Device-to-Device Connections
Alerts fired when connecting to the Raspberry Pi, but stayed silent when connecting between other endpoints (e.g., laptop → desktop).
* **Root Cause:** RustDesk attempts direct peer-to-peer (P2P) connections first. Because all devices share a fast Tailscale mesh, connections bypassed `hbbr` entirely.
* **Fix:** Added `ALWAYS_USE_RELAY=Y` and `-r <PI_TAILSCALE_IP>:<RELAY_PORT>` to `hbbs` in [`compose.yml`](../projects/rustdesk-discord-alerts/compose.yml), forcing all 9-digit ID connections through `hbbr` so one watcher catches every session.

### 3. Noisy Logs & JSON Escaping
Raw `hbbr` logs included excessive non-connection chatter and special characters (like quotes or backslashes) that could break raw `curl` JSON strings and cause Discord to silently drop alerts.
* **Fix:** Narrowed filtering strictly to `"got paired"`, `"relay request"`, and `"closed"`, and used Python's `json.dumps` in [`rustdesk-alert.sh`](../projects/rustdesk-discord-alerts/rustdesk-alert.sh) to safely escape and build color-coded Discord embeds.

## Individual Associated Files

### `projects/rustdesk-alerts/compose.yml`
```yaml
services:
  hbbs:
    container_name: hbbs
    image: rustdesk/rustdesk-server:latest
    command: hbbs -r <PI_TAILSCALE_IP>:<RELAY_PORT>
    environment:
      - ALWAYS_USE_RELAY=Y
    volumes:
      - ./data:/root
    network_mode: "host"
    depends_on:
      - hbbr
    restart: unless-stopped

  hbbr:
    container_name: hbbr
    image: rustdesk/rustdesk-server:latest
    command: hbbr
    volumes:
      - ./data:/root
    network_mode: "host"
    restart: unless-stopped
```

### `projects/rustdesk-alerts/rustdesk-alert.sh`
```bash
#!/usr/bin/env bash
WEBHOOK_URL="<DISCORD_WEBHOOK_URL>"

send_alert() {
  local raw_msg="$1"
  local timestamp title color

  timestamp=$(date "+%Y-%m-%d %H:%M:%S")

  # Assign a readable label and Discord embed color based on the log line
  if echo "$raw_msg" | grep -qi "got paired"; then
    title="🟢 RustDesk Connected"
    color=3066993      # Green
  elif echo "$raw_msg" | grep -qi "closed"; then
    title="🔴 RustDesk Disconnected"
    color=15158332     # Red
  elif echo "$raw_msg" | grep -qi "relay request"; then
    title="🟡 RustDesk Relay Requested"
    color=16776960     # Yellow
  else
    return 0
  fi

  # Safely build the Discord Embed JSON payload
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

# Watch live relay logs from hbbr
docker logs -f --since 0s hbbr 2>&1 | while IFS= read -r line; do
  if echo "$line" | grep -qiE "got paired|relay request|closed"; then
    send_alert "$line"
  fi
done
```

### `projects/rustdesk-alerts/rustdesk-alert.service`
```ini
[Unit]
Description=RustDesk Relay Connection Discord Alert Watcher
After=docker.service network-online.target
Requires=docker.service

[Service]
Type=simple
User=<PI_USERNAME>
SupplementaryGroups=docker
ExecStart=/home/<PI_USERNAME>/scripts/rustdesk-alert.sh
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
```

## Security Considerations & OpSec Notes
* **Least-Privilege Secret Protection:** The script and parent directory are locked down to owner-only permissions (`chmod 700`) so other local users cannot read the Discord webhook URL.
* **Zero Extra Agent Footprint:** Uses `curl` over outbound HTTPS—no Discord client or heavy agent installed on any endpoint.
* **Sanitization:** Real Tailscale IPs, Discord webhook URLs, usernames, custom ports, and RustDesk public keys (`id_ed25519.pub`) are intentionally replaced with placeholders across all linked files.

## Lessons Learned
* **Centralized vs. Endpoint Logging:** Moving from per-host Windows Task Scheduler scripts to a single container-log watcher on the relay server drastically simplifies maintenance.
* **Visibility Trade-offs:** Forcing relay mode (`ALWAYS_USE_RELAY=Y`) adds minimal latency overhead on a Tailscale mesh in exchange for complete connection visibility and auditability.
