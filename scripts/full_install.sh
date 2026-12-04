#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

"${SCRIPT_DIR}/install.sh"
"${SCRIPT_DIR}/start_d.sh"

echo "[+] Full FALT installation complete. Daemon is live."
