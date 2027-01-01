# Self-Hosted RustDesk: Port Collision, Relay Loopback & Wayland Fix

* **Category:** Containerization - Linux Networking - Remote Access - Desktop Hardening
* **Tools Used:** Docker Compose, RustDesk (`hbbs`/`hbbr`), Tailscale, UFW, `ss`, LightDM, XFCE
* **Status:** Completed

## Objective
Deploy a self-hosted RustDesk ID and relay server on a Raspberry Pi 5 (8GB, Ubuntu ARM64) inside Docker, accessible exclusively over a private Tailscale mesh network with zero public internet exposure and prompt-free unattended access.

---

## Problem 1: Direct IP Port Collision on the Host
After deploying the RustDesk server (`hbbs`/`hbbr`) using Docker's `network_mode: "host"`, incoming **Direct IP** connections to the Raspberry Pi's RustDesk desktop client failed.

* **Root Cause:** Running `ss -tulpn` revealed that the `hbbs` Docker container had already bound to the default web-client port, which collided with the exact same default port the RustDesk desktop client attempts to use for Direct IP access.
* **Resolution:**
  1. Reconfigured the Raspberry Pi's RustDesk desktop client to listen on a separate, unused custom TCP port (`<CUSTOM_DIRECT_IP_PORT>`) for Direct IP access.
  2. Added an explicit UFW rule restricting inbound traffic on `<CUSTOM_DIRECT_IP_PORT>` strictly to the `tailscale0` virtual interface.
  3. Removed the unused default web-client port rule from UFW to maintain a minimal attack surface.
  4. Connected from client machines using `<PI_TAILSCALE_IP>:<CUSTOM_DIRECT_IP_PORT>`.

---

## Problem 2: One-Way ID / Relay Connection Failure
Connections using the 9-digit RustDesk ID worked from the Raspberry Pi to the Windows desktop, but failed from the Windows desktop to the Raspberry Pi.

* **Root Cause:** Because the RustDesk desktop client on the Pi was pointing to `localhost` for its ID Server, `hbbs` registered the Pi with a non-routable loopback address instead of its private VPN address.
* **Resolution:** Updated the Pi's RustDesk client configuration to point to `<PI_TAILSCALE_IP>` instead of `localhost`, allowing `hbbs` and `hbbr` to pass a valid, Tailscale-routable address to connecting clients.

---

## Problem 3: Repeated Screen-Sharing Prompts (Wayland / GDM3)
Every incoming RustDesk session to the Raspberry Pi prompted for manual screen-sharing approval on the host, even when the "Remember this selection" option was checked and/or no monitor was attached.

* **Root Cause:** Ubuntu Desktop defaulted to **Wayland** via GDM3, whose security portal forces interactive screen-capture approval on every session. Even after installing XFCE and updating `/etc/gdm3/custom.conf` (`WaylandEnable=false`), the system still fell back to Wayland, triggering `xfce4-notifyd` protocol errors (`wlr-layer-shell`).
* **Resolution:**
  1. Installed **XFCE** (`xfce4`) and set it as the default session.
  2. Switched the default display manager from **GDM3** to **LightDM** (`sudo dpkg-reconfigure lightdm`) to reliably launch an **X11 (`x11`)** session on boot.
  3. Verified the active session via `echo $XDG_SESSION_TYPE` (returning `x11`), eliminating both the notification daemon error and the RustDesk screen-sharing prompt while freeing up RAM for Docker containers.

---

## Security Hardening & OpSec Notes
* **Interface Isolation & Minimal Ports:** All firewall rules are bound strictly to `tailscale0`, and unused rules (such as the default web-client port) have been removed, nothing is exposed to the local LAN or public internet.
* **Key & Password Controls:** Enforced strong, unique permanent passwords on all endpoints and enabled Tailscale **Device Approval**.
* **Sanitization:** Real Tailscale IPs, custom port numbers, and the `id_ed25519.pub` key have been intentionally omitted from this public report.
