#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ACTION="${1:-add}"
CLIENT_IP="${2:-}"

if [[ "$ACTION" != "add" && "$ACTION" != "remove" ]]; then
  printf 'Usage: %s [add|remove] [CLIENT_TAILSCALE_IPV4]\n' "$0" >&2
  exit 2
fi
if [[ -z "$CLIENT_IP" ]]; then
  if [[ "$ACTION" == "add" ]]; then
    read -r -p 'Remote client Tailscale IPv4 address to allow: ' CLIENT_IP
  else
    read -r -p 'Remote client Tailscale IPv4 address to remove: ' CLIENT_IP
  fi
fi

if ! command -v tailscale >/dev/null 2>&1; then
  printf '%s\n' 'Tailscale CLI is required on the CCR host.' >&2
  exit 1
fi
if ! command -v node >/dev/null 2>&1; then
  printf '%s\n' 'Node.js is required on the CCR host.' >&2
  exit 1
fi
if ! command -v python3 >/dev/null 2>&1; then
  printf '%s\n' 'Python 3 is required on the CCR host.' >&2
  exit 1
fi
if ! command -v systemctl >/dev/null 2>&1 || ! systemctl --user show-environment >/dev/null 2>&1; then
  printf '%s\n' 'A running systemd user manager is required on the CCR host.' >&2
  exit 1
fi
if ! curl --fail --silent --show-error --max-time 3 http://127.0.0.1:3456/ >/dev/null; then
  printf '%s\n' 'CCR is not responding on 127.0.0.1:3456; no gateway changes were made.' >&2
  exit 1
fi

HOST_IP="$(tailscale ip -4 | head -n 1)"
if [[ -z "$HOST_IP" ]]; then
  printf '%s\n' 'Could not determine this host Tailscale IPv4 address.' >&2
  exit 1
fi

python3 "$SCRIPT_DIR/host-config.py" "$ACTION" "$CLIENT_IP" "$HOST_IP"

APP_DIR="$HOME/.local/share/claude-code-ccr-client-setup"
CONFIG_DIR="$HOME/.config/claude-code-ccr-client-setup"
UNIT_DIR="$HOME/.config/systemd/user"
UNIT_PATH="$UNIT_DIR/ccr-client-inference-gateway.service"
mkdir -p "$APP_DIR" "$UNIT_DIR"
chmod 700 "$CONFIG_DIR"
install -m 600 "$SCRIPT_DIR/gateway.js" "$APP_DIR/gateway.js"

NODE_BIN="$(command -v node)"
cat > "$UNIT_PATH" <<EOF
[Unit]
Description=Tailnet-restricted Claude Code Router inference gateway
After=network-online.target

[Service]
Type=simple
Environment=CCR_GATEWAY_CONFIG=$CONFIG_DIR/gateway.json
ExecStart=$NODE_BIN $APP_DIR/gateway.js
Restart=on-failure
RestartSec=2
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=read-only
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX

[Install]
WantedBy=default.target
EOF

systemctl --user daemon-reload
if systemctl --user is-active --quiet ccr-client-inference-gateway.service; then
  systemctl --user restart ccr-client-inference-gateway.service
else
  systemctl --user enable --now ccr-client-inference-gateway.service
fi

printf '\nEndpoint: http://dylanspc.taildb8ec1.ts.net:3458\n'
printf 'Share or authorize access to this CCR host for the same client, limited to TCP 3458.\n'
printf 'The gateway accepts only /v1/models and Claude Messages API routes from the allowlisted IP.\n'
