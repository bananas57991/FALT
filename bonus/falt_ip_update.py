#!/usr/bin/env python3
"""
FALT Dynamic IP Link Updater
Reads a JSON site definition file, fetches the host's current public IPv4/IPv6
address, encodes FALT links matching falt_encode.py / falt_d.py, and writes
the resulting links to an output JSON file.

Usage:
    python3 falt_ip_update.py genlist.json linklist.json
"""

import argparse
import base64
import hashlib
import ipaddress
import json
import os
import socket
import sys
import tempfile
import urllib.error
import urllib.request
from contextlib import contextmanager
from urllib.parse import quote

UNRESERVED_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"

IPV4_ENDPOINTS = [
    "https://ipify.org",
    "https://icanhazip.com",
    "https://ident.me",
]

IPV6_ENDPOINTS = [
    "https://ipify.org",
    "https://icanhazip.com",
    "https://ident.me",
]


@contextmanager
def force_address_family(family: int):
    """Temporarily restrict socket.getaddrinfo to IPv4 (AF_INET) or IPv6 (AF_INET6)."""
    orig_getaddrinfo = socket.getaddrinfo

    def filtered_getaddrinfo(host, port, fam=0, type=0, proto=0, flags=0):
        return orig_getaddrinfo(host, port, family, type, proto, flags)

    socket.getaddrinfo = filtered_getaddrinfo
    try:
        yield
    finally:
        socket.getaddrinfo = orig_getaddrinfo


def domain_hash(encoded_domain: str) -> bytes:
    """Return the first 18 bytes of the SHA-1 digest of the percent-encoded domain."""
    return hashlib.sha1(encoded_domain.encode("utf-8")).digest()[:18]


def encode_destination(
    domain_name: str, ip_obj: ipaddress.IPv4Address | ipaddress.IPv6Address, port: int
) -> tuple[str, str]:
    """
    Return (url_safe_base64_prefix, percent_encoded_domain) matching falt_encode.py.
    """
    address_bytes = ip_obj.packed
    port_bytes = port.to_bytes(2, byteorder="big")
    ip_port_bytes = address_bytes + port_bytes

    encoded_domain = quote(domain_name, safe=UNRESERVED_CHARS)

    mask = domain_hash(encoded_domain)
    xor_result = bytes(
        data_byte ^ mask_byte for data_byte, mask_byte in zip(ip_port_bytes, mask)
    )

    prefix = base64.urlsafe_b64encode(xor_result).decode("ascii").rstrip("=")
    return prefix, encoded_domain


def fetch_public_ip(
    ip_version: int, timeout: int = 8
) -> ipaddress.IPv4Address | ipaddress.IPv6Address:
    """Query public IP lookup endpoints for IPv4 (4) or IPv6 (6)."""
    if ip_version == 4:
        endpoints = IPV4_ENDPOINTS
        expected_type = ipaddress.IPv4Address
        family = socket.AF_INET
    elif ip_version == 6:
        endpoints = IPV6_ENDPOINTS
        expected_type = ipaddress.IPv6Address
        family = socket.AF_INET6
    else:
        raise ValueError(f"Unsupported IP version '{ip_version}'. Must be 4 or 6.")

    last_error = None
    with force_address_family(family):
        for url in endpoints:
            try:
                req = urllib.request.Request(
                    url, headers={"User-Agent": "FALT-IP-Updater/1.0"}
                )
                with urllib.request.urlopen(req, timeout=timeout) as resp:
                    raw_ip = resp.read().decode("utf-8").strip()
                    parsed = ipaddress.ip_address(raw_ip)
                    if not isinstance(parsed, expected_type):
                        raise ValueError(
                            f"Endpoint {url} returned IPv{parsed.version} instead of IPv{ip_version}"
                        )
                    return parsed
            except (urllib.error.URLError, TimeoutError, ValueError, OSError) as exc:
                last_error = exc
                continue

    raise RuntimeError(
        f"Failed to determine public IPv{ip_version} address: {last_error}"
    )


