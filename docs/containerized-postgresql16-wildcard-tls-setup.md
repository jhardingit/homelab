# Containerized PostgreSQL 16 with Wildcard TLS Automation

* **Category:** Databases - TLS Automation - Containerization - Security Hardening
* **Tools Used:** Docker Compose, PostgreSQL 16 (Alpine), Caddy, Let's Encrypt (DNS-01), `dnsmasq`, Bash, `cron`, Tailscale, UFW, VS Code
* **Status:** Completed

## Objective
Deploy a lightweight, always-on relational database on a Raspberry Pi 5 (8GB, Ubuntu Desktop ARM64) to store historical monitoring and connection logs from self-hosted services, strictly isolated behind Tailscale with full client-verified TLS (`verify-full`) and automated wildcard certificate syncing.

## Architecture & Environment
* **Database Host:** Raspberry Pi 5 (8GB, Ubuntu Desktop ARM64) running native Docker Engine
* **Database Engine:** `postgres:16-alpine` (native `linux/arm64`, ~30–100 MB idle RAM)
* **Network Exposure:** Private only (bound to `<PI_TAILSCALE_IP>:5432` and protected by a `tailscale0`-only UFW rule; zero LAN or public internet exposure)
* **DNS & TLS:** Reuses existing Tailscale Split DNS (`dnsmasq` wildcard rule `address=/<MY_DOMAIN>/<PI_TAILSCALE_IP>`) and Caddy's automated Let's Encrypt wildcard certificate (`*.<MY_DOMAIN>`) via Cloudflare DNS-01

## Why PostgreSQL Over MSSQL?
Although Microsoft SQL Server (MSSQL) is common in enterprise environments, running the standard `mcr.microsoft.com/mssql/server` image on an ARM64 Raspberry Pi 5 requires `x86_64` emulation (high RAM/CPU overhead and unsupported). Microsoft retired Azure SQL Edge in September 2025. Native `postgres:16-alpine` runs cleanly on ARM64, leaves ample RAM headroom for other containers, and integrates directly with open-source monitoring stacks like Grafana.

## Implementation

### 1. Tailscale-Locked Deployment (`~/postgres/compose.yml`) [`compose.yml`](../projects/containerized-postgresql16-wildcard-tls-setup/compose.yml)
Database credentials (`POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB`) are stored in a restricted `.env` file (`chmod 600`). PostgreSQL mounts Caddy's wildcard certificate read-only and enables TLS on startup:

```yaml
services:
  postgres:
    image: postgres:16-alpine
    container_name: postgres
    restart: unless-stopped
    env_file:
      - .env
    environment:
      - TZ=America/Detroit
    volumes:
      - ./data:/var/lib/postgresql/data
      - ./certs:/certs:ro
    ports:
      - <PI_TAILSCALE_IP>:5432:5432
    command:
      - postgres
      - -c
      - ssl=on
      - -c
      - ssl_cert_file=/certs/server.crt
      - -c
      - ssl_key_file=/certs/server.key
```

Host firewall rule scoped strictly to Tailscale

### 2. Automated Wildcard Certificate Sync (`sync-postgres-cert.sh`) [`sync-postgres-cert.sh`](../projects/containerized-postgresql16-wildcard-tls-setup/compose.yml)
Because Caddy handles HTTP/HTTPS (ports `80`/`443`) and cannot reverse-proxy raw binary PostgreSQL TCP traffic on port `5432`, PostgreSQL consumes Caddy's Let's Encrypt wildcard `.crt` and `.key` files directly.

A root-owned script scheduled weekly via `sudo crontab -e` (`0 3 * * 0`) compares the active certificate against Caddy's Docker volume. If renewed, it copies both files, enforces the strict ownership/permissions required by PostgreSQL (`70:70`, `644` cert, `600` key), and hot-reloads Postgres without dropping active connections:

```bash
#!/usr/bin/env bash
set -euo pipefail

SRC_CRT="<CADDY_VOLUME_CERT_PATH>"
SRC_KEY="<CADDY_VOLUME_KEY_PATH>"
DEST_DIR="/home/<PI_USERNAME>/postgres/certs"
DEST_CRT="${DEST_DIR}/server.crt"
DEST_KEY="${DEST_DIR}/server.key"

# Exit quietly if cert hasn't changed
if [[ -f "$DEST_CRT" ]] && cmp -s "$SRC_CRT" "$DEST_CRT"; then
  exit 0
fi

cp "$SRC_CRT" "$DEST_CRT"
cp "$SRC_KEY" "$DEST_KEY"
chown 70:70 "$DEST_CRT" "$DEST_KEY"
chmod 644 "$DEST_CRT"
chmod 600 "$DEST_KEY"

# Reload PostgreSQL SSL config without dropping active connections
docker exec postgres psql -U <DB_USER> -d <DB_NAME> -c "SELECT pg_reload_conf();" >/dev/null
```

### 3. Client Connection (VS Code PostgreSQL Extension)
* **Server name:** `sql.<MY_DOMAIN>`
* **Port:** `5432`
* **SSL Mode:** `verify-full` *(no client key/cert or root CA files required—Let's Encrypt is globally trusted)*

## Challenges & Root Causes

### 1. Client SSL Rejection (`server does not support ssl connections`)
* **Root Cause:** The default `postgres:16-alpine` image ships with SSL disabled, while modern SQL clients default to requiring TLS.
* **Fix:** Enabled SSL inside PostgreSQL using Caddy's existing Let's Encrypt wildcard certificate and connected via `sql.<MY_DOMAIN>` with `sslmode=verify-full`.

### 2. PostgreSQL Strict Key Permissions on Startup
* **Root Cause:** PostgreSQL refuses to start with SSL enabled if `server.key` is readable by group/others or owned by the wrong UID.
* **Fix:** Copied the renewed cert/key into `~/postgres/certs/`, set ownership to `70:70` (the internal `postgres` UID/GID in Alpine), and applied `chmod 600` to `server.key`.

## Security Considerations & OpSec Notes
* **Interface Isolation:** Port `5432` is bound strictly to `<PI_TAILSCALE_IP>` and allowed only on `tailscale0` in UFW.
* **Defense-in-Depth Encryption:** Database traffic is double-encrypted—inside Tailscale's WireGuard tunnel and verified via Let's Encrypt TLS (`verify-full`).
* **Least-Privilege Secrets:** `.env` is `chmod 600`, `server.key` is `chmod 600` (`70:70`), and `sync-postgres-cert.sh` is `chmod 700` owned by `root`.
* **Sanitization:** Real Tailscale IPs, domains, database credentials, Docker volume paths, and usernames are omitted and replaced with placeholders.
