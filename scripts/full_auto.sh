#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_root

"${SCRIPT_DIR}/full_install.sh"

# Resolve where fresh.sh lives inside /opt/falt
FRESH_SCRIPT_PATH="$(find "${INSTALL_DIR}" -maxdepth 2 -name "fresh.sh" | head -n 1)"

if [[ -z "${FRESH_SCRIPT_PATH}" ]]; then
    echo "Error: Could not locate fresh.sh inside ${INSTALL_DIR}." >&2
    exit 1
fi

echo "[*] Configuring automatic certificate refresh timer..."
cat <<EOF > "/etc/systemd/system/${TIMER_NAME}.service"
[Unit]
Description=Refresh FALT Local SSL Certificate

[Service]
Type=oneshot
ExecStart=${FRESH_SCRIPT_PATH}
EOF

cat <<EOF > "/etc/systemd/system/${TIMER_NAME}.timer"
[Unit]
Description=Biannual FALT SSL Certificate Renewal Timer

[Timer]
OnCalendar=*-01,07-01 03:00:00
Persistent=true

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now "${TIMER_NAME}.timer"

echo "[+] Full FALT installation complete with automatic certificate renewal enabled."
