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