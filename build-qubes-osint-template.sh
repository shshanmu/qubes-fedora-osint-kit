#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Qubes OS Fedora 45 XFCE OSINT & VPN Template Master Build Script (tpl-osint)
# ==============================================================================
# Note on Qubes OS Filesystem Layout:
#   /usr and /opt reside on root.img (persistent & inherited by all AppVMs).
#   /usr/local symlinks to /rw/usrlocal (private to TemplateVM, 2G limit).
#   All custom binaries, wrappers, and browser assets install into /usr and /opt.
# ==============================================================================

# 1. Route all network traffic through the Qubes Template UpdateProxy
export http_proxy="http://127.0.0.1:8082"
export https_proxy="http://127.0.0.1:8082"
export HTTP_PROXY="http://127.0.0.1:8082"
export HTTPS_PROXY="http://127.0.0.1:8082"

# Put uv Python installations and Playwright browsers globally in /opt
export UV_PYTHON_INSTALL_DIR="/opt/uv-python"
export UV_PYTHON_DOWNLOADS="automatic"
export PLAYWRIGHT_BROWSERS_PATH="/opt/playwright-browsers"
OSINT_VENV="/opt/uv-tools/osint-venv"

# Assemble hostnames dynamically to prevent URL mangling
GH_HOST="github."
GH_HOST+="com"
BRAVE_HOST="brave-browser-rpm-release.s3.brave."
BRAVE_HOST+="com"

# Helper to fetch latest GitHub release asset URL without API rate limits
get_gh_asset() {
    local repo="$1"
    local regex="$2"
    local latest_url tag html href
    latest_url=$(curl -sIL -o /dev/null -w '%{url_effective}' "https://${GH_HOST}/${repo}/releases/latest")
    tag="${latest_url##*/}"
    html=$(curl -sL "https://${GH_HOST}/${repo}/releases/expanded_assets/${tag}")
    href=$(echo "$html" | grep -oE 'href="[^"]+"' | cut -d'"' -f2 | grep -iE "$regex" | head -n 1 || true)
    if [ -n "$href" ]; then
        if [[ "$href" == http* ]]; then
            echo "$href"
        else
            echo "https://${GH_HOST}${href}"
        fi
    fi
}

echo "============================================================"
echo "[1/8] Debloating XFCE & Masking Non-OSINT Background Services"
echo "============================================================"
dnf remove -y \
    libreoffice\* \
    parole pragha rhythmbox \
    xfburn cheese \
    claws-mail thunderbird\* \
    transmission\* pidgin || true

dnf autoremove -y

SYS_SERVICES=(
    "packagekit.service"
    "packagekit-offline-update.service"
    "cups.service"
    "cups.socket"
    "cups.path"
    "bluetooth.service"
    "ModemManager.service"
    "avahi-daemon.service"
    "avahi-daemon.socket"
    "abrtd.service"
    "abrt-oops.service"
    "abrt-xorg.service"
    "geoclue.service"
)
for svc in "${SYS_SERVICES[@]}"; do
    systemctl disable --now "$svc" 2>/dev/null || true
    systemctl mask "$svc" 2>/dev/null || true
done

echo "============================================================"
echo "[2/8] Enforcing OPSEC Timezone (UTC) & Firefox Hardening"
echo "============================================================"
# Normalize timezone to UTC to prevent JS Intl.DateTimeFormat() timezone leaks
ln -sf /usr/share/zoneinfo/UTC /etc/localtime

# Firefox Enterprise Policies (Disable Telemetry/Studies, Force uBlock Origin & SingleFile)
mkdir -p /etc/firefox/policies /etc/firefox/pref
cat << 'FF_POLICY' > /etc/firefox/policies/policies.json
{
  "policies": {
    "DisableTelemetry": true,
    "DisableFirefoxStudies": true,
    "DisablePocket": true,
    "DontCheckDefaultBrowser": true,
    "OfferToSaveLogins": false,
    "PasswordManagerEnabled": false,
    "DNSOverHTTPS": {
      "Enabled": false,
      "Locked": true
    },
    "ExtensionSettings": {
      "uBlock0@raymondhill.net": {
        "installation_mode": "force_installed",
        "install_url": "https://mozilla.org"
      },
      "{531906d3-e22f-4a6c-a102-8057b8844a63}": {
        "installation_mode": "force_installed",
        "install_url": "https://mozilla.org"
      }
    }
  }
}
FF_POLICY

