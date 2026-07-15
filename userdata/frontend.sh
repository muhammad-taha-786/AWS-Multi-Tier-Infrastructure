#!/bin/bash
# ---------------------------------------------------------------------------
# EC2-4: Frontend (NGINX Web Server) - fully automated install & config
# ---------------------------------------------------------------------------
set -e
exec > /var/log/user-data-frontend.log 2>&1

apt-get update -y
apt-get install -y nginx

cat > /var/www/html/index.html <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <title>SMIT DevOps Assignment - Frontend</title>
  <style>
    body {
      font-family: Arial, sans-serif;
      background: #0f172a;
      color: #f1f5f9;
      display: flex;
      align-items: center;
      justify-content: center;
      height: 100vh;
      margin: 0;
      text-align: center;
    }
    .card {
      background: #1e293b;
      padding: 40px 60px;
      border-radius: 12px;
      box-shadow: 0 8px 24px rgba(0,0,0,0.4);
    }
    h1 { color: #38bdf8; }
  </style>
</head>
<body>
  <div class="card">
    <h1>Frontend is Live 🎉</h1>
    <p>Served by NGINX on EC2-4, reached through the Reverse Proxy.</p>
    <p>Try <code>/api</code> to hit the FastAPI backend.</p>
  </div>
</body>
</html>
EOF

systemctl enable nginx
systemctl restart nginx

echo "Frontend setup complete" >> /var/log/user-data-frontend.log
