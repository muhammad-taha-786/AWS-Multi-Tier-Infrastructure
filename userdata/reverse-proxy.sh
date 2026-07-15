#!/bin/bash
# ---------------------------------------------------------------------------
# EC2-3: NGINX Reverse Proxy - fully automated install & config via User Data
#
# NOTE: __FRONTEND_IP__ and __BACKEND_IP__ are placeholders. deploy.sh
# replaces them with the real private IPs of the frontend/backend instances
# before this script is passed in as User Data.
# ---------------------------------------------------------------------------
set -e
exec > /var/log/user-data-reverse-proxy.log 2>&1

apt-get update -y
apt-get install -y nginx

cat > /etc/nginx/sites-available/default <<EOF
server {
    listen 80 default_server;
    server_name _;

    # Route '/' to the Frontend
    location / {
        proxy_pass http://__FRONTEND_IP__;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }

    # Route '/api' to the Backend
    location /api {
        proxy_pass http://__BACKEND_IP__:8000;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF

nginx -t
systemctl enable nginx
systemctl restart nginx

echo "Reverse proxy setup complete" >> /var/log/user-data-reverse-proxy.log
