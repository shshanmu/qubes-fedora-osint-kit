#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Qubes OS dom0 Deployment Helper for OSINT Template, VPN Proxy, & Case AppVMs
# ==============================================================================
# Usage:
#   ./deploy-osint-dom0.sh --prepare
#   ./deploy-osint-dom0.sh --finalize
#   ./deploy-osint-dom0.sh --setup-vpn
#   ./deploy-osint-dom0.sh --new-case <case-name> [private-gb]
# ==============================================================================

BASE_TPL="fedora-45-xfce"
OSINT_TPL="tpl-osint"
OSINT_DVM="dvm-osint"
VPN_VM="sys-vpn-osint"
TOR_VM="sys-whonix"
NET_VM="sys-firewall"

ROOT_SIZE="30G"
TPL_PRIVATE_SIZE="10G"
DEFAULT_CASE_PRIVATE_GB="40"

if [ "$(hostname)" != "dom0" ]; then
    echo "[!] Error: This script must be executed in dom0."
    exit 1
fi

usage() {
    echo "Usage:"
    echo "  $0 --prepare                         Clone ${BASE_TPL} -> ${OSINT_TPL}, extend storage, & size /tmp"
    echo "  $0 --finalize                        Reset RAM, sync appmenus, & build Tor DispVM (${OSINT_DVM})"
    echo "  $0 --setup-vpn                       Create WireGuard/OpenVPN ProxyVM (${VPN_VM})"
    echo "  $0 --new-case <case-name> [size-gb]  Create VPN-routed blue Case AppVM (default: ${DEFAULT_CASE_PRIVATE_GB}G)"
    exit 1
}

