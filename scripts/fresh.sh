#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_root

echo "[*] Deleting old certificates..."
rm -f "${CERT_FILE}" "${KEY_FILE}"

generate_certs
apply_trust

if systemctl is-active --quiet "${SERVICE_NAME}.service"; then
    echo "[*] Restarting ${SERVICE_NAME}.service to load new certificates..."
    systemctl restart "${SERVICE_NAME}.service"
fi

echo "[+] FALT certificates refreshed and trust stores updated."
