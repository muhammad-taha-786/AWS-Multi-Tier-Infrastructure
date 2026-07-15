# AWS Multi-Tier Infrastructure Deployment

A fully automated, production-like 5-tier AWS infrastructure, provisioned entirely
through a shell script (AWS CLI) and configured with zero manual steps using
EC2 **User Data**.

## Architecture

Internet --> EC2-3 Reverse Proxy (NGINX)
  - "/" (public)  --> EC2-4 Frontend (NGINX, static)
  - "/api"        --> EC2-5 Backend (FastAPI, private - only reachable from Reverse Proxy SG)

EC2-1 OpenVPN (remote access) --> EC2-2 Squid Proxy (only accepts traffic from VPN)

| # | Instance | Role | Public Access |
|---|----------|------|----------------|
| 1 | OpenVPN Server | Secure remote access into the private network | SSH (admin IP), UDP 1194 (VPN clients) |
| 2 | Squid Proxy | Forward proxy, only usable via VPN | SSH (admin IP) only; proxy port restricted to VPN SG |
| 3 | NGINX Reverse Proxy | Public entry point, routes `/` and `/api` | SSH (admin IP), HTTP/HTTPS (public) |
| 4 | Frontend (NGINX) | Serves static `index.html` | SSH (admin IP); HTTP only from Reverse Proxy SG |
| 5 | Backend (FastAPI) | Sample REST API, systemd service | SSH (admin IP); port 8000 only from Reverse Proxy SG — **not public** |

## Live Deployment (Region: ap-southeast-1 — Asia Pacific, Singapore)

| Instance | Public IP | Private IP | State |
|---|---|---|---|
| smit-devops-assignment-backend | 18.138.103.237 (not publicly reachable on app port) | 172.31.10.104 | running |
| smit-devops-assignment-openvpn | 18.141.162.144 | 172.31.10.208 | running |
| smit-devops-assignment-frontend | 13.214.154.219 (not publicly reachable on app port) | 172.31.0.22 | running |
| smit-devops-assignment-squid | 47.128.70.84 | 172.31.15.181 | running |
| smit-devops-assignment-reverse-proxy | 13.229.217.213 | 172.31.32.124 | running |

**Entry point for testing:**
- Frontend: `http://13.229.217.213/`
- Backend API: `http://13.229.217.213/api`

## Security Groups

| Security Group | ID | Purpose |
|---|---|---|
| smit-devops-assignment-sg-vpn | sg-01d96e133afa1f8ca | OpenVPN server |
| smit-devops-assignment-sg-squid | sg-06d0364bf4b476ec6 | Squid proxy |
| smit-devops-assignment-sg-reverse-proxy | sg-0a4e45e3b7f4c7065 | NGINX reverse proxy (public entry) |
| smit-devops-assignment-sg-frontend | sg-05ad698f6c1e0a08f | Frontend (private - reverse proxy only) |
| smit-devops-assignment-sg-backend | sg-057c492670f7d72da | Backend (private - reverse proxy only) |

## Project Structure

- deploy.sh
- userdata/
  - vpn.sh
  - squid.sh
  - reverse-proxy.sh
  - frontend.sh
  - backend.sh
- README.md
- Screenshots/

## Prerequisites

1. AWS CLI v2 installed and configured (`aws configure`).
2. An existing EC2 Key Pair in your target region.
3. `bash` and `curl` available locally.

## How to Deploy

    chmod +x deploy.sh
    export AWS_PAGER=""
    ./deploy.sh

The script creates 5 least-privilege security groups, launches backend and
frontend first to obtain their private IPs, injects those IPs into the
reverse-proxy User Data, then launches the reverse proxy, VPN, and Squid
instances, waits for them to be running, and prints a summary table.

> Note: new AWS accounts may need a vCPU quota increase (Service Quotas →
> Amazon EC2 → Running On-Demand Standard instances) since 5 t3.micro
> instances require 10 vCPUs.

## Testing

- `http://13.229.217.213/` shows the frontend page.
- `http://13.229.217.213/api` returns JSON: `{"message": "Hello from the FastAPI backend!", "status": "ok"}`
- Backend and Squid are not reachable directly from the internet.

## Security Notes

- Least privilege security groups: SSH restricted to the deployer's IP,
  internal services only accept traffic from the specific SG that talks to
  them, never from 0.0.0.0/0.
- Backend is never public - only reachable from the Reverse Proxy security group.
- No manual installation after run-instances; everything is done via User Data.

## Cleanup

    aws ec2 terminate-instances --instance-ids i-004fc32b7fb3ee473 i-06746e667a92d85c4 i-0084cd91df73410d2 i-085c55418c1b3732e i-0703d02b26d41eb84
    aws ec2 wait instance-terminated --instance-ids i-004fc32b7fb3ee473 i-06746e667a92d85c4 i-0084cd91df73410d2 i-085c55418c1b3732e i-0703d02b26d41eb84
    aws ec2 delete-security-group --group-id sg-01d96e133afa1f8ca
    aws ec2 delete-security-group --group-id sg-06d0364bf4b476ec6
    aws ec2 delete-security-group --group-id sg-0a4e45e3b7f4c7065
    aws ec2 delete-security-group --group-id sg-05ad698f6c1e0a08f
    aws ec2 delete-security-group --group-id sg-057c492670f7d72da

## Screenshots

Included in the `Screenshots/` folder: terminal deployment output, AWS
Console instance list, security group inbound rules, frontend page, and
`/api` JSON response.