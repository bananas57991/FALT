#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_root

# Verify dependencies
for cmd in python3 openssl git; do
    if ! command -v "${cmd}" >/dev/null 2>&1; then
        echo "Error: Required command '${cmd}' is not installed." >&2
        exit 1
    fi
done

# 1. Deploy repository to /opt/falt
if [[ -d "${INSTALL_DIR}/.git" ]]; then
    echo "[*] Updating existing repository in ${INSTALL_DIR}..."
    git -C "${INSTALL_DIR}" pull --ff-only
else
    echo "[*] Cloning FALT into ${INSTALL_DIR}..."
    rm -rf "${INSTALL_DIR}"
    git clone "${REPO_URL}" "${INSTALL_DIR}"
fi

# Ensure scripts inside /opt/falt are executable
find "${INSTALL_DIR}" -maxdepth 2 -name "*.sh" -exec chmod +x {} +

# 2. Configure /etc/hosts idempotently
if grep -Eq '^[[:space:]]*127\.0\.0\.1[[:space:]]+FALT([[:space:]]|$)' /etc/hosts; then
    echo "[*] /etc/hosts already contains FALT entry."
else
    echo "[*] Adding '127.0.0.1   FALT' to /etc/hosts..."
    printf '\n%s\n' "${HOSTS_ENTRY}" >> /etc/hosts
fi

# 3. Generate SSL certificate & apply system/browser trust
generate_certs
apply_trust

echo "[+] FALT base installation complete."
