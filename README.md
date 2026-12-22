# qubes-fedora-osint-kit

A script stack to build, harden, audit, update, and network-isolate a Fedora-based OSINT and VPN Proxy environment on **Qubes OS**.

Instead of relying on heavy third-party OSINT distributions, this kit clones a standard `fedora-45-xfce` template and provisions a compartmentalized Qubes architecture with strict OPSEC hardening, an isolated Python 3.12 (`uv`) toolchain, Go/Git reconnaissance utilities, a `nftables` VPN kill-switch ProxyVM, a Tor-routed DisposableVM, and per-case persistent AppVMs.

---

## Architecture Overview

```text
                       ┌──────────────────────┐
                       │  tpl-osint (Black)   │  <── Hardened Fedora 45 XFCE TemplateVM
                       │  (Offline Template)  │      (/opt & /usr toolchains)
                       └──────────┬───────────┘
                                  │ inherits root.img
            ┌─────────────────────┼─────────────────────┐
            ▼                     ▼                     ▼
┌───────────────────────┐ ┌───────────────┐ ┌───────────────────────┐
│  dvm-osint (Purple)   │ │ sys-vpn-osint │ │ osint-case-* (Blue)   │
│  DisposableVM Template│ │ (Green Proxy) │ │ Persistent Case AppVM │
└───────────┬───────────┘ └───────┬───────┘ └───────────┬───────────┘
            │                     │                     │
            ▼                     │                     │
     [ sys-whonix ]               │◄──── NetVM ─────────┘
        (Tor Net)                 ▼
                          [ sys-firewall ]
                                  │
                                  ▼
                             [ sys-net ]
```

### Qubes Compartments

| Qube Name | Type | Label | NetVM | Purpose |
| :--- | :--- | :--- | :--- | :--- |
| **`tpl-osint`** | TemplateVM | Black | None | Master OSINT & VPN template (`30G` root / `10G` private). |
| **`sys-vpn-osint`** | ProxyVM | Green | `sys-firewall` | Isolated WireGuard / OpenVPN gateway with hard `nftables` clearnet & IPv6 kill-switches. |
| **`dvm-osint`** | DispVM Template | Purple | `sys-whonix` | Ephemeral Tor-routed DisposableVM for high-risk triage and link opening. |
| **`osint-case-*`** | AppVM | Blue | `sys-vpn-osint` | Persistent investigation qubes (`40G` default private storage, `dvm-osint` default DispVM). |

---

## Repository Scripts

| Script | Target Qube | Privilege | Description |
| :--- | :--- | :--- | :--- |
| **`deploy-osint-dom0.sh`** | `dom0` | User | Orchestrates template cloning, volume sizing, build RAM scaling, DispVM creation, VPN ProxyVM setup, and new case AppVM provisioning. |
| **`build-qubes-osint-template.sh`** | `tpl-osint` | `root` | Debloats XFCE, masks telemetry/hardware services, enforces UTC & Firefox hardening, and installs all DNF, Python (`uv`), Go, and Git OSINT tools into `/opt` and `/usr`. |
| **`setup-vpn-proxy.sh`** | `sys-vpn-osint` | `root` | Configures persistent `/rw/config/vpn/` directories, `nftables` clearnet/IPv6 kill-switches, MTU clamping, forced VPN DNS DNAT, and automatic boot connection via `rc.local`. |
| **`audit-osint-inventory.sh`** | `tpl-osint` | `root` / User | Verifies OPSEC controls, checks installed tools and versions, and outputs a Markdown report (`osint-template-inventory.md`). |
| **`update-osint-template.sh`** | `tpl-osint` | `root` | Updates DNF packages, `uv` Python packages, Playwright Chromium, Git repos, Go binaries, and GitHub release binaries via the Qubes UpdateProxy (`127.0.0.1:8082`). |

---

## Prerequisites

* **Qubes OS** (R4.1 or R4.2+)
* Base **`fedora-45-xfce`** TemplateVM installed in `dom0`:
  ```bash
  sudo qubes-dom0-update qubes-template-fedora-45-xfce
  ```
* **`sys-whonix`** (optional, used as the default `netvm` for `dvm-osint`)
* At least **35–40 GB** of free pool space for `tpl-osint` (`30G` root + `10G` private) plus storage for your case AppVMs
* WireGuard (`.conf`) or OpenVPN (`.ovpn`) configuration files from your VPN provider

---

## Step-by-Step Deployment

### 1. Clone the Repository in a Working Qube
Download the scripts in a disposable or management qube (never connect `dom0` to the internet):
```bash
git clone https://github.com
cd qubes-fedora-osint-kit
chmod +x *.sh
```

> **Security Reminder:** Inspect all scripts before copying `deploy-osint-dom0.sh` into `dom0`.

Copy `deploy-osint-dom0.sh` to `dom0` (from a `dom0` terminal):
```bash
qvm-run --pass-io <source-qube> 'cat /path/to/qubes-fedora-osint-kit/deploy-osint-dom0.sh' > ~/deploy-osint-dom0.sh
chmod +x ~/deploy-osint-dom0.sh
```

---

### 2. Prepare the Master Template (`dom0`)
Clone `fedora-45-xfce` into `tpl-osint`, expand volumes (`30G` root / `10G` private), temporarily allocate `12288 MB` max memory for compilation/builds, and boot the template:
```bash
./deploy-osint-dom0.sh --prepare
```

---

### 3. Build & Audit `tpl-osint` (`tpl-osint`)
Copy `build-qubes-osint-template.sh` and `audit-osint-inventory.sh` into `tpl-osint` (`qvm-copy`), then open a terminal in `tpl-osint`:
```bash
cd ~/QubesIncoming/<source-qube>
sudo ./build-qubes-osint-template.sh
```

