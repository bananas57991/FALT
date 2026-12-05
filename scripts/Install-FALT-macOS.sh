#!/usr/bin/env bash
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
    echo "Error: Please run this script with sudo." >&2
    exit 1
fi

AUTO_RENEW=false
if [[ "${1:-}" == "--auto-renew" ]]; then
    AUTO_RENEW=true
fi

INSTALL_DIR="/opt/falt"
CERT_DIR="${INSTALL_DIR}/certs"
CERT_FILE="${CERT_DIR}/falt.crt"
KEY_FILE="${CERT_DIR}/falt.key"
HOSTS_ENTRY="127.0.0.1   FALT"
REPO_URL="https://github.com/bananas57991/FALT.git"
DAEMON_PLIST="/Library/LaunchDaemons/com.falt.daemon.plist"
REFRESH_PLIST="/Library/LaunchDaemons/com.falt.refresh.plist"

# 1. Verify Python 3 & OpenSSL/LibreSSL
for cmd in python3 openssl git; do
    if ! command -v "${cmd}" >/dev/null 2>&1; then
        echo "Error: Required command '${cmd}' is not installed." >&2
        exit 1
    fi
done
PYTHON_BIN="$(command -v python3)"

# 2. Deploy repository to /opt/falt
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOCAL_REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

if [[ -d "${INSTALL_DIR}/.git" ]]; then
    echo "[*] Updating existing repository in ${INSTALL_DIR}..."
    git -C "${INSTALL_DIR}" pull --ff-only
elif [[ -f "${LOCAL_REPO_ROOT}/falt_d.py" ]]; then
    echo "[*] Copying local FALT repository to ${INSTALL_DIR}..."
    rm -rf "${INSTALL_DIR}"
    mkdir -p "${INSTALL_DIR}"
    cp -R "${LOCAL_REPO_ROOT}/." "${INSTALL_DIR}/"
else
    echo "[*] Cloning FALT into ${INSTALL_DIR}..."
    rm -rf "${INSTALL_DIR}"
    git clone "${REPO_URL}" "${INSTALL_DIR}"
fi

find "${INSTALL_DIR}" -maxdepth 2 -name "*.sh" -exec chmod +x {} +

# 3. Configure /etc/hosts idempotently
if grep -Eq '^[[:space:]]*127\.0\.0\.1[[:space:]]+FALT([[:space:]]|$)' /etc/hosts; then
    echo "[*] /etc/hosts already contains FALT entry."
else
    echo "[*] Adding '127.0.0.1   FALT' to /etc/hosts..."
    printf '\n%s\n' "${HOSTS_ENTRY}" >> /etc/hosts
fi

# 4. Generate SSL certificate & apply macOS System Keychain trust
REFRESH_SCRIPT="$(find "${INSTALL_DIR}" -maxdepth 2 -name "Refresh-FALT-macOS.sh" | head -n 1)"
if [[ -z "${REFRESH_SCRIPT}" ]]; then
    echo "Error: Could not locate Refresh-FALT-macOS.sh inside ${INSTALL_DIR}." >&2
    exit 1
fi
"${REFRESH_SCRIPT}"

# 5. Create and load launchd daemon plist
echo "[*] Configuring launchd daemon (${DAEMON_PLIST})..."
launchctl bootout system "${DAEMON_PLIST}" >/dev/null 2>&1 || true

cat <<EOF > "${DAEMON_PLIST}"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://apple.com">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.falt.daemon</string>
    <key>ProgramArguments</key>
    <array>
        <string>${PYTHON_BIN}</string>
        <string>${INSTALL_DIR}/falt_d.py</string>
        <string>--certfile</string>
        <string>${CERT_FILE}</string>
        <string>--keyfile</string>
        <string>${KEY_FILE}</string>
    </array>
    <key>WorkingDirectory</key>
    <string>${INSTALL_DIR}</string>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>/var/log/falt.log</string>
    <key>StandardErrorPath</key>
    <string>/var/log/falt.err</string>
</dict>
</plist>
EOF

chown root:wheel "${DAEMON_PLIST}"
chmod 644 "${DAEMON_PLIST}"
launchctl bootstrap system "${DAEMON_PLIST}"

echo "[+] FALT daemon started and enabled on boot."

# 6. Optional: Configure biannual launchd certificate refresh job
if [[ "${AUTO_RENEW}" == "true" ]]; then
    echo "[*] Configuring automatic certificate renewal (${REFRESH_PLIST})..."
    launchctl bootout system "${REFRESH_PLIST}" >/dev/null 2>&1 || true

    cat <<EOF > "${REFRESH_PLIST}"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://apple.com">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.falt.refresh</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>${REFRESH_SCRIPT}</string>
    </array>
    <key>StartCalendarInterval</key>
    <array>
        <dict>
            <key>Month</key>
            <integer>1</integer>
            <key>Day</key>
            <integer>1</integer>
            <key>Hour</key>
            <integer>3</integer>
            <key>Minute</key>
            <integer>0</integer>
        </dict>
        <dict>
            <key>Month</key>
            <integer>7</integer>
            <key>Day</key>
            <integer>1</integer>
            <key>Hour</key>
            <integer>3</integer>
            <key>Minute</key>
            <integer>0</integer>
        </dict>
    </array>
</dict>
</plist>
EOF

    chown root:wheel "${REFRESH_PLIST}"
    chmod 644 "${REFRESH_PLIST}"
    launchctl bootstrap system "${REFRESH_PLIST}"
    echo "[+] Automatic certificate renewal enabled (Jan 1 & Jul 1)."
fi
