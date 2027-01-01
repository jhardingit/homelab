# Self-Hosted Obsidian with OneDrive Backend (`rclone` + `systemd`)

* **Date:** 2027-01-01
* **Category:** Containerization / Cloud Storage Integration / Linux Administration / Security Hardening
* **Tools Used:** Docker Compose, `linuxserver/obsidian` (ARM64), `rclone`, FUSE3, `systemd`, Tailscale, UFW
* **Status:** Completed

## Associated Files (Recommended Repo Layout)
* **Docker Compose:** [`compose.yml`](../projects/obsidian/compose.yml) — Deploys Obsidian with Tailscale-only port binding and `:rslave` bind-mount propagation.
* **Rclone Mount Unit:** [`rclone-onedrive.service`](../projects/obsidian/rclone-onedrive.service) — Mounts the remote OneDrive vault folder on boot with VFS write caching and disk-space caps.
* **Obsidian Boot Unit:** [`obsidian-compose.service`](../projects/obsidian/obsidian-compose.service) — Ensures Docker Compose starts Obsidian only after `rclone-onedrive.service` completes mounting.

## Objective
Deploy a browser-accessible, **$0** self-hosted **Obsidian** instance on a **Raspberry Pi 5 (8GB, Ubuntu Desktop ARM64)** while keeping Markdown vaults stored on **Microsoft OneDrive** (preserving storage space on the Pi and avoiding manual vault migrations). All access is restricted strictly to a private **Tailscale** mesh VPN with zero public internet exposure.

---

## Architecture & Environment
* **Host:** Raspberry Pi 5 (8GB RAM, Ubuntu Desktop ARM64) running Docker Engine
* **Container Image:** `lscr.io/linuxserver/obsidian:latest` (native `linux/arm64` support)
* **Storage Backend:** Microsoft OneDrive mounted locally via `rclone` + FUSE3
* **Network Exposure:** Private only — bound directly to `<PI_TAILSCALE_IP>:3001:3001` with UFW restricting port `3001/tcp` strictly to `tailscale0`

---

## Configuration Summary

### 1. Rclone OneDrive Mount (`rclone-onedrive.service`)
To avoid hitting storage limits on the Pi 5 and ensure safe file writes/renames for Obsidian, the remote vault directory is mounted with `--vfs-cache-mode writes` and capped at `1G` / `24h`:

```ini
[Unit]
Description=Rclone Mount for OneDrive Obsidian Vaults
Wants=network-online.target
After=network-online.target

[Service]
Type=notify
User=<PI_USERNAME>
Group=<PI_USERNAME>
ExecStart=/usr/bin/rclone mount \
  --config=/home/<PI_USERNAME>/.config/rclone/rclone.conf \
  --vfs-cache-mode writes \
  --vfs-cache-max-size 1G \
  --vfs-cache-max-age 24h \
  --allow-other \
  --dir-cache-time 5m \
  onedrive:<REMOTE_VAULT_PATH> /home/<PI_USERNAME>/onedrive-vaults
ExecStop=/bin/fusermount3 -uz /home/<PI_USERNAME>/onedrive-vaults
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
```

### 2. Docker Compose (`compose.yml`)
Automatic Docker restarts are disabled (`restart: "no"`) so `systemd` controls startup order after a reboot, preventing Obsidian from launching against an empty mount point:

```yaml
services:
  obsidian:
    image: lscr.io/linuxserver/obsidian:latest
    container_name: obsidian
    environment:
      - PUID=1000
      - PGID=1000
      - TZ=<TIMEZONE>
    volumes:
      - ./config:/config
      - /home/<PI_USERNAME>/onedrive-vaults:/vaults:rslave
    ports:
      - <PI_TAILSCALE_IP>:3001:3001
    shm_size: "1gb"
    restart: "no"
```

### 3. Boot-Order Wrapper (`obsidian-compose.service`)
Using `RequiresMountsFor=` guarantees the container only starts once the FUSE mount is active:

```ini
[Unit]
Description=Obsidian Docker Compose Stack (Waits for OneDrive Rclone Mount)
Requires=docker.service rclone-onedrive.service
After=docker.service rclone-onedrive.service network-online.target
RequiresMountsFor=/home/<PI_USERNAME>/onedrive-vaults

[Service]
Type=oneshot
RemainAfterExit=yes
User=<PI_USERNAME>
Group=docker
WorkingDirectory=/home/<PI_USERNAME>/obsidian
ExecStart=/usr/bin/docker compose up -d
ExecStop=/usr/bin/docker compose down

[Install]
WantedBy=multi-user.target
```

---

## Challenges & Root Causes

### 1. Opaque `--daemon` Errors in `rclone mount`
Initial attempts to run `rclone mount --daemon` failed with `daemon exited with error code 1`, hiding the actual cause.
* **Fix:** Dropped `--daemon` and added `-vv` in the foreground to surface exact `fusermount3` errors, then handed background process management over to `systemd` (`Type=notify`).

### 2. Mountpoint Ownership & `root` Config Fallback
Foreground testing revealed that `/home/<PI_USERNAME>/onedrive-vaults` was owned by `root`, and running under a root context caused `rclone` to look for `/root/.config/rclone/rclone.conf`.
* **Fix:** Restored user ownership with `chown -R <PI_USERNAME>:<PI_USERNAME>` and explicitly passed `--config=/home/<PI_USERNAME>/.config/rclone/rclone.conf` inside the `systemd` unit.

### 3. `/etc/fuse.conf` Parsing Error
Using `--allow-other` (required so Docker can read the FUSE mount) initially failed with `unknown parameter in /etc/fuse.conf at line 3`.
* **Root Cause:** The explanatory comment line mentioning `user_allow_other` at the top of `/etc/fuse.conf` was accidentally uncommented instead of the actual directive line at the bottom of the file.
* **Fix:** Re-commented line 3 and uncommented the standalone `user_allow_other` directive.

### 4. Race Condition on Reboot
If Docker auto-started the Obsidian container before `rclone-onedrive.service` finished mounting OneDrive, Obsidian would see an empty `/vaults` directory.
* **Fix:** Set `restart: "no"` in `compose.yml`, used `:rslave` bind-mount propagation, and created `obsidian-compose.service` with `After=rclone-onedrive.service` and `RequiresMountsFor=`.

---

## Security Considerations & OpSec Notes
* **Tailscale-Only Exposure:** Because the `linuxserver/obsidian` web client includes a container terminal with passwordless `sudo`, port `3001` is bound exclusively to `<PI_TAILSCALE_IP>` and allowed in UFW only on `tailscale0`.
* **Least-Privilege Storage Access:** Only the specific OneDrive vaults subfolder (`<REMOTE_VAULT_PATH>`) is mounted rather than the entire OneDrive root.
* **Cache Bounds:** `--vfs-cache-max-size 1G` and `--vfs-cache-max-age 24h` prevent unbounded local cache growth on the Pi 5.
* **Sanitization:** Real usernames, Tailscale IPs, timezones, and OneDrive folder paths have been replaced with placeholders (`<PI_USERNAME>`, `<PI_TAILSCALE_IP>`, `<TIMEZONE>`, `<REMOTE_VAULT_PATH>`).