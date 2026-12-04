#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_root

if systemctl list-unit-files | grep -q "^${SERVICE_NAME}\.service"; then
    echo "[*] Stopping and disabling ${SERVICE_NAME}.service..."
    systemctl disable --now "${SERVICE_NAME}.service" >/dev/null 2>&1 || true
fi

if [[ -f "/etc/systemd/system/${SERVICE_NAME}.service" ]]; then
    echo "[*] Removing /etc/systemd/system/${SERVICE_NAME}.service..."
    rm -f "/etc/systemd/system/${SERVICE_NAME}.service"
    systemctl daemon-reload
    systemctl reset-failed >/dev/null 2>&1 || true
fi

echo "[+] FALT daemon stopped and removed from startup."
