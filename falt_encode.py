#!/usr/bin/env python3
"""
FALT Link Encoder
A friendlier replacement for faltlink_dual_encoder_v1.py.

The encoding format is intentionally kept compatible with
faltlink_dual_decoder_v2.py:
    base64( SHA1(domain_name)[:18] XOR packed_ip_and_port ) + "." + domain_name

IPv4 destinations use 6 bytes (4 address bytes + 2 port bytes).
IPv6 destinations use 18 bytes (16 address bytes + 2 port bytes).
"""

import base64
import hashlib
import ipaddress
import re
import sys
from urllib.parse import quote


def prompt_domain_name():
    while True:
        domain = input("Domain name: ").strip()
        if not domain:
            print("Please enter a domain name.")
            continue

        # The domain is carried as the text after the first dot in the payload.
        # Disallow URL/path separators and whitespace, which would break the link.
        if any(ch.isspace() for ch in domain) or "/" in domain or "\\" in domain:
            print("Domain names cannot contain whitespace, '/' or '\\'.")
            continue

        return domain


def normalize_ip_address(raw_address):
    """Validate and normalize an IPv4 or IPv6 address.

    Recoverable input cleanup:
      - surrounding whitespace is removed
      - square brackets around IPv6 literals are removed
      - IPv4 octets with leading zeroes are normalized as decimal
    """
    address = raw_address.strip()

    if not address:
        raise ValueError("IP address cannot be empty.")

    # Accept the common URL-style bracketed IPv6 form: [2001:db8::1]
    if address.startswith("[") and address.endswith("]"):
        address = address[1:-1].strip()

    # IPv6 zone/scope identifiers are machine/interface-specific and are not
    # suitable for a portable FALT destination link.
    if "%" in address:
        raise ValueError(
            "IPv6 zone identifiers (the part after '%') are not supported. "
            "Enter the address without a scope identifier."
        )

    # ipaddress deliberately rejects IPv4 octets with leading zeroes.
    # Since this tool asks for an IP (not an ambiguous integer format), treat
    # each dotted component as decimal and normalize it if it is otherwise valid.
    if re.fullmatch(r"[0-9.]+", address) and address.count(".") == 3:
        octets = address.split(".")
        if all(octet != "" and octet.isdigit() for octet in octets):
            values = [int(octet, 10) for octet in octets]
            if all(0 <= value <= 255 for value in values):
                address = ".".join(str(value) for value in values)

    try:
        parsed = ipaddress.ip_address(address)
    except ValueError as exc:
        raise ValueError(f"'{raw_address}' is not a valid IPv4 or IPv6 address.") from exc

    return parsed


def prompt_ip_address():
    while True:
        raw = input("IP Address: ")
        try:
            parsed = normalize_ip_address(raw)
            return parsed
        except ValueError as exc:
            print(f"Invalid IP address: {exc}")
            print("Please try again.")


def prompt_port_number():
    while True:
        raw = input("Port Number: ").strip()
        try:
            port = int(raw, 10)
        except ValueError:
            print("Port must be a whole number between 1 and 65535.")
            continue

        if not 1 <= port <= 65535:
            print("Port must be between 1 and 65535.")
            continue

        return port


def prompt_ssl():
    while True:
        answer = input("SSL? (y/n): ").strip().lower()

        if answer in ("y", "yes"):
            return True
        elif answer in ("n", "no"):
            return False

        print("Please enter y or n.")


def domain_hash(domain_name):
    return hashlib.sha1(domain_name.encode("utf-8")).digest()[:18]


def encode_destination(domain_name, ip_address, port):
    """Return the decoder-compatible, unpadded Base64 payload."""
    address_bytes = ip_address.packed
    port_bytes = port.to_bytes(2, byteorder="big")
    ip_port_bytes = address_bytes + port_bytes

    encoded_domain = quote(
        domain_name,
        safe="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    mask = domain_hash(encoded_domain)
    xor_result = bytes(data_byte ^ mask_byte
                       for data_byte, mask_byte in zip(ip_port_bytes, mask))

    # URL-safe Base64 avoids "/" and "+" characters in the URL path.\n    # The decoder will need a matching URL-safe Base64 update later.
    return base64.urlsafe_b64encode(xor_result).decode("ascii").rstrip("=")


def main():
    print("=" * 40)
    print("           FALT LINK ENCODER")
    print("=" * 40)
    print()

    domain_name = prompt_domain_name()
    ip_address = prompt_ip_address()

    if isinstance(ip_address, ipaddress.IPv4Address):
        address_type = "IPv4"
        normalized_address = str(ip_address)
    else:
        address_type = "IPv6"
        normalized_address = ip_address.exploded

    print()
    print(f"Detected address type: {address_type}")
    print(f"Normalized address:    {normalized_address}")
    print()

    port = prompt_port_number()
    use_ssl = prompt_ssl()

    print()
    print("Encoding destination...")

    prefix = encode_destination(domain_name, ip_address, port)
    scheme = "https" if use_ssl else "http"
    falt_link = f"{scheme}://FALT/{prefix}.{domain_name}"

    print()
    print("=" * 40)
    print("          FALT LINK GENERATED")
    print("=" * 40)
    print()
    print(falt_link)
    print()

    print("")


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, EOFError):
        print("\nEncoder cancelled.")
        sys.exit(1)
