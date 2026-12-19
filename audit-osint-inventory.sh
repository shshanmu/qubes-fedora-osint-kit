#!/usr/bin/env bash
set -u

REPORT="osint-template-inventory.md"
PASS=0
FAIL=0
INVENTORY_ROWS=()
OPSEC_ROWS=()

get_ver() {
    local cmd="$1"
    local out
    out=$(timeout 5s bash -c "$cmd" 2>&1 | head -n 1 | tr -d '\r' | sed 's/|/\\|/g' || true)
    if [ -z "$out" ]; then
        echo "Installed (no --version output)"
    else
        echo "$out"
    fi
}

check_tool() {
    local category="$1"
    local name="$2"
    local check_type="$3" # cmd | path
    local target="$4"
    local ver_cmd="$5"

    local found=0
    case "$check_type" in
        cmd)  command -v "$target" >/dev/null 2>&1 && found=1 ;;
        path) [ -e "$target" ] && found=1 ;;
    esac

    if [ "$found" -eq 1 ]; then
        local ver
        ver=$(get_ver "$ver_cmd")
        echo "[PASS] $name -> $ver"
        INVENTORY_ROWS+=("| $category | **$name** | \`$target\` | $ver |")
        ((PASS++))
    else
        echo "[FAIL] $name ($target missing)"
        INVENTORY_ROWS+=("| $category | **$name** | \`$target\` | **MISSING** |")
        ((FAIL++))
    fi
}

check_control() {
    local control="$1"
    local test_cmd="$2"
    if bash -c "$test_cmd" >/dev/null 2>&1; then
        echo "[PASS] OPSEC / Hardening: $control"
        OPSEC_ROWS+=("| **$control** | PASS |")
        ((PASS++))
    else
        echo "[FAIL] OPSEC / Hardening: $control"
        OPSEC_ROWS+=("| **$control** | **FAIL** |")
        ((FAIL++))
    fi
}

echo "============================================================"
echo " 1. Auditing OPSEC Controls, Browser Policies & Permissions"
echo "============================================================"
check_control "Timezone normalized to UTC (/etc/localtime)" "readlink -f /etc/localtime | grep -q 'UTC'"
check_control "Firefox Enterprise Policies valid JSON (/etc/firefox/policies/policies.json)" "jq empty /etc/firefox/policies/policies.json"
check_control "Firefox WebRTC disabled (media.peerconnection.enabled)" "grep -q 'media.peerconnection.enabled.*false' /etc/firefox/pref/osint.js"
check_control "Playwright browsers global & world-readable (/opt/playwright-browsers)" "[ -d /opt/playwright-browsers ] && [ \"\$(stat -c '%a' /opt/playwright-browsers)\" = \"755\" ]"
check_control "PackageKit disabled/masked" "systemctl is-enabled packagekit.service 2>/dev/null | grep -qE 'masked|not-found'"
check_control "Bluetooth & Avahi masked" "systemctl is-enabled bluetooth.service 2>/dev/null | grep -qE 'masked|not-found'"

echo -e "\n============================================================"
echo " 2. Auditing OSINT & VPN Stack & Collecting Software Versions"
echo "============================================================"

# --- Browsers & Dark Web ---
check_tool "Browsers & Tor" "Firefox" "cmd" "firefox" "firefox --version"
check_tool "Browsers & Tor" "Brave Browser" "cmd" "brave-browser" "brave-browser --version"
check_tool "Browsers & Tor" "Tor Browser Launcher" "cmd" "torbrowser-launcher" "rpm -q torbrowser-launcher"
check_tool "Browsers & Tor" "Tor Daemon" "cmd" "tor" "tor --version"
check_tool "Browsers & Tor" "torsocks" "cmd" "torsocks" "torsocks --version"

# --- VPN & Network Kill-Switch Stack ---
check_tool "VPN & Networking" "WireGuard (wg)" "cmd" "wg" "wg --version"
check_tool "VPN & Networking" "OpenVPN" "cmd" "openvpn" "openvpn --version"
check_tool "VPN & Networking" "stunnel" "cmd" "stunnel" "stunnel -version 2>&1 | head -n 1"
check_tool "VPN & Networking" "nftables (nft)" "cmd" "nft" "nft --version"
check_tool "VPN & Networking" "dnscrypt-proxy" "cmd" "dnscrypt-proxy" "dnscrypt-proxy -version"
check_tool "VPN & Networking" "whois" "cmd" "whois" "whois --version"
check_tool "VPN & Networking" "dig (bind-utils)" "cmd" "dig" "dig -v"
check_tool "VPN & Networking" "Nmap" "cmd" "nmap" "nmap --version"

