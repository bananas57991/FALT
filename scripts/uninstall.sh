#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_root

# 1. Stop and remove main daemon service
"${SCRIPT_DIR}/kill_d.sh"

# 2. Stop and remove auto-refresh timer & service if present
if systemctl list-unit-files | grep -q "^${TIMER_NAME}\.timer"; then
    echo "[*] Disabling and stopping ${TIMER_NAME}.timer..."
    systemctl disable --now "${TIMER_NAME}.timer" >/dev/null 2>&1 || true
fi
rm -f "/etc/systemd/system/${TIMER_NAME}.timer" "/etc/systemd/system/${TIMER_NAME}.service"
systemctl daemon-reload
systemctl reset-failed >/dev/null 2>&1 || true

# 3. Revoke OS & browser trust
revoke_trust

# 4. Remove FALT entry from /etc/hosts
if grep -Eq '^[[:space:]]*127\.0\.0\.1[[:space:]]+FALT([[:space:]]|$)' /etc/hosts; then
    echo "[*] Removing FALT entry from /etc/hosts..."
    sed -i -E '/^[[:space:]]*127\.0\.0\.1[[:space:]]+FALT([[:space:]]|$)/d' /etc/hosts
fi

# 5. Remove installation directory
if [[ -d "${INSTALL_DIR}" ]]; then
    echo "[*] Removing ${INSTALL_DIR}..."
    rm -rf "${INSTALL_DIR}"
fi

echo "[+] FALT has been completely uninstalled."
