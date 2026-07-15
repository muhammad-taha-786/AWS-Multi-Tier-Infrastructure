#!/bin/bash
# ---------------------------------------------------------------------------
# EC2-1: OpenVPN Server - fully automated install & config via User Data
# ---------------------------------------------------------------------------
set -e
exec > /var/log/user-data-vpn.log 2>&1

apt-get update -y
apt-get install -y openvpn easy-rsa

EASYRSA_DIR="/etc/openvpn/easy-rsa"
make-cadir "$EASYRSA_DIR"
cd "$EASYRSA_DIR"

# Non-interactive PKI setup
./easyrsa init-pki
echo "ca" | ./easyrsa build-ca nopass
./easyrsa gen-req server nopass
echo "yes" | ./easyrsa sign-req server server
./easyrsa gen-dh
openvpn --genkey secret pki/ta.key

cp pki/ca.crt pki/private/server.key pki/issued/server.crt pki/dh.pem pki/ta.key /etc/openvpn/

cat > /etc/openvpn/server.conf <<'EOF'
port 1194
proto udp
dev tun
ca ca.crt
cert server.crt
key server.key
dh dh.pem
tls-auth ta.key 0
topology subnet
server 10.8.0.0 255.255.255.0
push "redirect-gateway def1 bypass-dhcp"
push "dhcp-option DNS 8.8.8.8"
keepalive 10 120
cipher AES-256-CBC
persist-key
persist-tun
status openvpn-status.log
verb 3
EOF

# Enable IP forwarding so VPN clients can reach the internet/other tiers
sed -i 's/#net.ipv4.ip_forward=1/net.ipv4.ip_forward=1/' /etc/sysctl.conf
sysctl -p

systemctl enable openvpn@server
systemctl start openvpn@server

echo "OpenVPN setup complete" >> /var/log/user-data-vpn.log
