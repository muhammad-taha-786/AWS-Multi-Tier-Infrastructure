#!/bin/bash
#
# deploy.sh
# ---------------------------------------------------------------------------
# Creates a 5-tier AWS infrastructure using EC2 + User Data (no manual setup).
#
#   EC2-1  OpenVPN Server
#   EC2-2  Squid Proxy Server
#   EC2-3  NGINX Reverse Proxy
#   EC2-4  Frontend (NGINX)
#   EC2-5  Backend  (FastAPI, private only)
#
# Requirements:
#   - AWS CLI v2 configured (aws configure)
#   - An existing EC2 Key Pair name (set KEY_NAME below)
#   - Region with a default VPC (or set VPC_ID / SUBNET_ID manually)
# ---------------------------------------------------------------------------

set -euo pipefail

# ---------------------------------------------------------------------------
# 0. CONFIGURATION - edit these values before running
# ---------------------------------------------------------------------------
REGION="ap-southeast-1"
KEY_NAME="DEV-PEM-KP"                 # <-- change to your existing key pair
INSTANCE_TYPE="t3.micro"
PROJECT_TAG="smit-devops-assignment"
MY_IP=$(curl -s https://checkip.amazonaws.com)/32   # your IP for SSH access

echo ">> Using region: $REGION"
echo ">> Your public IP (for SSH access): $MY_IP"

export AWS_DEFAULT_REGION="$REGION"

# Latest Ubuntu 22.04 LTS AMI (via SSM public parameter - always current)
AMI_ID=$(aws ssm get-parameter \
  --name /aws/service/canonical/ubuntu/server/22.04/stable/current/amd64/hvm/ebs-gp2/ami-id \
  --query "Parameter.Value" --output text)
echo ">> Using AMI: $AMI_ID"

# Default VPC + a subnet in it
VPC_ID=$(aws ec2 describe-vpcs --filters Name=isDefault,Values=true \
  --query "Vpcs[0].VpcId" --output text)
SUBNET_ID=$(aws ec2 describe-subnets --filters Name=vpc-id,Values="$VPC_ID" \
  --query "Subnets[0].SubnetId" --output text)
echo ">> Using VPC: $VPC_ID | Subnet: $SUBNET_ID"

# ---------------------------------------------------------------------------
# 1. SECURITY GROUPS (least privilege)
# ---------------------------------------------------------------------------
create_sg () {
  local name=$1
  local desc=$2
  local sg_id
  sg_id=$(aws ec2 create-security-group \
    --group-name "$name" \
    --description "$desc" \
    --vpc-id "$VPC_ID" \
    --query "GroupId" --output text)
  aws ec2 create-tags --resources "$sg_id" \
    --tags Key=Name,Value="$name" Key=Project,Value="$PROJECT_TAG"
  echo "$sg_id"
}

echo ">> Creating security groups..."

SG_VPN=$(create_sg "${PROJECT_TAG}-sg-vpn" "OpenVPN server SG")
SG_SQUID=$(create_sg "${PROJECT_TAG}-sg-squid" "Squid proxy SG")
SG_RP=$(create_sg "${PROJECT_TAG}-sg-reverse-proxy" "NGINX reverse proxy SG")
SG_FRONTEND=$(create_sg "${PROJECT_TAG}-sg-frontend" "Frontend SG")
SG_BACKEND=$(create_sg "${PROJECT_TAG}-sg-backend" "Backend SG (private)")

# --- OpenVPN: SSH from admin IP, VPN traffic from anywhere ---
aws ec2 authorize-security-group-ingress --group-id "$SG_VPN" \
  --ip-permissions \
  IpProtocol=tcp,FromPort=22,ToPort=22,IpRanges="[{CidrIp=$MY_IP}]" \
  IpProtocol=udp,FromPort=1194,ToPort=1194,IpRanges="[{CidrIp=0.0.0.0/0}]"

# --- Squid: SSH from admin, proxy port from VPN clients only ---
aws ec2 authorize-security-group-ingress --group-id "$SG_SQUID" \
  --ip-permissions \
  IpProtocol=tcp,FromPort=22,ToPort=22,IpRanges="[{CidrIp=$MY_IP}]"
aws ec2 authorize-security-group-ingress --group-id "$SG_SQUID" \
  --protocol tcp --port 3128 --source-group "$SG_VPN"

# --- Reverse proxy: SSH from admin, HTTP/HTTPS from anywhere (public entrypoint) ---
aws ec2 authorize-security-group-ingress --group-id "$SG_RP" \
  --ip-permissions \
  IpProtocol=tcp,FromPort=22,ToPort=22,IpRanges="[{CidrIp=$MY_IP}]" \
  IpProtocol=tcp,FromPort=80,ToPort=80,IpRanges="[{CidrIp=0.0.0.0/0}]" \
  IpProtocol=tcp,FromPort=443,ToPort=443,IpRanges="[{CidrIp=0.0.0.0/0}]"

# --- Frontend: SSH from admin, HTTP only from reverse proxy SG ---
aws ec2 authorize-security-group-ingress --group-id "$SG_FRONTEND" \
  --ip-permissions \
  IpProtocol=tcp,FromPort=22,ToPort=22,IpRanges="[{CidrIp=$MY_IP}]"
aws ec2 authorize-security-group-ingress --group-id "$SG_FRONTEND" \
  --protocol tcp --port 80 --source-group "$SG_RP"

# --- Backend: SSH from admin, API port only from reverse proxy SG (NOT public) ---
aws ec2 authorize-security-group-ingress --group-id "$SG_BACKEND" \
  --ip-permissions \
  IpProtocol=tcp,FromPort=22,ToPort=22,IpRanges="[{CidrIp=$MY_IP}]"
aws ec2 authorize-security-group-ingress --group-id "$SG_BACKEND" \
  --protocol tcp --port 8000 --source-group "$SG_RP"

echo ">> Security groups created:"
echo "   VPN:      $SG_VPN"
echo "   Squid:    $SG_SQUID"
echo "   RevProxy: $SG_RP"
echo "   Frontend: $SG_FRONTEND"
echo "   Backend:  $SG_BACKEND"

# ---------------------------------------------------------------------------
# 2. LAUNCH INSTANCES
# ---------------------------------------------------------------------------
launch_instance () {
  local name=$1
  local sg_id=$2
  local userdata_file=$3

  aws ec2 run-instances \
    --image-id "$AMI_ID" \
    --instance-type "$INSTANCE_TYPE" \
    --key-name "$KEY_NAME" \
    --subnet-id "$SUBNET_ID" \
    --security-group-ids "$sg_id" \
    --associate-public-ip-address \
    --user-data "file://$userdata_file" \
    --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$name},{Key=Project,Value=$PROJECT_TAG}]" \
    --query "Instances[0].InstanceId" --output text
}