def validate_domain(domain: str, entry_key: str) -> str:
    domain = domain.strip()
    if not domain:
        raise ValueError(f"[{entry_key}] 'Name' cannot be empty.")
    if any(ch.isspace() for ch in domain) or "/" in domain or "\\" in domain:
        raise ValueError(f"[{entry_key}] 'Name' cannot contain whitespace, '/' or '\\'.")
    return domain


def validate_port(raw_port, entry_key: str) -> int:
    try:
        port = int(str(raw_port).strip(), 10)
    except (ValueError, TypeError) as exc:
        raise ValueError(f"[{entry_key}] Invalid 'Port': {raw_port}") from exc

    if not 1 <= port <= 65535:
        raise ValueError(
            f"[{entry_key}] 'Port' must be between 1 and 65535 (got {port})."
        )
    return port


def parse_ssl(raw_ssl, entry_key: str) -> bool:
    if isinstance(raw_ssl, bool):
        return raw_ssl
    if isinstance(raw_ssl, int) and raw_ssl in (0, 1):
        return bool(raw_ssl)
    if isinstance(raw_ssl, str):
        val = raw_ssl.strip().lower()
        if val in ("1", "true", "y", "yes"):
            return True
        if val in ("0", "false", "n", "no"):
            return False
    raise ValueError(
        f"[{entry_key}] Invalid 'SSL' value: {raw_ssl!r} (expected 1/0 or true/false)."
    )


def write_json_atomic(output_path: str, payload: dict) -> None:
    """Write JSON to a temp file in the same directory and atomically rename it."""
    out_dir = os.path.dirname(os.path.abspath(output_path)) or "."
    os.makedirs(out_dir, exist_ok=True)

    fd, tmp_path = tempfile.mkstemp(prefix=".falt_tmp_", suffix=".json", dir=out_dir)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(payload, f, indent=2, ensure_ascii=False)
            f.write("\n")
        os.replace(tmp_path, output_path)
    except Exception:
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)
        raise


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Generate updated FALT links from a JSON config using the host's current public IP."
    )
    parser.add_argument(
        "input_json", help="Path to input configuration JSON (e.g., genlist.json)"
    )
    parser.add_argument(
        "output_json", help="Path to output links JSON (e.g., linklist.json)"
    )
    args = parser.parse_args()

    try:
        with open(args.input_json, "r", encoding="utf-8") as f:
            sites = json.load(f)
    except FileNotFoundError:
        print(f"Error: Input file '{args.input_json}' not found.", file=sys.stderr)
        sys.exit(1)
    except json.JSONDecodeError as exc:
        print(f"Error: Failed to parse '{args.input_json}': {exc}", file=sys.stderr)
        sys.exit(1)

    if not isinstance(sites, dict):
        print(
            "Error: Root of input JSON must be an object mapping keys to site configs.",
            file=sys.stderr,
        )
        sys.exit(1)

    ip_cache: dict[int, ipaddress.IPv4Address | ipaddress.IPv6Address] = {}
    output_links: dict[str, str] = {}

    try:
        for key, cfg in sites.items():
            if not isinstance(cfg, dict):
                raise ValueError(f"[{key}] Entry must be a JSON object.")

            domain = validate_domain(str(cfg.get("Name", "")), key)
            port = validate_port(cfg.get("Port"), key)
            use_ssl = parse_ssl(cfg.get("SSL", 1), key)

            try:
                ipv = int(cfg.get("IPv", 4))
            except (ValueError, TypeError) as exc:
                raise ValueError(
                    f"[{key}] Invalid 'IPv' value: {cfg.get('IPv')!r}"
                ) from exc

            if ipv not in ip_cache:
                ip_cache[ipv] = fetch_public_ip(ipv)

            prefix, encoded_domain = encode_destination(domain, ip_cache[ipv], port)
            scheme = "https" if use_ssl else "http"
            output_links[key] = f"{scheme}://falt/{prefix}.{encoded_domain}"

    except (ValueError, RuntimeError) as exc:
        print(f"Error: {exc}", file=sys.stderr)
        sys.exit(1)

    write_json_atomic(args.output_json, output_links)
    print(f"Successfully updated {len(output_links)} FALT link(s) -> {args.output_json}")


if __name__ == "__main__":
    main()
