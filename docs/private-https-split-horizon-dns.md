# Private HTTPS & Split-Horizon DNS (Caddy + Cloudflare + Tailscale)

* **Category:** Reverse Proxy - DNS - TLS Automation - Zero-Trust Networking
* **Tools Used:** Caddy (Cloudflare DNS-01 module), `dnsmasq` (ARM64), Docker Compose, Tailscale Split DNS, UFW, Cloudflare DNS
* **Status:** Completed

## Objective
Provide valid, browser-trusted HTTPS subdomains (`https://<service>.<DOMAIN>`) for all self-hosted Docker services on a Raspberry Pi 5 (8GB, Ubuntu ARM64) without exposing any ports to the public internet, creating public DNS records, or modifying the home router's DHCP/DNS settings (ensuring zero disruption to other household devices).

---

## Architecture Overview

1. **Zero-Exposure Wildcard TLS (Caddy + Cloudflare DNS-01):**
   * The domain is registered at a third-party registrar (GoDaddy) with nameservers delegated to **Cloudflare** (Free plan) solely for API-based DNS-01 validation.
   * All default/parking public `A`, `AAAA`, and `CNAME` records were deleted from Cloudflare. Only a protective `_dmarc` TXT record remains.
   * Caddy uses a scoped Cloudflare API token (`Zone:DNS:Edit`, `Zone:Zone:Read`) to obtain and auto-renew a single **wildcard certificate (`*.<DOMAIN>`)**. Using a wildcard prevents individual internal subdomain names from appearing in public Certificate Transparency (CT) logs (`crt.sh`).
2. **Local Split-Horizon DNS (`dnsmasq` + Tailscale Split DNS):**
   * A lightweight ARM64 `dnsmasq` container (`dockurr/dnsmasq:latest`) binds strictly to `<PI_TAILSCALE_IP>:53` (UDP/TCP) and resolves `*.<DOMAIN>` to `<PI_TAILSCALE_IP>`.
   * **Tailscale Split DNS** routes only queries matching `<DOMAIN>` from authenticated tailnet devices to `<PI_TAILSCALE_IP>`, leaving the home router and other LAN devices (e.g., gaming consoles, phones without Tailscale) completely untouched.
3. **Strict Interface & Container Binding:**
   * All bridged Docker containers (Caddy, `dnsmasq`, Obsidian, Portainer, IT-Tools) are bound explicitly to `<PI_TAILSCALE_IP>` rather than `0.0.0.0` or `[::]` so Docker's `iptables` rules do not bypass UFW on the local LAN.
   * UFW inbound rules for ports `80/tcp`, `443/tcp`, `53/tcp`, and `53/udp` are restricted strictly to the `tailscale0` virtual interface.

---

## Key Issues Resolved During Deployment

### 1. ARM64 Image Platform Mismatch (`dnsmasq`)
* **Symptom:** `docker compose up -d` warned that `jpillora/dnsmasq:latest` (`linux/amd64`) did not match the Raspberry Pi 5 host platform (`linux/arm64`).
* **Resolution:** Replaced the image with the multi-arch `dockurr/dnsmasq:latest` image supporting `linux/arm64` natively.

### 2. Leftover Public DNS Records & Container Port Bindings
* **Symptom:** Initial public DNS checks returned leftover GoDaddy proxy IPs (`A` and `CNAME` records imported by Cloudflare), and `docker ps` revealed `portainer` and `it-tools` were bound to `0.0.0.0` rather than `<PI_TAILSCALE_IP>`.
* **Resolution:**
  1. Deleted the imported `A` and `CNAME` records in Cloudflare while keeping the `_dmarc` TXT record for anti-spoofing.
  2. Reconfigured `it-tools` (via Portainer) and recreated `portainer` (preserving `portainer_data`) to bind strictly to `<PI_TAILSCALE_IP>`.
  3. Updated Caddy's `reverse_proxy` upstream targets from `localhost` to `<PI_TAILSCALE_IP>` so the containerized proxy could reach host-mapped services cleanly.

---

## Verification & OpSec Validation
* **Public DNS Leak Check:** Querying `1.1.1.1` directly via `dig @1.1.1.1 <DOMAIN> A +short` and for each subdomain returned empty output (`NXDOMAIN`).
* **Certificate Transparency:** Checked `crt.sh` to confirm only the wildcard (`*.<DOMAIN>`) was logged, keeping internal service names private.
* **LAN & Off-Tailnet Isolation:** Verified `docker ps --format "table {{.Names}}\t{{.Ports}}"` shows zero `0.0.0.0` bindings on bridged services and confirmed URLs fail to resolve over cellular data with Tailscale disconnected.
* **Sanitization:** Real domain names, Cloudflare API tokens, Tailscale IPs, and custom host ports have been replaced with placeholders (`<DOMAIN>`, `<PI_TAILSCALE_IP>`, `<CLOUDFLARE_API_TOKEN>`).

---

## Associated Configuration Files

### 1. `projects/private-https-+-split-horizon-dns/compose.yml` [`compose.yml`](../projects/private-https-+-split-horizon-dns/compose.yml)
```yaml
services:
  caddy:
    image: caddybuilds/caddy-cloudflare:latest
    container_name: caddy
    restart: unless-stopped
    env_file: .env
    ports:
      - "<PI_TAILSCALE_IP>:80:80"
      - "<PI_TAILSCALE_IP>:443:443"
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile:ro
      - caddy_data:/data
      - caddy_config:/config

  dnsmasq:
    image: dockurr/dnsmasq:latest
    container_name: dnsmasq
    restart: unless-stopped
    ports:
      - "<PI_TAILSCALE_IP>:53:53/udp"
      - "<PI_TAILSCALE_IP>:53:53/tcp"
    volumes:
      - ./dnsmasq.conf:/etc/dnsmasq.conf:ro

volumes:
  caddy_data:
  caddy_config:
```

### 2. `projects/private-https-+-split-horizon-dns/Caddyfile` [`Caddyfile`](../projects/private-https-+-split-horizon-dns/Caddyfile.txt) 
```caddyfile
*.{$DOMAIN} {
    tls {
        dns cloudflare {env.CLOUDFLARE_API_TOKEN}
    }

    @portainer host portainer.{$DOMAIN}
    handle @portainer {
        reverse_proxy https://<PI_TAILSCALE_IP>:<PORT> {
            transport http {
                tls_insecure_skip_verify
            }
        }
    }

    @obsidian host obsidian.{$DOMAIN}
    handle @obsidian {
        reverse_proxy https://<PI_TAILSCALE_IP>:<PORT> {
            transport http {
                tls_insecure_skip_verify
            }
        }
    }

    @ittools host ittools.{$DOMAIN}
    handle @ittools {
        reverse_proxy http://<PI_TAILSCALE_IP>:<PORT>
    }
}
```

### 3. `projects/private-https-+-split-horizon-dns/dnsmasq.conf` [`dnsmasq.conf`](../projects/private-https-+-split-horizon-dns/dnsmasq.conf) 
```ini
address=/<DOMAIN>/<PI_TAILSCALE_IP>
```

### 4. `projects/private-https-+-split-horizon-dns/.env.example` * 
*(file intentionally left out of version control and locked with `chmod 600`.)*
```env
CLOUDFLARE_API_TOKEN=<CLOUDFLARE_API_TOKEN>
DOMAIN=<DOMAIN>
```