echo ">> Launching EC2 instances..."

ID_VPN=$(launch_instance      "${PROJECT_TAG}-openvpn"       "$SG_VPN"      "userdata/vpn.sh")
ID_SQUID=$(launch_instance    "${PROJECT_TAG}-squid"         "$SG_SQUID"    "userdata/squid.sh")
ID_BACKEND=$(launch_instance  "${PROJECT_TAG}-backend"       "$SG_BACKEND"  "userdata/backend.sh")

echo ">> Waiting for backend to get a private IP (needed by reverse proxy)..."
aws ec2 wait instance-running --instance-ids "$ID_BACKEND"
BACKEND_PRIVATE_IP=$(aws ec2 describe-instances --instance-ids "$ID_BACKEND" \
  --query "Reservations[0].Instances[0].PrivateIpAddress" --output text)

ID_FRONTEND=$(launch_instance "${PROJECT_TAG}-frontend"      "$SG_FRONTEND" "userdata/frontend.sh")

echo ">> Waiting for frontend to get a private IP (needed by reverse proxy)..."
aws ec2 wait instance-running --instance-ids "$ID_FRONTEND"
FRONTEND_PRIVATE_IP=$(aws ec2 describe-instances --instance-ids "$ID_FRONTEND" \
  --query "Reservations[0].Instances[0].PrivateIpAddress" --output text)

# Build the reverse-proxy user-data on the fly, injecting the private IPs
sed -e "s/__FRONTEND_IP__/$FRONTEND_PRIVATE_IP/" \
    -e "s/__BACKEND_IP__/$BACKEND_PRIVATE_IP/" \
    userdata/reverse-proxy.sh > /tmp/reverse-proxy-final.sh

ID_RP=$(launch_instance "${PROJECT_TAG}-reverse-proxy" "$SG_RP" "/tmp/reverse-proxy-final.sh")

# ---------------------------------------------------------------------------
# 3. WAIT FOR ALL INSTANCES AND SHOW PUBLIC IPs
# ---------------------------------------------------------------------------
echo ">> Waiting for all instances to reach running state..."
aws ec2 wait instance-running --instance-ids "$ID_VPN" "$ID_SQUID" "$ID_RP" "$ID_FRONTEND" "$ID_BACKEND"

echo ""
echo "==================== DEPLOYMENT SUMMARY ===================="
aws ec2 describe-instances \
  --instance-ids "$ID_VPN" "$ID_SQUID" "$ID_RP" "$ID_FRONTEND" "$ID_BACKEND" \
  --query "Reservations[*].Instances[*].{Name:Tags[?Key=='Name']|[0].Value,InstanceId:InstanceId,PublicIP:PublicIpAddress,PrivateIP:PrivateIpAddress,State:State.Name}" \
  --output table

echo ""
echo "Reverse Proxy public IP is your single entry point:"
echo "  http://<reverse-proxy-public-ip>/      -> Frontend"
echo "  http://<reverse-proxy-public-ip>/api   -> Backend"
echo "==============================================================="
