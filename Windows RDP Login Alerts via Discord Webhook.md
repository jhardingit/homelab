# Automated Windows RDP Login Alerts via Discord Webhook

* **Category:** Security Monitoring - Host Auditing - Automation
* **Tools Used:** Windows Event Viewer, Task Scheduler, PowerShell, Discord Webhooks
* **Status:** Completed

## Objective
Because live packet-level Network Flow Logs require a paid Tailscale tier, I built a **$0 host-level alerting mechanism** on my Windows 11 Pro desktop to send real-time push notifications whenever an RDP session connects or reconnects over Tailscale. I created this before discovering RustDesk. I want to set something similar up for that, now that I am using that in place of RDP.

## How It Works
1. **Event Source:** Monitors the Windows Event Log `Microsoft-Windows-TerminalServices-LocalSessionManager/Operational` for:
   * **Event ID 21:** Session logon succeeded
2. **Trigger Mechanism:** A custom **Windows Task Scheduler** task (`Run whether user is logged on or not`, highest privileges) triggers automatically whenever Event ID 21 fires.
3. **Alert Delivery:** Executes a hidden PowerShell script that extracts the username, source IP (Tailscale address), and timestamp, and posts a formatted alert to a private Discord channel via webhook.

## Security Hardening
Because anyone who obtains a Discord webhook URL can post to the target channel, the script directory is locked down using Windows NTFS permissions:
* Restricted read/execute access strictly to `SYSTEM`, `Administrators`, and the primary user account.
* Webhook URLs, script file paths, and live Tailscale IPs are intentionally excluded from this repository.

## Future Enhancement
Plan to migrate host event ingestion to a centralized open-source SIEM (**Wazuh**) once higher-compute Proxmox hardware is added to the lab.
