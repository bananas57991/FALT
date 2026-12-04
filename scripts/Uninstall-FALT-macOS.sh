#!/usr/bin/env bash
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
    echo "Error: Please run this script with sudo." >&2
    exit 1
fi

INSTALL_DIR="/opt/falt"
DAEMON_PLIST="/Library/LaunchDaemons/com.falt.daemon.plist"
REFRESH_PLIST="/Library/LaunchDaemons/com.falt.refresh.plist"

# 1. Unload and remove launchd plists
for plist in "${DAEMON_PLIST}" "${REFRESH_PLIST}"; do
    if [[ -f "${plist}" ]]; then
        echo "[*] Unloading and removing ${plist}..."
        launchctl bootout system "${plist}" >/dev/null 2>&1 || true
        rm -f "${plist}"
    fi
done

# 2. Remove FALT certificate(s) from macOS System Keychain
echo "[*] Removing FALT certificate from macOS System Keychain..."
while security find-certificate -c "FALT" /Library/Keychains/System.keychain >/dev/null 2>&1; do
    security delete-certificate -c "FALT" /Library/Keychains/System.keychain >/dev/null 2>&1 || break
done

# 3. Clean FALT entry from /etc/hosts (BSD sed requires '' after -i)
if grep -Eq '^[[:space:]]*127\.0\.0\.1[[:space:]]+FALT([[:space:]]|$)' /etc/hosts; then
    echo "[*] Removing FALT entry from /etc/hosts..."
    sed -i '' -E '/^[[:space:]]*127\.0\.0\.1[[:space:]]+FALT([[:space:]]|$)/d' /etc/hosts
fi

# 4. Remove installation directory and logs
if [[ -d "${INSTALL_DIR}" ]]; then
    echo "[*] Removing ${INSTALL_DIR}..."
    rm -rf "${INSTALL_DIR}"
fi
rm -f /var/log/falt.log /var/log/falt.err

echo "[+] FALT has been completely uninstalled from macOS."
