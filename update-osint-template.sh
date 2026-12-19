#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Qubes OS OSINT & VPN Template (tpl-osint) Update Script
# ==============================================================================

# 1. Route all network traffic through the Qubes Template UpdateProxy
export http_proxy="http://127.0.0.1:8082"
export https_proxy="http://127.0.0.1:8082"
export HTTP_PROXY="http://127.0.0.1:8082"
export HTTPS_PROXY="http://127.0.0.1:8082"

export UV_PYTHON_INSTALL_DIR="/opt/uv-python"
export UV_PYTHON_DOWNLOADS="automatic"
export PLAYWRIGHT_BROWSERS_PATH="/opt/playwright-browsers"
OSINT_VENV="/opt/uv-tools/osint-venv"

# Assemble hostnames dynamically to prevent URL mangling
GH_HOST="github."
GH_HOST+="com"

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
echo "[1/6] Updating Fedora DNF Packages (Browsers, Tor, WireGuard, OpenVPN)"
echo "============================================================"
dnf upgrade -y --refresh

echo "============================================================"
echo "[2/6] Updating Isolated Python 3.12 OSINT Packages & Playwright"
echo "============================================================"
if [ -d "$OSINT_VENV" ]; then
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
        echo " -> Upgrading ${pkg}..."
        uv pip install --python "${OSINT_VENV}/bin/python" --upgrade "$pkg" || echo "[!] Warning: Failed to upgrade ${pkg}"
    done

    TMPDIR=/var/tmp "${OSINT_VENV}/bin/playwright" install chromium
    chmod -R a+rX /opt/uv-tools /opt/uv-python "$PLAYWRIGHT_BROWSERS_PATH"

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
        [ -f "${OSINT_VENV}/bin/${bin}" ] && ln -sf "${OSINT_VENV}/bin/${bin}" "/usr/bin/${bin}"
    done
fi

echo "============================================================"
echo "[3/6] Updating Git-Based OSINT Tools (SpiderFoot, Metagoofil, theHarvester, Photon)"
echo "============================================================"
for repo_dir in /opt/spiderfoot /opt/metagoofil /opt/theHarvester /opt/photon; do
    if [ -d "${repo_dir}/.git" ]; then
        echo " -> Pulling latest changes in ${repo_dir}..."
        cd "$repo_dir"
        git pull --ff-only || true
        if [ -f "${repo_dir}/requirements.txt" ]; then
            uv pip install --python "${OSINT_VENV}/bin/python" -r "${repo_dir}/requirements.txt" || true
        fi
        cd /
    fi
done

[ -f /opt/spiderfoot/sf.py ] && sed -i "1s|^#!.*|#!${OSINT_VENV}/bin/python|" /opt/spiderfoot/sf.py && chmod 0755 /opt/spiderfoot/sf.py
[ -f /opt/metagoofil/metagoofil.py ] && sed -i "1s|^#!.*|#!${OSINT_VENV}/bin/python|" /opt/metagoofil/metagoofil.py && chmod 0755 /opt/metagoofil/metagoofil.py
[ -f /opt/photon/photon.py ] && sed -i "1s|^#!.*|#!${OSINT_VENV}/bin/python|" /opt/photon/photon.py && chmod 0755 /opt/photon/photon.py
chmod -R a+rX /opt/spiderfoot /opt/metagoofil /opt/theHarvester /opt/photon 2>/dev/null || true

echo "============================================================"
echo "[4/6] Updating Go OSINT Binaries (subfinder, amass, gowitness)"
echo "============================================================"
export GOPATH="/var/tmp/go-build"
export GOMODCACHE="/var/tmp/go-mod"
export GOBIN="/usr/bin"
mkdir -p "$GOPATH" "$GOMODCACHE"

go install -v "${GH_HOST}/projectdiscovery/subfinder/v2/cmd/subfinder@latest" || echo "[!] Warning: subfinder update failed"
go install -v "${GH_HOST}/owasp-amass/amass/v4/...@master" || echo "[!] Warning: amass update failed"
go install -v "${GH_HOST}/sensepost/gowitness@latest" || echo "[!] Warning: gowitness update failed"

rm -rf "$GOPATH" "$GOMODCACHE"

echo "============================================================"
echo "[5/6] Updating PhoneInfoga & Monolith Binaries"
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
    wget -q --show-progress "$MONO_URL" -O /usr/bin/monolith.new
    mv /usr/bin/monolith.new /usr/bin/monolith
    chmod 0755 /usr/bin/monolith
fi

echo "============================================================"
echo "[6/6] Enforcing Permissions, Cleaning Caches, & Flushing Disk"
echo "============================================================"
chown -R root:root /opt
update-desktop-database /usr/share/applications/ || true
dnf clean all
sync

echo "[+] OSINT & VPN Template (tpl-osint) update complete! Shut down with 'sudo poweroff'."