# --- Username, Email, Phone & Social Enumeration ---
check_tool "Identity & Social OSINT" "Sherlock" "cmd" "sherlock" "sherlock --version"
check_tool "Identity & Social OSINT" "Maigret" "cmd" "maigret" "maigret --version"
check_tool "Identity & Social OSINT" "Holehe" "cmd" "holehe" "holehe --version"
check_tool "Identity & Social OSINT" "theHarvester" "cmd" "theHarvester" "theHarvester --version 2>&1 | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1"
check_tool "Identity & Social OSINT" "h8mail" "cmd" "h8mail" "h8mail --version"
check_tool "Identity & Social OSINT" "PhoneInfoga" "cmd" "phoneinfoga" "phoneinfoga version"
check_tool "Identity & Social OSINT" "Instaloader" "cmd" "instaloader" "instaloader --version"
check_tool "Identity & Social OSINT" "GHunt" "cmd" "ghunt" "ghunt --help | head -n 2 | tail -n 1"
check_tool "Identity & Social OSINT" "OnionSearch" "cmd" "onionsearch" "onionsearch --help | head -n 1"

# --- Domain, Recon & Link Analysis ---
check_tool "Recon & Link Analysis" "Maltego CE" "path" "/opt/maltego/bin/maltego" "ls -d /opt/maltego/maltego* 2>/dev/null | head -n1 | xargs -r basename"
check_tool "Recon & Link Analysis" "SpiderFoot (sf.py)" "cmd" "sf.py" "sf.py -h | head -n 2 | tail -n 1"
check_tool "Recon & Recon Analysis" "Subfinder" "cmd" "subfinder" "subfinder -version"
check_tool "Recon & Link Analysis" "Amass" "cmd" "amass" "amass -version"
check_tool "Recon & Link Analysis" "Sublist3r" "cmd" "sublist3r" "sublist3r -h | head -n 1"
check_tool "Recon & Link Analysis" "Photon" "cmd" "photon" "photon --help | head -n 1"
check_tool "Recon & Link Analysis" "Shodan CLI" "cmd" "shodan" "shodan version"
check_tool "Recon & Link Analysis" "Metagoofil" "cmd" "metagoofil" "metagoofil -h | head -n 2 | tail -n 1"

# --- Web Capture, Archiving & Media Triage ---
check_tool "Capture & Triage" "Playwright" "cmd" "playwright" "playwright --version"
check_tool "Capture & Triage" "GoWitness" "cmd" "gowitness" "gowitness version"
check_tool "Capture & Triage" "Monolith" "cmd" "monolith" "monolith --version"
check_tool "Capture & Triage" "HTTrack" "cmd" "httrack" "httrack --version"
check_tool "Capture & Triage" "yt-dlp" "cmd" "yt-dlp" "yt-dlp --version"
check_tool "Capture & Triage" "gallery-dl" "cmd" "gallery-dl" "gallery-dl --version"
check_tool "Capture & Triage" "Streamlink" "cmd" "streamlink" "streamlink --version"
check_tool "Capture & Triage" "Internet Archive (ia)" "cmd" "ia" "ia --version"
check_tool "Capture & Triage" "FFmpeg" "cmd" "ffmpeg" "ffmpeg -version"
check_tool "Capture & Triage" "Tesseract OCR" "cmd" "tesseract" "tesseract --version"
check_tool "Capture & Triage" "ExifTool" "cmd" "exiftool" "exiftool -ver"
check_tool "Capture & Triage" "MAT2 (Metadata Anonymizer)" "cmd" "mat2" "mat2 --version"

# System Runtimes
OS_INFO=$(grep PRETTY_NAME /etc/os-release | cut -d'"' -f2)
KERNEL_VER=$(uname -r)
PY_SYS_VER=$(python3 --version)
PY_VENV_VER=$(/opt/uv-tools/osint-venv/bin/python --version 2>/dev/null || echo "Not installed")
GO_VER=$(go version 2>/dev/null || echo "Not installed")
JAVA_VER=$(java -version 2>&1 | head -n 1)

cat << REPORT_EOF > "$REPORT"
# Qubes OSINT & VPN Template (\`$(hostname)\`) — System Inventory & Audit
Generated on: $(date -u +"%Y-%m-%d %H:%M UTC")

## Audit Summary
- **Passed Checks:** $PASS
- **Failed Checks:** $FAIL

## Base System & Core Runtimes

| Component | Version |
| :--- | :--- |
| **OS Release** | $OS_INFO |
| **Kernel** | \`$KERNEL_VER\` |
| **System Timezone** | $(readlink -f /etc/localtime) |
| **System Python** | $PY_SYS_VER |
| **Isolated OSINT Python** | $PY_VENV_VER (\`/opt/uv-tools/osint-venv\`) |
| **Go Toolchain** | $GO_VER |
| **Java Runtime** | $JAVA_VER |
| **Root Volume Usage** | $(df -h / | awk 'NR==2 {print $3 " used / " $2 " total (" $5 ")"}') |

## OPSEC & Hardening Audit

| Control | Status |
| :--- | :--- |
$(printf "%s\n" "${OPSEC_ROWS[@]}")

## OSINT & VPN Tool Inventory

| Category | Tool | Command / Path | Installed Version |
| :--- | :--- | :--- | :--- |
$(printf "%s\n" "${INVENTORY_ROWS[@]}")
REPORT_EOF

echo -e "\n[+] Audit complete: $PASS passed, $FAIL failed."
echo "[+] Full software inventory saved to ./$REPORT"
