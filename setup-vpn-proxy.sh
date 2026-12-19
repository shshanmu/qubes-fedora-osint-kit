#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Qubes OS VPN ProxyVM Setup Script (Run inside sys-vpn-osint as root)
# ==============================================================================
# Configures persistent WireGuard / OpenVPN directories, hard nftables
# clearnet + IPv6 kill-switches, and forced tunnel DNS hijacking in /rw/config.
# ==============================================================================

if [ "$(id -u)" -ne 0 ]; then
    echo "[!] Error: Run this script with sudo inside sys-vpn-osint."
    exit 1
fi

# Default VPN DNS (10.64.0.1 = Mullvad standard | 100.64.0.7 = Mullvad ad/tracker block | 10.128.0.1 = AirVPN)
DEFAULT_VPN_DNS="${1:-10.64.0.1}"

echo "[1/4] Creating persistent VPN directories under /rw/config/vpn..."
mkdir -p /rw/config/vpn/wireguard /rw/config/vpn/openvpn
chmod 700 /rw/config/vpn /rw/config/vpn/wireguard /rw/config/vpn/openvpn

echo "[2/4] Writing /rw/config/qubes-firewall-user-script (Kill-Switch & DNS Enforcement)..."
cat << FW_EOF > /rw/config/qubes-firewall-user-script
#!/usr/bin/env bash
set -euo pipefail

VPN_DNS="${DEFAULT_VPN_DNS}"

# Use a dedicated high-priority nftables table so Qubes firewall reloads never duplicate rules
nft delete table ip qubes-vpn-killswitch 2>/dev/null || true
nft add table ip qubes-vpn-killswitch
nft add chain ip qubes-vpn-killswitch forward '{ type filter hook forward priority -10; policy accept; }'
nft add chain ip qubes-vpn-killswitch prerouting '{ type nat hook prerouting priority -100; policy accept; }'

# 1. CLEARNET LEAK PREVENTION: Drop any downstream VM traffic (vif*) attempting to exit eth0
nft add rule ip qubes-vpn-killswitch forward iifname "vif*" oifname "eth0" counter drop

# 2. MTU CLAMPING: Prevent TLS/HTTP stalls over WireGuard (wg*) or OpenVPN (tun*) tunnels
nft add rule ip qubes-vpn-killswitch forward oifname "wg*" tcp flags syn tcp option maxseg size set rt mtu
nft add rule ip qubes-vpn-killswitch forward oifname "tun*" tcp flags syn tcp option maxseg size set rt mtu

# 3. FORCED TUNNEL DNS: Redirect all downstream DNS queries (UDP/TCP 53) to VPN internal DNS
nft add rule ip qubes-vpn-killswitch prerouting iifname "vif*" udp dport 53 dnat to "\$VPN_DNS"
nft add rule ip qubes-vpn-killswitch prerouting iifname "vif*" tcp dport 53 dnat to "\$VPN_DNS"

# 4. IPV6 LEAK PREVENTION: Drop all forwarded IPv6 traffic from downstream VMs
nft delete table ip6 qubes-vpn-killswitch 2>/dev/null || true
nft add table ip6 qubes-vpn-killswitch
nft add chain ip6 qubes-vpn-killswitch forward '{ type filter hook forward priority -10; policy drop; }'
FW_EOF
chmod 0755 /rw/config/qubes-firewall-user-script

echo "[3/4] Writing /rw/config/rc.local (Automatic WireGuard / OpenVPN Boot Startup)..."
cat << 'RC_EOF' > /rw/config/rc.local
#!/usr/bin/env bash
set -euo pipefail

# Ensure kill-switch rules are active immediately at boot
/rw/config/qubes-firewall-user-script

# Start WireGuard if active.conf exists, otherwise fall back to OpenVPN active.ovpn
if [ -f /rw/config/vpn/wireguard/active.conf ]; then
    # Strip DNS= lines so wg-quick doesn't fail without resolvconf; DNS is enforced via nftables DNAT
    sed -i '/^DNS\s*=/d' /rw/config/vpn/wireguard/active.conf
    chmod 600 /rw/config/vpn/wireguard/active.conf
    wg-quick down /rw/config/vpn/wireguard/active.conf 2>/dev/null || true
    wg-quick up /rw/config/vpn/wireguard/active.conf
elif [ -f /rw/config/vpn/openvpn/active.ovpn ]; then
    chmod 600 /rw/config/vpn/openvpn/* 2>/dev/null || true
    pkill -f "openvpn --config" 2>/dev/null || true
    openvpn --config /rw/config/vpn/openvpn/active.ovpn --daemon --writepid /run/openvpn-osint.pid
else
    echo "[!] No active WireGuard (/rw/config/vpn/wireguard/active.conf) or OpenVPN (/rw/config/vpn/openvpn/active.ovpn) config found."
    echo "[!] Kill-switch remains active: downstream VMs have zero internet access until a tunnel is linked."
fi
RC_EOF
chmod 0755 /rw/config/rc.local

echo "[4/4] Applying kill-switch rules immediately..."
/rw/config/qubes-firewall-user-script

echo ""
echo "[+] VPN ProxyVM kill-switch configured (Forced DNS: ${DEFAULT_VPN_DNS})!"
echo "    To activate a WireGuard tunnel:"
echo "      1. Copy your provider .conf into /rw/config/vpn/wireguard/ (e.g., mullvad-ch.conf)"
echo "      2. ln -sf /rw/config/vpn/wireguard/mullvad-ch.conf /rw/config/vpn/wireguard/active.conf"
echo "      3. sudo /rw/config/rc.local"

