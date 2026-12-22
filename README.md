# Qubes OSINT & VPN Template (`tpl-osint`)

Build, deploy, update, and verify a hardened **Fedora 45 XFCE** OSINT workstation, VPN kill-switch gateway, and Tor disposable sandbox on **Qubes OS**.

This stack combines identity, domain, social, dark-web, and media archiving tools with hardened browsers and strict `nftables` network isolation. Everything installs globally under `/opt` and `/usr/bin` so every downstream AppVM and DisposableVM inherits the full toolkit cleanly.

## Prerequisites & Requirements

1. **Base Template Installed:**
   - Ensure `fedora-45-gnome` or `fedora-45-xfce` (configured as `BASE_TPL="fedora-45-xfce"` in `deploy-osint-dom0.sh`) is present in `dom0`. Install it via `sudo qubes-dom0-update qubes-template-fedora-45-xfce` if missing.
2. **Template Disk Space:**
   - The full browser, Python 3.12 (`uv`), Playwright Chromium, and Go toolchain requires **30G** of root volume space (`10G` private). `deploy-osint-dom0.sh --prepare` resizes both volumes automatically.
3. **Working UpdateProxy:**
   - Ensure your Qubes UpdateProxy (`sys-firewall` or `sys-whonix`) is reachable inside TemplateVMs at `http://127.0.0.1:8082`.
4. **Tor & VPN Dependencies:**
   - Have `sys-whonix` available for the Tor DisposableVM (`dvm-osint`) and a WireGuard (`.conf`) or OpenVPN (`.ovpn`) config ready for `sys-vpn-osint`.
## Repository Contents

- `deploy-osint-dom0.sh` — `dom0` orchestrator that clones `fedora-45-xfce` into `tpl-osint` (`--prepare`), configures RAM, app menus, and `dvm-osint` (`--finalize`), creates `sys-vpn-osint` (`--setup-vpn`), and provisions blue persistent Case AppVMs (`--new-case`).
- `build-qubes-osint-template.sh` — Master provisioning script run inside `tpl-osint` to debloat XFCE, enforce OPSEC settings, and install DNF, `uv` Python 3.12, Go, and Git OSINT tools.
- `setup-vpn-proxy.sh` — ProxyVM script run inside `sys-vpn-osint` to configure `/rw/config/vpn/` directories, hard `nftables` clearnet/IPv6 kill-switches, forced tunnel DNS DNAT, and automatic startup via `rc.local`.
- `update-osint-template.sh` — Maintenance script run inside `tpl-osint` to upgrade DNF packages, `uv` tools, Playwright Chromium, Git repos, Go binaries, and GitHub release assets via the Qubes UpdateProxy.
- `audit-osint-inventory.sh` — Verification script that audits OPSEC controls, checks tool availability/versions, and generates `osint-template-inventory.md`.

## Qubes Compartmentalization Overview

- **`tpl-osint` (Black TemplateVM):** Offline master template (`2048 MB` / `4096 MB` production RAM) storing all tools in `/opt` and `/usr/bin`.
- **`sys-vpn-osint` (Green ProxyVM):** NetVM (`400 MB` / `800 MB` RAM) connected to `sys-firewall` that enforces `nftables` kill-switches and routes downstream traffic exclusively through WireGuard or OpenVPN.
- **`dvm-osint` (Purple DispVM Template):** Tor-routed DisposableVM (`2048 MB` / `6144 MB` RAM, `netvm = sys-whonix`) for ephemeral link triage and high-risk browsing.
- **`osint-case-*` (Blue AppVMs):** Persistent investigation qubes (`40G` default private storage, `2048 MB` / `6144 MB` RAM) routed through `sys-vpn-osint` with `dvm-osint` set as their default DisposableVM.

