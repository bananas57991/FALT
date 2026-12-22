# FALT Dynamic IP Link Updater (`falt_ip_update.py`)

`falt_ip_update.py` is a non-interactive CLI utility designed for FALT hosts running on dynamic IP addresses. It reads a JSON configuration file describing your hosted sites, automatically detects the host machine's current public IPv4 or IPv6 address, encodes updated FALT links, and writes them to a clean JSON output file ready to be served or fetched by external web pages.

## Features

- **Zero External Dependencies:** Uses only Python 3's standard library.
- **Automatic Public IP Detection:** Queries public IP endpoints (`ipify.org`, `icanhazip.com`, `ident.me`) with automatic fallback and per-run caching.
- **Dual-Stack Support:** Supports both IPv4 (`"IPv": 4`) and IPv6 (`"IPv": 6`) destinations within the same configuration file.
- **Exact Encoding Parity:** Matches the XOR + unpadded URL-safe Base64 encoding format used by `falt_encode.py` and `falt_d.py`, with percent-encoded Unicode/emoji suffixes.
- **Atomic File Writes:** Writes to a temporary file before replacing the target JSON so web servers or remote scripts never read a half-written file.

---

## Usage

Run the script from the command line with two arguments: the input configuration JSON path and the output links JSON path.

```bash
python3 falt_ip_update.py genlist.json linklist.json
```

---

## Configuration Format (`genlist.json`)

Create an input JSON file mapping a unique lookup key for each site to its connection parameters:

```json
{
  "tree": {
    "Name": "🎄",
    "IPv": 4,
    "Port": "50443",
    "SSL": 1
  },
  "test": {
    "Name": "FALT",
    "IPv": 4,
    "Port": "50443",
    "SSL": 1
  }
}
```

### Field Reference

| Field | Type | Description |
| :--- | :--- | :--- |
| **`Name`** | `string` | The FALT host/server name (supports standard ASCII as well as Unicode/emojis). Cannot contain spaces, `/`, or `\`. |
| **`IPv`** | `integer` | `4` to detect and encode the machine's public IPv4 address, or `6` for IPv6. *(Defaults to `4` if omitted.)* |
| **`Port`** | `string` or `int` | The destination port number (`1`–`65535`). |
| **`SSL`** | `int` or `bool` | `1` (or `true`) to generate an `https://` link; `0` (or `false`) for `http://`. *(Defaults to `1` if omitted.)* |

---

## Output Format (`linklist.json`)

When executed, `falt_ip_update.py` creates or overwrites the specified output file with a key-to-URL mapping:

```json
{
  "tree": "https://falt/inihFY8C.%F0%9F%8E%84",
  "test": "https://falt/Le6nhGK3.FALT"
}
```

This file can be hosted directly via Nginx/Apache (with appropriate CORS headers if fetched cross-origin) so external websites or directories can dynamically update their FALT links whenever your IP changes.

---

## Automating Updates with Cron

To keep `linklist.json` updated automatically, schedule the script using `cron`. For example, to check and refresh links every 15 minutes:

1. Open your crontab:
   ```bash
   crontab -e
   ```
2. Add the following line (adjusting paths to match your setup):
   ```cron
   */15 * * * * /usr/bin/python3 /path/to/FALT/falt_ip_update.py /path/to/genlist.json /var/www/html/linklist.json >/dev/null 2>&1
   ```