# Lock WebRTC, Geolocation, & Battery API disabled to prevent fingerprinting/IP leaks
cat << 'FF_PREF' > /etc/firefox/pref/osint.js
lockPref("media.peerconnection.enabled", false);
lockPref("geo.enabled", false);
lockPref("dom.battery.enabled", false);
FF_PREF

echo "============================================================"
echo "[3/8] Configuring Brave Browser Repository & Installing DNF Packages"
echo "============================================================"
rpm --import "https://${BRAVE_HOST}/brave-core.asc" || true
cat << BRAVE_REPO > /etc/yum.repos.d/brave-browser.repo
[brave-browser]
name=Brave Browser
baseurl=https://${BRAVE_HOST}/x86_64/
enabled=1
gpgcheck=1
gpgkey=https://${BRAVE_HOST}/brave-core.asc
BRAVE_REPO

dnf upgrade -y
dnf install -y --skip-unavailable \
    git curl wget unzip jq uv cargo rust golang \
    gcc gcc-c++ make python3 python3-pip python3-devel \
    firefox brave-browser torbrowser-launcher tor torsocks \
    wireguard-tools openvpn NetworkManager-openvpn stunnel qrencode \
    nftables iproute iptables-nft dnscrypt-proxy \
    whois bind-utils nmap ripgrep \
    yt-dlp ffmpeg httrack tesseract tesseract-langpack-eng translate-shell \
    perl-Image-ExifTool mat2 sqlitebrowser \
    nss atk at-spi2-atk cups-libs libdrm libXcomposite libXdamage libXrandr mesa-libgbm pango alsa-lib

echo "============================================================"
echo "[4/8] Creating Isolated Python 3.12 OSINT Environment (/opt/uv-tools)"
echo "============================================================"
mkdir -p /opt/uv-tools "$PLAYWRIGHT_BROWSERS_PATH"
rm -rf "$OSINT_VENV"
uv python install 3.12
uv venv --python 3.12 "$OSINT_VENV"

PYPI_OSINT_PKGS=(
    "sherlock-project"
    "maigret"
    "holehe"
    "h8mail"
    "instaloader"
    "ghunt"
    "stweet"
    "onionsearch"
    "sublist3r"
    "shodan"
    "gallery-dl"
    "streamlink"
    "auto-archiver"
    "internetarchive"
    "playwright"
)

for pkg in "${PYPI_OSINT_PKGS[@]}"; do
    echo " -> Installing ${pkg}..."
    uv pip install --python "${OSINT_VENV}/bin/python" --upgrade "$pkg" || echo "[!] Warning: Failed to install ${pkg}"
done

# Install SpiderFoot from GitHub into /opt/spiderfoot
rm -rf /opt/spiderfoot
git clone --depth 1 "https://${GH_HOST}/smicallef/spiderfoot.git" /opt/spiderfoot
uv pip install --python "${OSINT_VENV}/bin/python" -r /opt/spiderfoot/requirements.txt || true
sed -i "1s|^#!.*|#!${OSINT_VENV}/bin/python|" /opt/spiderfoot/sf.py
chmod 0755 /opt/spiderfoot/sf.py
ln -sf /opt/spiderfoot/sf.py /usr/bin/sf.py

# Install Metagoofil from GitHub into /opt/metagoofil
rm -rf /opt/metagoofil
git clone --depth 1 "https://${GH_HOST}/opsdisk/metagoofil.git" /opt/metagoofil
uv pip install --python "${OSINT_VENV}/bin/python" -r /opt/metagoofil/requirements.txt || true
sed -i "1s|^#!.*|#!${OSINT_VENV}/bin/python|" /opt/metagoofil/metagoofil.py
chmod 0755 /opt/metagoofil/metagoofil.py
ln -sf /opt/metagoofil/metagoofil.py /usr/bin/metagoofil

# Install theHarvester from GitHub into /opt/theHarvester
rm -rf /opt/theHarvester
git clone --depth 1 "https://${GH_HOST}/laramies/theHarvester.git" /opt/theHarvester
uv pip install --python "${OSINT_VENV}/bin/python" -r /opt/theHarvester/requirements.txt || true
printf '#!/usr/bin/env bash\ncd /opt/theHarvester && exec /opt/uv-tools/osint-venv/bin/python /opt/theHarvester/theHarvester.py "$@"\n' > /usr/bin/theHarvester
chmod 0755 /usr/bin/theHarvester

