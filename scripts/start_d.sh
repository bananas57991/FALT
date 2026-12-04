#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_root

if [[ ! -f "${INSTALL_DIR}/falt_d.py" ]]; then
    echo "Error: ${INSTALL_DIR}/falt_d.py not found. Run install.sh first." >&2
    exit 1
fi

echo "[*] Creating systemd service /etc/systemd/system/${SERVICE_NAME}.service..."
cat <<EOF > "/etc/systemd/system/${SERVICE_NAME}.service"
[Unit]
Description=FALT Local Loopback Proxy Daemon
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=${INSTALL_DIR}
ExecStart=/usr/bin/env python3 ${INSTALL_DIR}/falt_d.py --certfile ${CERT_FILE} --keyfile ${KEY_FILE}
Restart=on-failure
RestartSec=3
User=root

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now "${SERVICE_NAME}.service"

echo "[+] FALT daemon started and enabled on boot."
