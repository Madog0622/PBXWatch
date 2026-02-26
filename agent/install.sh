#!/usr/bin/env bash
set -euo pipefail

API_BASE_DEFAULT="https://api.pbxwatch.com"
AGENT_URL_DEFAULT="https://api.pbxwatch.com/agent/agent.py"

API_BASE="${API_BASE:-$API_BASE_DEFAULT}"
AGENT_URL="${AGENT_URL:-$AGENT_URL_DEFAULT}"
PAIRING_CODE="${PAIRING_CODE:-}"

if [[ $EUID -ne 0 ]]; then
  echo "Please run as root (sudo)."
  exit 1
fi

install_pkg() {
  local pkg="$1"
  if command -v dnf >/dev/null 2>&1; then
    dnf install -y "$pkg"
  elif command -v yum >/dev/null 2>&1; then
    yum install -y "$pkg"
  elif command -v apt-get >/dev/null 2>&1; then
    apt-get update -y
    apt-get install -y "$pkg"
  else
    echo "No supported package manager found to install $pkg"
    exit 1
  fi
}

require_cmd() {
  local cmd="$1"
  local pkg="$2"
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Installing $pkg..."
    install_pkg "$pkg"
  fi
}

require_cmd curl curl
require_cmd python3 python3
require_cmd jq jq

if ! command -v mysql >/dev/null 2>&1; then
  if command -v dnf >/dev/null 2>&1; then
    install_pkg mariadb
  elif command -v yum >/dev/null 2>&1; then
    install_pkg mariadb
  elif command -v apt-get >/dev/null 2>&1; then
    install_pkg mysql-client
  fi
fi

if [[ -z "$PAIRING_CODE" ]]; then
  read -r -p "Enter pairing code: " PAIRING_CODE
fi

if [[ -z "$PAIRING_CODE" ]]; then
  echo "Pairing code is required."
  exit 1
fi

read -r -p "AMI host [127.0.0.1]: " AMI_HOST
AMI_HOST=${AMI_HOST:-127.0.0.1}
read -r -p "AMI port [5038]: " AMI_PORT
AMI_PORT=${AMI_PORT:-5038}
read -r -p "AMI username (leave blank to skip AMI): " AMI_USER
AMI_SECRET=""
if [[ -n "$AMI_USER" ]]; then
  read -r -s -p "AMI secret: " AMI_SECRET
  echo ""
fi

read -r -p "FreePBX REST base URL (leave blank to skip): " REST_BASE
REST_TOKEN=""
REST_PATHS=""
if [[ -n "$REST_BASE" ]]; then
  read -r -s -p "REST token (if required): " REST_TOKEN
  echo ""
  read -r -p "REST paths (comma-separated, e.g. /admin/api/api/status,/admin/api/api/extensions): " REST_PATHS
fi

read -r -p "Enable DB CDR read? [y/N]: " DB_ENABLE
DB_ENABLE=${DB_ENABLE:-N}
DB_ENABLED=false
DB_HOST=""
DB_PORT=""
DB_USER=""
DB_PASS=""
DB_NAME=""
if [[ "$DB_ENABLE" =~ ^[Yy]$ ]]; then
  DB_ENABLED=true
  read -r -p "DB host [127.0.0.1]: " DB_HOST
  DB_HOST=${DB_HOST:-127.0.0.1}
  read -r -p "DB port [3306]: " DB_PORT
  DB_PORT=${DB_PORT:-3306}
  read -r -p "DB name [asteriskcdrdb]: " DB_NAME
  DB_NAME=${DB_NAME:-asteriskcdrdb}
  read -r -p "DB username: " DB_USER
  read -r -s -p "DB password: " DB_PASS
  echo ""
fi

HOSTNAME_VAL=$(hostname)
AGENT_VERSION="1.0.0"

pair_res=$(curl -sS -X POST "$API_BASE/agent/pair" \
  -H "Content-Type: application/json" \
  -d "{\"pairingCode\":\"$PAIRING_CODE\",\"agentName\":\"$HOSTNAME_VAL\",\"agentVersion\":\"$AGENT_VERSION\"}")

agent_token=$(echo "$pair_res" | jq -r '.agentToken // empty')
if [[ -z "$agent_token" ]]; then
  echo "Pairing failed. Response: $pair_res"
  exit 1
fi

mkdir -p /opt/pbxwatch
mkdir -p /etc/pbxwatch

curl -sS -L "$AGENT_URL" -o /opt/pbxwatch/agent.py
chmod +x /opt/pbxwatch/agent.py

rest_paths_json="[]"
if [[ -n "$REST_PATHS" ]]; then
  IFS=',' read -r -a REST_PATH_ARRAY <<< "$REST_PATHS"
  rest_paths_json=$(printf '%s\n' "${REST_PATH_ARRAY[@]}" | jq -R . | jq -s .)
fi

cat <<EOF > /etc/pbxwatch/config.json
{
  "api_base": "$API_BASE",
  "agent_token": "$agent_token",
  "agent_name": "$HOSTNAME_VAL",
  "agent_version": "$AGENT_VERSION",
  "ami_host": "$AMI_HOST",
  "ami_port": $AMI_PORT,
  "ami_user": "${AMI_USER}",
  "ami_secret": "${AMI_SECRET}",
  "rest_base": "${REST_BASE}",
  "rest_token": "${REST_TOKEN}",
  "rest_paths": $rest_paths_json,
  "db_enabled": $DB_ENABLED,
  "db_host": "${DB_HOST}",
  "db_port": ${DB_PORT:-3306},
  "db_user": "${DB_USER}",
  "db_password": "${DB_PASS}",
  "db_name": "${DB_NAME}"
}
EOF

chmod 600 /etc/pbxwatch/config.json

cat <<'EOF' > /etc/systemd/system/pbxwatch-agent.service
[Unit]
Description=PBXWatch Agent
After=network.target

[Service]
Type=simple
ExecStart=/usr/bin/python3 /opt/pbxwatch/agent.py
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now pbxwatch-agent

/usr/bin/python3 /opt/pbxwatch/agent.py --once --test || true

echo "Agent installed and running."
