#!/usr/bin/env bash
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
    echo "Error: Please run this script with sudo." >&2
    exit 1
fi

INSTALL_DIR="/opt/falt"
CERT_DIR="${INSTALL_DIR}/certs"
CERT_FILE="${CERT_DIR}/falt.crt"
KEY_FILE="${CERT_DIR}/falt.key"
DAEMON_PLIST="/Library/LaunchDaemons/com.falt.daemon.plist"

echo "[*] Generating 3072-bit RSA SSL certificate (valid 825 days)..."
mkdir -p "${CERT_DIR}"
chmod 700 "${CERT_DIR}"
rm -f "${CERT_FILE}" "${KEY_FILE}"

openssl req -x509 -newkey rsa:3072 \
    -keyout "${KEY_FILE}" \
    -out "${CERT_FILE}" \
    -sha256 -days 825 \
    -nodes \
    -subj "/CN=FALT" \
    -addext "subjectAltName=DNS:FALT" >/dev/null 2>&1

chmod 600 "${KEY_FILE}"
chmod 644 "${CERT_FILE}"

# Remove any existing FALT root certificates from System Keychain before adding the new one
while security find-certificate -c "FALT" /Library/Keychains/System.keychain >/dev/null 2>&1; do
    security delete-certificate -c "FALT" /Library/Keychains/System.keychain >/dev/null 2>&1 || break
done

echo "[*] Adding FALT certificate to macOS System Keychain..."
security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain "${CERT_FILE}"

# Restart launchd daemon if currently loaded
if launchctl print system/com.falt.daemon >/dev/null 2>&1; then
    echo "[*] Restarting com.falt.daemon to load new certificates..."
    launchctl kickstart -k system/com.falt.daemon
fi

echo "[+] FALT certificates refreshed and macOS System Keychain updated."