Once the build completes, run the inventory and OPSEC audit and copy the generated report out for your records:
```bash
sudo ./audit-osint-inventory.sh
qvm-copy osint-template-inventory.md
sudo poweroff
```

---

### 4. Finalize Template & Create Tor DispVM (`dom0`)
Reset `tpl-osint` memory limits (`2048 MB` / `4096 MB`), sync application menus, and build the purple Tor-routed `dvm-osint` DisposableVM template:
```bash
./deploy-osint-dom0.sh --finalize
```

---

### 5. Set Up the Isolated VPN ProxyVM (`dom0` & `sys-vpn-osint`)
Create and boot `sys-vpn-osint` from `dom0`:
```bash
./deploy-osint-dom0.sh --setup-vpn
```

Copy `setup-vpn-proxy.sh` into `sys-vpn-osint`, then run it inside `sys-vpn-osint` (optionally pass your VPN provider's internal DNS IP; defaults to `10.64.0.1` for Mullvad):
```bash
cd ~/QubesIncoming/<source-qube>
sudo ./setup-vpn-proxy.sh 10.64.0.1
```

#### Activate WireGuard or OpenVPN in `sys-vpn-osint`
* **For WireGuard:**
  ```bash
  sudo cp your-provider.conf /rw/config/vpn/wireguard/
  sudo ln -sf /rw/config/vpn/wireguard/your-provider.conf /rw/config/vpn/wireguard/active.conf
  sudo /rw/config/rc.local
  ```
* **For OpenVPN:**
  ```bash
  sudo cp your-provider.ovpn /rw/config/vpn/openvpn/
  sudo ln -sf /rw/config/vpn/openvpn/your-provider.ovpn /rw/config/vpn/openvpn/active.ovpn
  sudo /rw/config/rc.local
  ```

> **Fail-Closed Design:** `setup-vpn-proxy.sh` installs a high-priority `nftables` table (`qubes-vpn-killswitch`) that drops all forwarded `vif* -> eth0` clearnet packets, drops all IPv6 forwarding, clamps TCP MSS to tunnel MTU, and redirects all downstream UDP/TCP port 53 traffic to your VPN DNS. Downstream VMs have zero internet access unless a tunnel (`wg*` or `tun*`) is active.

---

### 6. Create Persistent Investigation Case AppVMs (`dom0`)
Spin up isolated, blue-labeled Case AppVMs routed exclusively through `sys-vpn-osint` and using `dvm-osint` as their default DisposableVM:
```bash
./deploy-osint-dom0.sh --new-case osint-case-01 40
```
*(The second argument sets the private volume size in GB and defaults to `40` if omitted.)*

---

## Included Software & OPSEC Controls

### OPSEC & System Hardening
* **UTC Timezone Normalization:** Symlinks `/etc/localtime` to `UTC` to prevent `Intl.DateTimeFormat()` timezone leaks.
* **Service Minimization:** Removes LibreOffice, Thunderbird, Pidgin, Transmission, and media players; masks `packagekit`, `cups`, `bluetooth`, `ModemManager`, `avahi-daemon`, `abrtd`, and `geoclue`.
* **Hardened Firefox Enterprise Policies:** Disables telemetry, Pocket, studies, DoH, WebRTC (`media.peerconnection.enabled = false`), Geolocation (`geo.enabled = false`), and Battery API (`dom.battery.enabled = false`); force-installs **uBlock Origin** and **SingleFile**.
* **Qubes Filesystem Compliance:** Installs all custom Python environments (`/opt/uv-tools/osint-venv`), Playwright browsers (`/opt/playwright-browsers`), Git repositories (`/opt/*`), and binaries (`/usr/bin/*`) onto `root.img` so every AppVM and DispVM inherits them cleanly without hitting the 2 GB `/rw/usrlocal` limit.

### Installed Tooling

| Category | Tools |
| :--- | :--- |
| **Browsers & Dark Web** | Firefox (hardened), Brave Browser, Tor Browser Launcher, `tor`, `torsocks` |
| **VPN & Network Recon** | `wireguard-tools`, `openvpn`, `stunnel`, `nftables`, `dnscrypt-proxy`, `nmap`, `whois`, `dig` (`bind-utils`) |
| **Identity & Social OSINT** | `sherlock`, `maigret`, `holehe`, `theHarvester`, `h8mail`, `phoneinfoga`, `instaloader`, `ghunt`, `stweet`, `onionsearch` |
| **Domain & Attack Surface** | `subfinder`, `amass`, `sublist3r`, `spiderfoot` (`sf.py`), `photon`, `shodan`, `metagoofil` |
| **Capture, Archiving & Forensics** | `playwright` (Chromium), `gowitness`, `monolith`, `httrack`, `yt-dlp`, `gallery-dl`, `streamlink`, `internetarchive` (`ia`), `auto-archiver`, `ffmpeg`, `tesseract`, `exiftool`, `mat2`, `sqlitebrowser` |

---

## Maintenance & Updates

To update system packages, Python tools, Go binaries, Git repositories, and GitHub release assets inside `tpl-osint`:

1. Start `tpl-osint` and copy `update-osint-template.sh` into it (if not already stored inside the template).
2. Run the update script and audit the result:
   ```bash
      sudo ./update-osint-template.sh
      sudo ./audit-osint-inventory.sh
      sudo poweroff
   ```
3. Restart sys-vpn-osint, dvm-osint, and any running Case AppVMs so they inherit the updated root.img.
