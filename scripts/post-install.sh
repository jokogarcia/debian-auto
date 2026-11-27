#!/usr/bin/env bash

set -Eeuo pipefail

export DEBIAN_FRONTEND=noninteractive

# ============================================================
# Configuration
# ============================================================

TARGET_USER="${1:-${SUDO_USER:-}}"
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
# Configure Wi-Fi connection
# ============================================================

log "Configuring Wi-Fi"

apt-get install -y network-manager

install -d -m 0700 /etc/NetworkManager/system-connections

(umask 077; cat > /etc/NetworkManager/system-connections/home-wifi.nmconnection <<'EOF'
[connection]
id=Home WiFi
type=wifi
autoconnect=true

[wifi]
mode=infrastructure
ssid={WIFI_SSID_BYTES}

[wifi-security]
key-mgmt=wpa-psk
psk={WIFI_PASSWORD_KEYFILE}

[ipv4]
method=auto

[ipv6]
method=auto
EOF
)

chmod 600 /etc/NetworkManager/system-connections/home-wifi.nmconnection

systemctl enable NetworkManager.service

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
    audacity \
    extrepo

# System tray support for Proton VPN
apt-get install -y \
    gnome-shell-extension-appindicator \
    gnome-shell-extension-prefs

# ============================================================
# 4. Node.js - NodeSource repository
# ============================================================

log "Installing Node.js"
extrepo search node
extrepo enable node_24.x
apt update
apt install -y nodejs

# ============================================================
# 5. Docker Engine - official Docker repository
# ============================================================

log "Installing Docker Engine"

extrepo enable docker-ce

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
extrepo enable vscodium

apt-get update
apt-get install -y codium

# ============================================================
# 7. Proton VPN - official repository
# ============================================================

log "Installing Proton VPN"

extrepo enable protonvpn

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