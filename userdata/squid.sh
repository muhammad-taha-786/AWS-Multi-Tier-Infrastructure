#!/bin/bash
# ---------------------------------------------------------------------------
# EC2-2: Squid Proxy Server - fully automated install & config via User Data
# ---------------------------------------------------------------------------
set -e
exec > /var/log/user-data-squid.log 2>&1

apt-get update -y
apt-get install -y squid

cp /etc/squid/squid.conf /etc/squid/squid.conf.orig

cat > /etc/squid/squid.conf <<'EOF'
# Only allow traffic coming from the OpenVPN client subnet
acl vpn_clients src 10.8.0.0/24
acl SSL_ports port 443
acl Safe_ports port 80
acl Safe_ports port 443
acl CONNECT method CONNECT

http_access allow vpn_clients
http_access deny all

http_port 3128

cache_dir ufs /var/spool/squid 100 16 256
coredump_dir /var/spool/squid
EOF

systemctl enable squid
systemctl restart squid

echo "Squid setup complete" >> /var/log/user-data-squid.log

