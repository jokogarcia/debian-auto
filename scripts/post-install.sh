# ============================================================
# Configure Wi-Fi connection
# ============================================================

log "Configuring Wi-Fi"

WIFI_SSID="MyWiFiNetwork"
WIFI_PASSWORD="MyWiFiPassword"

apt-get install -y network-manager

install -d -m 0700 /etc/NetworkManager/system-connections

cat > /etc/NetworkManager/system-connections/home-wifi.nmconnection <<EOF
[connection]
id=Home WiFi
type=wifi
autoconnect=true

[wifi]
mode=infrastructure
ssid=${WIFI_SSID}

[wifi-security]
key-mgmt=wpa-psk
psk=${WIFI_PASSWORD}

[ipv4]
method=auto

[ipv6]
method=auto
EOF

chmod 600 /etc/NetworkManager/system-connections/home-wifi.nmconnection

systemctl enable NetworkManager.service

#!/usr/bin/env bash

set -Eeuo pipefail

export DEBIAN_FRONTEND=noninteractive

# ============================================================
# Configuration
# ============================================================

TARGET_USER="${1:-${SUDO_USER:-}}"
NODE_CHANNEL="${NODE_CHANNEL:-current}"
ARCH="$(dpkg --print-architecture)"

# Detect the primary user when running through preseed.
if [[ -z "$TARGET_USER" ]]; then
    TARGET_USER="$(getent passwd 1000 | cut -d: -f1)"
fi

# ============================================================
# Helpers and validation
# ============================================================

log() {
    printf '\n\033[1;34m[INFO] %s\033[0m\n' "$*"
}

trap 'echo "[ERROR] Installation failed at line $LINENO" >&2' ERR

if [[ "$EUID" -ne 0 ]]; then
    echo "Please run this script as root."
    exit 1
fi

if [[ -z "$TARGET_USER" || "$TARGET_USER" == "root" ]] ||
   ! id "$TARGET_USER" &>/dev/null; then
    echo "Invalid target user."
    exit 1
fi

source /etc/os-release

if [[ "$ID" != "debian" || "$VERSION_ID" != "13" ]]; then
    echo "This script requires Debian 13."
    exit 1
fi

if [[ "$ARCH" != "amd64" ]]; then
    echo "This script assumes an amd64 installation."
    exit 1
fi

TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TEMP_DIR"' EXIT

log "Target user: $TARGET_USER"

# ============================================================
# 1. Update system and install prerequisites
# ============================================================

log "Updating system"

apt-get update
apt-get upgrade -y

apt-get install -y \
    sudo \
    curl \
    wget \
    ca-certificates \
    gnupg

install -d -m 0755 /etc/apt/keyrings

# ============================================================
# 2. Configure sudo privileges
# ============================================================

log "Configuring sudo privileges"

usermod -aG sudo "$TARGET_USER"

# ============================================================
# 3. GNOME desktop and official Debian packages
# ============================================================

log "Installing GNOME and desktop applications"

apt-get install -y \
    gnome \
    task-gnome-desktop \
    chromium \
    flatpak \
    gnome-software-plugin-flatpak \
    git \
    gimp \
    inkscape \
    audacity

# System tray support for Proton VPN
apt-get install -y \
    gnome-shell-extension-appindicator \
    gnome-shell-extension-prefs

# ============================================================
# 4. Node.js - NodeSource repository
# ============================================================

log "Installing Node.js"

curl -fsSL \
    https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key \
    | gpg --dearmor --yes \
        -o /etc/apt/keyrings/nodesource.gpg

chmod 0644 /etc/apt/keyrings/nodesource.gpg

cat > /etc/apt/sources.list.d/nodesource.sources <<EOF
Types: deb
URIs: https://deb.nodesource.com/node_${NODE_CHANNEL}.x
Suites: nodistro
Components: main
Architectures: ${ARCH}
Signed-By: /etc/apt/keyrings/nodesource.gpg
EOF

apt-get update
apt-get install -y nodejs

# ============================================================
# 5. Docker Engine - official Docker repository
# ============================================================

log "Installing Docker Engine"

curl -fsSL \
    https://download.docker.com/linux/debian/gpg \
    -o /etc/apt/keyrings/docker.asc

chmod 0644 /etc/apt/keyrings/docker.asc

cat > /etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/debian
Suites: trixie
Components: stable
Architectures: ${ARCH}
Signed-By: /etc/apt/keyrings/docker.asc
EOF

apt-get update

apt-get install -y \
    docker-ce \
    docker-ce-cli \
    containerd.io \
    docker-buildx-plugin \
    docker-compose-plugin

# Configure Docker permissions
groupadd -f docker
usermod -aG docker "$TARGET_USER"

# Enable Docker on boot
systemctl enable docker.service
systemctl enable containerd.service

# ============================================================
# 6. VSCodium - stable repository
# ============================================================

log "Installing VSCodium"

curl -fsSL \
    https://repo.vscodium.dev/vscodium.gpg \
    | gpg --dearmor --yes \
        -o /usr/share/keyrings/vscodium.gpg

chmod 0644 /usr/share/keyrings/vscodium.gpg

curl -fsSL \
    https://repo.vscodium.dev/vscodium.sources \
    -o /etc/apt/sources.list.d/vscodium.sources

apt-get update
apt-get install -y codium

# ============================================================
# 7. Proton VPN - official repository
# ============================================================

log "Installing Proton VPN"

PROTON_DEB="protonvpn-stable-release_1.0.10_all.deb"
PROTON_SHA256="c8a9fffb4ebdd63db08ce7f11c9b0ac394064ae6a210feb9ab63a0f7d8d060a7"

curl -fsSL \
    "https://repo.protonvpn.com/debian/dists/stable/main/binary-all/${PROTON_DEB}" \
    -o "${TEMP_DIR}/${PROTON_DEB}"

# Verify package integrity
echo "${PROTON_SHA256}  ${TEMP_DIR}/${PROTON_DEB}" \
    | sha256sum --check -

apt-get install -y "${TEMP_DIR}/${PROTON_DEB}"

apt-get update
apt-get install -y proton-vpn-gnome-desktop

# ============================================================
# 8. Flatpak and Flathub
# ============================================================

log "Configuring Flathub"

flatpak remote-add \
    --system \
    --if-not-exists \
    flathub \
    https://flathub.org/repo/flathub.flatpakrepo

log "Installing Microsoft Edge"

flatpak install \
    --system \
    --noninteractive \
    -y \
    flathub \
    com.microsoft.Edge

# ============================================================
# 9. Global NPM packages
# ============================================================

log "Installing global npm packages"

npm install --global \
    @openai/codex \
    yarn

# ============================================================
# 10. Configure graphical boot
# ============================================================

log "Configuring graphical boot"

systemctl set-default graphical.target
systemctl enable gdm3.service

# ============================================================
# 11. Cleanup
# ============================================================

log "Cleaning up"

apt-get clean

# ============================================================
# 12. Installation summary
# ============================================================

log "Installation completed successfully"

echo
echo "User: $TARGET_USER"
echo "Groups: $(id -nG "$TARGET_USER")"
echo

printf "Node.js:        "; node --version
printf "npm:            "; npm --version
printf "Yarn:           "; yarn --version
printf "Codex:          "; codex --version
printf "Docker:         "; docker --version
printf "Docker Compose: "; docker compose version
printf "Git:            "; git --version
printf "Flatpak:        "; flatpak --version

echo
echo "Installed Flatpak applications:"
flatpak list --system --app

echo
echo "A reboot is recommended."