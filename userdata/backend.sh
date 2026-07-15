#!/bin/bash
# ---------------------------------------------------------------------------
# EC2-5: Backend (Python FastAPI) - fully automated install & config
# Runs as a systemd service, private only (reachable only from reverse proxy)
# ---------------------------------------------------------------------------
set -e
exec > /var/log/user-data-backend.log 2>&1

apt-get update -y
apt-get install -y python3 python3-venv python3-pip

mkdir -p /opt/backend
python3 -m venv /opt/backend/venv
/opt/backend/venv/bin/pip install --upgrade pip
/opt/backend/venv/bin/pip install fastapi uvicorn

cat > /opt/backend/main.py <<'EOF'
from fastapi import FastAPI

app = FastAPI(title="SMIT DevOps Assignment Backend")

@app.get("/api")
def read_root():
    return {"message": "Hello from the FastAPI backend!", "status": "ok"}

@app.get("/api/health")
def health():
    return {"status": "healthy"}
EOF

cat > /etc/systemd/system/backend.service <<'EOF'
[Unit]
Description=FastAPI Backend Service
After=network.target

[Service]
User=root
WorkingDirectory=/opt/backend
ExecStart=/opt/backend/venv/bin/uvicorn main:app --host 0.0.0.0 --port 8000
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable backend
systemctl start backend

echo "Backend setup complete" >> /var/log/user-data-backend.log