# Install Photon from GitHub into /opt/photon
rm -rf /opt/photon
git clone --depth 1 "https://${GH_HOST}/s0md3v/Photon.git" /opt/photon
uv pip install --python "${OSINT_VENV}/bin/python" -r /opt/photon/requirements.txt || true
sed -i "1s|^#!.*|#!${OSINT_VENV}/bin/python|" /opt/photon/photon.py
chmod 0755 /opt/photon/photon.py
ln -sf /opt/photon/photon.py /usr/bin/photon

# Install headless Chromium into global /opt/playwright-browsers
TMPDIR=/var/tmp "${OSINT_VENV}/bin/playwright" install chromium

chmod -R a+rX /opt/uv-tools /opt/uv-python "$PLAYWRIGHT_BROWSERS_PATH" \
    /opt/spiderfoot /opt/metagoofil /opt/theHarvester /opt/photon

# Symlink all Python OSINT entrypoints into /usr/bin
OSINT_BINS=(
    "sherlock"
    "maigret"
    "holehe"
    "h8mail"
    "instaloader"
    "ghunt"
    "stweet"
    "onionsearch"
    "sublist3r"
    "shodan"
    "gallery-dl"
    "streamlink"
    "auto-archiver"
    "ia"
)

for bin in "${OSINT_BINS[@]}"; do
    if [ -f "${OSINT_VENV}/bin/${bin}" ]; then
        ln -sf "${OSINT_VENV}/bin/${bin}" "/usr/bin/${bin}"
    fi
done

printf '#!/usr/bin/env bash\nexport PLAYWRIGHT_BROWSERS_PATH="/opt/playwright-browsers"\nexec /opt/uv-tools/osint-venv/bin/playwright "$@"\n' > /usr/bin/playwright
chmod 0755 /usr/bin/playwright
grep -q "PLAYWRIGHT_BROWSERS_PATH" /etc/environment 2>/dev/null || echo 'PLAYWRIGHT_BROWSERS_PATH="/opt/playwright-browsers"' >> /etc/environment

echo "============================================================"
echo "[5/8] Installing Go OSINT Binaries into /usr/bin"
echo "============================================================"
export GOPATH="/var/tmp/go-build"
export GOMODCACHE="/var/tmp/go-mod"
export GOBIN="/usr/bin"
mkdir -p "$GOPATH" "$GOMODCACHE"

go install -v "${GH_HOST}/projectdiscovery/subfinder/v2/cmd/subfinder@latest" || echo "[!] Warning: subfinder build failed"
go install -v "${GH_HOST}/owasp-amass/amass/v4/...@master" || echo "[!] Warning: amass build failed"
go install -v "${GH_HOST}/sensepost/gowitness@latest" || echo "[!] Warning: gowitness build failed"

rm -rf "$GOPATH" "$GOMODCACHE"
echo "============================================================"
echo "[6/8] Installing PhoneInfoga & Monolith into /usr/bin"
echo "============================================================"
PI_URL=$(get_gh_asset "sundowndev/phoneinfoga" 'Linux_x86_64\.tar\.gz$')
if [ -n "$PI_URL" ]; then
    wget -q --show-progress "$PI_URL" -O /var/tmp/phoneinfoga.tar.gz
    tar -xzf /var/tmp/phoneinfoga.tar.gz -C /var/tmp/ phoneinfoga
    mv /var/tmp/phoneinfoga /usr/bin/phoneinfoga
    chmod 0755 /usr/bin/phoneinfoga
    rm -f /var/tmp/phoneinfoga.tar.gz
fi

MONO_URL=$(get_gh_asset "Y2Z/monolith" 'monolith.*linux.*x86_64')
if [ -n "$MONO_URL" ]; then
    wget -q --show-progress "$MONO_URL" -O /usr/bin/monolith
    chmod 0755 /usr/bin/monolith
fi
echo "============================================================"
echo "[7/8] Creating Default VPN Skeleton Directories"
echo "============================================================"
mkdir -p /etc/wireguard /etc/openvpn/client
echo "============================================================"
echo "[8/8] Finalizing Permissions, Desktop Database, & Flushing Disk"
echo "============================================================"
chown -R root:root /opt
update-desktop-database /usr/share/applications/ || true
dnf clean all
sync
echo "[+] Master OSINT & VPN Template (tpl-osint) build complete!"
