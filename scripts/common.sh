#!/usr/bin/env bash
set -euo pipefail

INSTALL_DIR="/opt/falt"
REPO_URL="https://github.com/bananas57991/FALT.git"
CERT_DIR="${INSTALL_DIR}/certs"
CERT_FILE="${CERT_DIR}/falt.crt"
KEY_FILE="${CERT_DIR}/falt.key"
HOSTS_ENTRY="127.0.0.1   FALT"
SERVICE_NAME="falt"
TIMER_NAME="falt-refresh"

require_root() {
    if [[ "${EUID}" -ne 0 ]]; then
        echo "Error: Please run this script with sudo or as root." >&2
        exit 1
    fi
}

# Resolve the target non-root user for NSS browser stores (~/.mozilla, ~/.pki)
get_target_user_home() {
    local target_user="${SUDO_USER:-$USER}"
    getent passwd "${target_user}" | cut -d: -f6
}

# Sets TRUST_DIR and TRUST_UPDATE_CMD based on /etc/os-release
detect_distro_trust() {
    if [[ ! -f /etc/os-release ]]; then
        echo "Error: Cannot detect OS (/etc/os-release missing)." >&2
        exit 1
    fi

    # shellcheck source=/dev/null
    source /etc/os-release
    local distro_check="${ID:-} ${ID_LIKE:-}"

    if [[ "${distro_check}" =~ (debian|ubuntu|mint|pop|kali) ]]; then
        TRUST_DIR="/usr/local/share/ca-certificates"
        TRUST_UPDATE_CMD="update-ca-certificates"
        TRUST_CLEAN_CMD="update-ca-certificates --fresh"
    elif [[ "${distro_check}" =~ (fedora|rhel|centos|rocky|almalinux|nobara) ]]; then
        TRUST_DIR="/etc/pki/ca-trust/source/anchors"
        TRUST_UPDATE_CMD="update-ca-trust"
        TRUST_CLEAN_CMD="update-ca-trust"
    elif [[ "${distro_check}" =~ (arch|manjaro|endeavouros|steamos) ]]; then
        TRUST_DIR="/etc/ca-certificates/trust-source/anchors"
        TRUST_UPDATE_CMD="update-ca-trust"
        TRUST_CLEAN_CMD="update-ca-trust"
    elif [[ "${distro_check}" =~ (opensuse|suse|sles) ]]; then
        TRUST_DIR="/etc/pki/trust/anchors"
        TRUST_UPDATE_CMD="update-ca-certificates"
        TRUST_CLEAN_CMD="update-ca-certificates"
    else
        echo "Error: Unsupported distribution (${ID:-unknown})." >&2
        exit 1
    fi
}

generate_certs() {
    echo "[*] Generating 3072-bit RSA SSL certificate (valid 825 days)..."
    mkdir -p "${CERT_DIR}"
    chmod 700 "${CERT_DIR}"

    openssl req -x509 -newkey rsa:3072 \
        -keyout "${KEY_FILE}" \
        -out "${CERT_FILE}" \
        -sha256 -days 825 \
        -nodes \
        -subj "/CN=FALT" \
        -addext "subjectAltName=DNS:FALT" >/dev/null 2>&1

    chmod 600 "${KEY_FILE}"
    chmod 644 "${CERT_FILE}"
}

install_nss_trust() {
    if ! command -v certutil >/dev/null 2>&1; then
        echo "[!] 'certutil' (libnss3-tools / nss-tools) not found; skipping automatic Firefox/Chrome NSS trust."
        return 0
    fi

    local user_home
    user_home="$(get_target_user_home)"
    [[ -z "${user_home}" || ! -d "${user_home}" ]] && return 0

    echo "[*] Injecting FALT certificate into browser NSS databases..."
    # Chrome / Chromium / Brave / Edge (~/.pki/nssdb)
    if [[ -d "${user_home}/.pki/nssdb" ]]; then
        certutil -D -n "FALT Local Root" -d "sql:${user_home}/.pki/nssdb" >/dev/null 2>&1 || true
        certutil -A -n "FALT Local Root" -t "C,," -i "${CERT_FILE}" -d "sql:${user_home}/.pki/nssdb"
    fi

    # Firefox / LibreWolf profiles (~/.mozilla/firefox/*)
    if [[ -d "${user_home}/.mozilla/firefox" ]]; then
        for profile in "${user_home}/.mozilla/firefox/"*; do
            if [[ -f "${profile}/cert9.db" ]]; then
                certutil -D -n "FALT Local Root" -d "sql:${profile}" >/dev/null 2>&1 || true
                certutil -A -n "FALT Local Root" -t "C,," -i "${CERT_FILE}" -d "sql:${profile}"
            fi
        done
    fi
}

remove_nss_trust() {
    if ! command -v certutil >/dev/null 2>&1; then
        return 0
    fi

    local user_home
    user_home="$(get_target_user_home)"
    [[ -z "${user_home}" || ! -d "${user_home}" ]] && return 0

    echo "[*] Removing FALT certificate from browser NSS databases..."
    if [[ -d "${user_home}/.pki/nssdb" ]]; then
        certutil -D -n "FALT Local Root" -d "sql:${user_home}/.pki/nssdb" >/dev/null 2>&1 || true
    fi

    if [[ -d "${user_home}/.mozilla/firefox" ]]; then
        for profile in "${user_home}/.mozilla/firefox/"*; do
            if [[ -f "${profile}/cert9.db" ]]; then
                certutil -D -n "FALT Local Root" -d "sql:${profile}" >/dev/null 2>&1 || true
            fi
        done
    fi
}

apply_trust() {
    detect_distro_trust
    echo "[*] Installing certificate to ${TRUST_DIR}/falt.crt..."
    mkdir -p "${TRUST_DIR}"
    cp "${CERT_FILE}" "${TRUST_DIR}/falt.crt"
    ${TRUST_UPDATE_CMD}
    install_nss_trust
}

revoke_trust() {
    detect_distro_trust
    echo "[*] Removing certificate from ${TRUST_DIR}/falt.crt..."
    rm -f "${TRUST_DIR}/falt.crt"
    ${TRUST_CLEAN_CMD}
    remove_nss_trust
}