[ $# -lt 1 ] && usage

case "$1" in
    --prepare)
        [ $# -ne 1 ] && usage

        echo "[1/3] Checking base template '${BASE_TPL}'..."
        if ! qvm-check "$BASE_TPL" >/dev/null 2>&1; then
            echo "[!] Base template '${BASE_TPL}' not found."
            echo "    Install it first with: sudo qubes-dom0-update qubes-template-${BASE_TPL}"
            exit 1
        fi

        if qvm-check "$OSINT_TPL" >/dev/null 2>&1; then
            echo "[!] Template '${OSINT_TPL}' already exists. Remove or rename it first."
            exit 1
        fi

        echo "[2/3] Cloning '${BASE_TPL}' -> '${OSINT_TPL}' & configuring volumes (${ROOT_SIZE} root / ${TPL_PRIVATE_SIZE} private)..."
        qvm-clone "$BASE_TPL" "$OSINT_TPL"
        qvm-volume extend "${OSINT_TPL}:root" "$ROOT_SIZE"
        qvm-volume extend "${OSINT_TPL}:private" "$TPL_PRIVATE_SIZE"
        qvm-prefs "$OSINT_TPL" label black

        # Temporarily expand RAM to 12288 MB (~6 GB /tmp tmpfs) for smooth builds
        qvm-prefs "$OSINT_TPL" memory 2048
        qvm-prefs "$OSINT_TPL" maxmem 12288

        echo "[3/3] Starting '${OSINT_TPL}'..."
        qvm-start "$OSINT_TPL"

        echo ""
        echo "[+] Preparation complete!"
        echo "    Next steps:"
        echo "    1. Copy 'build-qubes-osint-template.sh' & 'audit-osint-inventory.sh' into '${OSINT_TPL}'"
        echo "    2. Inside '${OSINT_TPL}', run: sudo ./build-qubes-osint-template.sh"
        echo "    3. Verify with: sudo ./audit-osint-inventory.sh && qvm-copy osint-template-inventory.md"
        echo "    4. Shut down '${OSINT_TPL}' (sudo poweroff)"
        echo "    5. Run '$0 --finalize' and '$0 --setup-vpn' in dom0"
        ;;

    --finalize)
        [ $# -ne 1 ] && usage

        echo "[1/4] Verifying '${OSINT_TPL}' is shut down..."
        if qvm-check --running "$OSINT_TPL" >/dev/null 2>&1; then
            echo "[*] Shutting down '${OSINT_TPL}'..."
            qvm-shutdown --wait "$OSINT_TPL"
        fi

        echo "[2/4] Resetting '${OSINT_TPL}' template RAM to production sizing (2048 MB / 4096 MB)..."
        qvm-prefs "$OSINT_TPL" memory 2048
        qvm-prefs "$OSINT_TPL" maxmem 4096

        echo "[3/4] Syncing Qubes Application Menus for '${OSINT_TPL}'..."
        qvm-sync-appmenus "$OSINT_TPL"

        echo "[4/4] Creating purple Tor-routed DisposableVM template '${OSINT_DVM}'..."
        if qvm-check "$OSINT_DVM" >/dev/null 2>&1; then
            echo "[!] '${OSINT_DVM}' already exists; updating preferences..."
        else
            qvm-create --template "$OSINT_TPL" --label purple --class AppVM "$OSINT_DVM"
        fi

        qvm-prefs "$OSINT_DVM" template_for_dispvms True
        if qvm-check "$TOR_VM" >/dev/null 2>&1; then
            qvm-prefs "$OSINT_DVM" netvm "$TOR_VM"
        else
            echo "[!] Warning: '${TOR_VM}' not found; leaving netvm unset on '${OSINT_DVM}'."
        fi
        qvm-prefs "$OSINT_DVM" memory 2048
        qvm-prefs "$OSINT_DVM" maxmem 6144
        qvm-features "$OSINT_DVM" appmenus-dispvm 1

        qvm-appmenus --set-whitelist - "$OSINT_DVM" << 'MENUS_EOF' || true
xfce4-terminal.desktop
firefox.desktop
torbrowser.desktop
brave-browser.desktop
maltego.desktop
Thunar.desktop
MENUS_EOF

        echo ""
        echo "[+] Finalization complete! '${OSINT_DVM}' is ready for ephemeral Tor triage."
        ;;

    --setup-vpn)
        [ $# -ne 1 ] && usage

        if ! qvm-check "$OSINT_TPL" >/dev/null 2>&1; then
            echo "[!] Template '${OSINT_TPL}' does not exist. Run --prepare and build it first."
            exit 1
        fi

        echo "[1/2] Creating isolated VPN ProxyVM '${VPN_VM}'..."
        if qvm-check "$VPN_VM" >/dev/null 2>&1; then
            echo "[!] '${VPN_VM}' already exists; updating preferences..."
        else
            qvm-create --template "$OSINT_TPL" --label green --class AppVM "$VPN_VM"
        fi

        qvm-prefs "$VPN_VM" provides_network True
        qvm-prefs "$VPN_VM" netvm "$NET_VM"
        qvm-prefs "$VPN_VM" memory 400
        qvm-prefs "$VPN_VM" maxmem 800

        echo "[2/2] Starting '${VPN_VM}'..."
        qvm-start "$VPN_VM" || true

        echo ""
        echo "[+] VPN ProxyVM '${VPN_VM}' is ready!"
        echo "    Next steps:"
        echo "    1. Copy 'setup-vpn-proxy.sh' into '${VPN_VM}' and run: sudo ./setup-vpn-proxy.sh"
        echo "    2. Place your WireGuard (.conf) or OpenVPN (.ovpn) config in /rw/config/vpn/ and symlink active.conf / active.ovpn"
        echo "    3. Restart '${VPN_VM}' and create a case qube with: $0 --new-case osint-case-01 40"
        ;;

    --new-case)
        [ $# -lt 2 ] || [ $# -gt 3 ] && usage
        CASE_NAME="$2"
        PRIVATE_GB="${3:-$DEFAULT_CASE_PRIVATE_GB}"

        if ! [[ "$PRIVATE_GB" =~ ^[0-9]+$ ]] || [ "$PRIVATE_GB" -lt 10 ]; then
            echo "[!] Error: Private volume size must be an integer >= 10 (in GB)."
            exit 1
        fi

        if ! qvm-check "$OSINT_TPL" >/dev/null 2>&1; then
            echo "[!] Template '${OSINT_TPL}' does not exist. Run --prepare and build it first."
            exit 1
        fi

        if qvm-check "$CASE_NAME" >/dev/null 2>&1; then
            echo "[!] Case AppVM '${CASE_NAME}' already exists."
            exit 1
        fi

        echo "[1/4] Creating blue persistent OSINT Case AppVM '${CASE_NAME}'..."
        qvm-create --template "$OSINT_TPL" --label blue --class AppVM "$CASE_NAME"

        echo "[2/4] Routing '${CASE_NAME}' exclusively through '${VPN_VM}'..."
        if qvm-check "$VPN_VM" >/dev/null 2>&1; then
            qvm-prefs "$CASE_NAME" netvm "$VPN_VM"
        else
            echo "[!] Warning: '${VPN_VM}' not found; setting netvm to empty (offline) for safety."
            qvm-prefs "$CASE_NAME" netvm ""
        fi

        if qvm-check "$OSINT_DVM" >/dev/null 2>&1; then
            qvm-prefs "$CASE_NAME" default_dispvm "$OSINT_DVM"
        fi

        echo "[3/4] Configuring memory (2048 MB / 6144 MB)..."
        qvm-prefs "$CASE_NAME" memory 2048
        qvm-prefs "$CASE_NAME" maxmem 6144

        echo "[4/4] Expanding '${CASE_NAME}:private' volume to ${PRIVATE_GB}G..."
        qvm-volume extend "${CASE_NAME}:private" "${PRIVATE_GB}G"

        echo ""
        echo "[+] Case AppVM '${CASE_NAME}' is ready!"
        ;;

    *)
        usage
        ;;
esac
