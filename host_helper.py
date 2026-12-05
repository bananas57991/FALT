#!/usr/bin/env python3
"""
FALT Host Helper
Converts Unicode/Emoji hostnames into the ASCII-safe Host header format
sent by the FALT daemon, and generates starter Nginx/Apache config blocks.
"""

import urllib.parse
import sys


def encode_falt_hostname(raw_name: str) -> str:
    """
    Applies standard percent-encoding and strips '%' signs, matching
    the exact Host header format forwarded by falt_d.py.
    """
    # Keep standard unreserved URI characters untouched; percent-encode everything else
    percent_encoded = urllib.parse.quote(raw_name, safe="-_.~")
    return percent_encoded.replace("%", "")


def print_configs(raw_name: str, server_name: str, web_root: str = "/var/www/html"):
    print("\n" + "=" * 60)
    print(f"  Display Domain : {raw_name}")
    print(f"  Server Header  : {server_name}")
    print("=" * 60)

    if raw_name == server_name:
        print("\n[Info] Pure ASCII hostname detected — no encoding changes needed.")
    else:
        print("\n[Info] Unicode/Emoji detected — use the 'Server Header' above")
        print("       as your server_name / ServerName in Nginx or Apache.")

    print("\n--- Nginx Server Block Snippet ---")
    print(f"""server {{
    listen 80;
    listen [::]:80;
    server_name {server_name};

    root {web_root};
    index index.html index.htm;

    location / {{
        try_files $uri $uri/ =404;
    }}
}}""")

    print("\n--- Apache VirtualHost Snippet ---")
    print(f"""<VirtualHost *:80>
    ServerName {server_name}
    DocumentRoot {web_root}

    <Directory {web_root}>
        AllowOverride All
        Require all granted
    </Directory>
</VirtualHost>""")
    print("=" * 60 + "\n")


def main():
    print("=== FALT Host Configuration Helper ===")

    # Allow passing the hostname directly as a CLI argument or interactively
    if len(sys.argv) > 1:
        raw_name = sys.argv[1].strip()
    else:
        raw_name = input("Enter your desired FALT domain/name (e.g., 🎄 or Secret_Site): ").strip()

    if not raw_name:
        print("Error: Hostname cannot be empty.")
        sys.exit(1)

    web_root = "/var/www/html"
    if len(sys.argv) > 2:
        web_root = sys.argv[2].strip()
    elif len(sys.argv) == 1:
        custom_root = input("Enter web root directory [default: /var/www/html]: ").strip()
        if custom_root:
            web_root = custom_root

    server_name = encode_falt_hostname(raw_name)
    print_configs(raw_name, server_name, web_root)


if __name__ == "__main__":
    main()
