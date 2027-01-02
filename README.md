# Jake's Homelab Journey

Welcome to my homelab documentation repository! I use this repo and its linked GitHub Project board to track ongoing infrastructure builds, troubleshoot write-ups, and security hardening as I expand my hands-on skills alongside my Cybersecurity degree.

---

## About Me

I am an IT professional with several years of experience supporting manufacturing environments, currently returning to school to pursue a Bachelor's degree in Cybersecurity.

* **Education:** Cybersecurity Certificate (University of Michigan) | *In Progress:* B.S. in Cybersecurity (Southern New Hampshire University)
* **Background:** Started as a Robotics & PLC Integrator before transitioning into Plant IT Support.
* **Current Focus (IT/OT):** Supporting both enterprise office IT (Active Directory administration, endpoint imaging/deployment, helpdesk) and Operational Technology (working alongside Controls engineers on HMIs, dashboards, and SCADA systems).

Building and securing this homelab allows me to dive deeper into networking, containerization, monitoring, and defensive security beyond my day-to-day role.

---

## Current Architecture & Tech Stack

All services are strictly private—**no ports are exposed to the public internet**. All devices communicate over an encrypted mesh VPN.

* **Networking & Zero-Trust Access:** [Tailscale](https://tailscale.com/) (WireGuard mesh VPN connecting all lab nodes with Device Approval and Split DNS enabled)
* **Reverse Proxy, TLS & Internal DNS:** [Caddy](https://caddyserver.com/) (with Cloudflare DNS-01 wildcard certificate automation via Let's Encrypt) + ARM64 `dnsmasq` (`dockurr/dnsmasq`) serving private Split-Horizon DNS strictly over `tailscale0` (`80`, `443`, `53`)
* **Remote Access:** Self-hosted [RustDesk](https://rustdesk.com/) ID/Relay server (`hbbs`/`hbbr`) deployed via Docker Compose with custom port hardening (`<CUSTOM_DIRECT_IP_PORT>/tcp` for Direct IP access over `tailscale0`)
* **Containerization & Hosted Services:** Native Docker Engine & Portainer on ARM64, Obsidian (via `rclone` OneDrive mount), IT-Tools — all bound strictly to `<PI_TAILSCALE_IP>` (no `0.0.0.0` LAN exposure)
* **Hardware Inventory:**
  * **Raspberry Pi 5 (8GB RAM):** Ubuntu Desktop (ARM64) — Docker host & local server node
  * **Primary Workstation:** Windows 11 Pro desktop
  * **Mobile Nodes:** 2x laptops for remote schoolwork and lab administration

---

## Roadmap & Future Goals

- [x] Configure private Tailscale mesh VPN across all devices
- [x] Deploy self-hosted RustDesk relay/ID server on Raspberry Pi 5 via Docker Compose
- [x] Document firewall rules (UFW) and Direct IP port conflict resolution
- [x] Deploy reverse proxy (**Caddy**) with automated wildcard **Let's Encrypt** HTTPS (Cloudflare DNS-01) and private **Tailscale Split DNS** (`dnsmasq`)
- [ ] Stand up uptime and log monitoring (Uptime Kuma / Wazuh SIEM)
- [ ] Acquire higher-compute hardware to deploy **Proxmox VE** for isolated VM/security testing labs
