# FALT: The Free Alternative

FALT is a decentralized, pseudo-DNS overlay architecture designed to facilitate true censorship resistance, tracking resistance, and sovereign web self-hosting. 

By eliminating reliance on centralized registries (like ICANN) and standard DNS lookups, FALT enables digital creators to host unlisted, named servers hidden behind dynamic residential IP addresses. Websites are accessed via encoded links that route traffic directly through a local loopback daemon, making the server destination invisible to mass public indexers.

## Who is it for?

Students, researchers, developers, hobbyists, home-labs, decentralization projects, alt-tech explorers, networking researchers and engineers, short-term private websites, and the random weirdness that gives the internet its charm.

## How It Works

Traditional links rely on a public DNS hierarchy to resolve a name to an IP address. FALT routes traffic by encoding the network destination directly inside the URL path footprint:

```
http://FALT/[prefix].domain/path/page
```

1. **Local Interception:** The operating system host file routes any request directed to `FALT` directly to a local background daemon running on port 80.
2. **Payload Extraction:** The daemon buffers the HTTP request and extracts the full `[prefix].domain` string layout.
3. **Decoding Location Data:** The daemon passes the string into a decoding module (`faltlink_dual_decoder_v2.py`) which translates the encoded text into a live IPv4 or IPv6 target endpoint.
4. **Header Swapping & Proxying:** The daemon rewrites the HTTP `Host:` header to pass only the clean destination domain text (e.g., `Host: Secret_Site`). It then opens a raw asynchronous TCP tunnel to forward the traffic directly to the host's server.

## System-Wide Compatibility (Not Just Web Browsers)

FALT is not a browser extension, nor is it limited to web browsing. It functions at the operating-system level, allowing any compatible network traffic originating from across the system to take advantage of FALT routing.

Because FALT works by leveraging the operating system's local hostname resolution and a background proxy daemon, applications do not need to know anything about FALT. They simply make their normal network requests, and the operating system directs applicable traffic through the local FALT daemon.

This means FALT can work with more than just traditional web browsers. Command-line utilities and other applications can use it too, including tools such as curl, as well as other network utilities where their underlying connection behavior is compatible with FALT's routing mechanism.

**FALT isn't a browser feature. It's a system-wide networking capability.**

## Key Features

* **Zero Registry Footprint:** No domain purchases, registration records, or WHOIS database paper trails.
* **Nginx/Apache Compatibility:** Automated header translation ensures that target destinations can multiplex thousands of private virtual site hosts safely behind a single dynamic IP address.
* **Ephemeral Security:** Because residential network ranges change periodically, links decay naturally, significantly reducing the long-term targeted attack window.
* **Stateless Client:** The loopback daemon requires no centralized tracking nodes or proxy servers; it runs fully peer-to-peer on the local machine.

## Points of Caution

* ANYBODY can create a named server with ANY name and malicious actors could create a false duplicate.  Please be cautious and only visit links from people you trust.
* While technically possible, the probability of a legitimate company using FALT for anything front-facing is effectively zero.
* While it is possible to reach conventionally registered domains through FALT, it is advised you do not do this as the encoded prefix is not human-readable and you may inadvertently reach a phishing site.

---

## Deployment Instructions

FALT includes a suite of cross-distribution helper scripts that automate installation, local host routing, SSL certificate generation, system/browser trust configuration, and background `systemd` service management across **Debian/Ubuntu**, **Fedora/RHEL**, **Arch Linux**, and **openSUSE**.

### Prerequisites

Ensure `git`, `python3`, and `openssl` are installed on your system. 

To enable automatic SSL certificate trust injection for **Firefox, Chrome, Brave, and Chromium** (in addition to the OS trust store), also install the NSS database utility (`certutil`):

* **Debian / Ubuntu / Mint:**
  ```bash
  sudo apt update
  sudo apt install -y git python3 openssl libnss3-tools
  ```
* **Fedora / Nobara / RHEL:**
  ```bash
  sudo dnf install -y git python3 openssl nss-tools
  ```
* **Arch / Manjaro / SteamOS:**
  ```bash
  sudo pacman -S --needed git python openssl nss
  ```
* **openSUSE:**
  ```bash
  sudo zypper install -y git python3 openssl mozilla-nss-tools
  ```

*(Note: If you omit the `nss` / `certutil` package, the installer will still configure OS-level trust for CLI tools like `curl`, though you may need to manually accept or import `/opt/falt/certs/falt.crt` in Firefox.)*

---

### Automated Installation (Recommended)

Clone the repository and run one of the automated setup scripts. All files will be deployed to `/opt/falt`:

```bash
git clone https://github.com/bananas57991/FALT.git
cd FALT/scripts
chmod +x *.sh
```

Choose the setup mode that fits your workflow:

#### Option A: Full Install + Auto-Renewing Certificates (Recommended)
Installs FALT to `/opt/falt`, configures `/etc/hosts`, generates SSL certificates, applies system and browser trust, starts the background daemon on boot, and creates a `systemd` timer to automatically refresh certificates every 6 months:
```bash
sudo ./full_auto.sh
```

#### Option B: Full Install (Manual Certificate Renewal)
Performs the complete setup and starts the background daemon on boot, without scheduling automatic certificate renewal:
```bash
sudo ./full_install.sh
```

---

### Management & Helper Scripts

Once installed, you can manage the FALT daemon, certificates, and installation from `/opt/falt/scripts/`:

| Script | Description |
| :--- | :--- |
| `sudo ./install.sh` | Clones/updates `/opt/falt`, adds `127.0.0.1   FALT` to `/etc/hosts`, generates `falt.crt`/`falt.key`, and configures OS + browser trust without starting the daemon. |
| `sudo ./start_d.sh` | Creates and enables the `falt.service` `systemd` unit so the daemon runs automatically on boot. |
| `sudo ./kill_d.sh` | Stops the background daemon and removes `falt.service` from startup. |
| `sudo ./fresh.sh` | Deletes existing certificates, generates a fresh `falt.crt`/`falt.key` pair, updates OS + browser trust, and restarts the daemon if active. |
| `sudo ./uninstall.sh` | Completely removes FALT: stops the daemon, deletes timers, revokes OS + browser trust, cleans `/etc/hosts`, and deletes `/opt/falt`. |

---

### Manual Deployment (Alternative)

If you prefer not to use the helper scripts or are running a non-`systemd` Linux distribution:

1. **Clone the repository:**
   ```bash
   sudo git clone https://github.com/bananas57991/FALT.git /opt/falt
   cd /opt/falt
   ```

2. **Add the loopback host entry:**
   ```bash
   echo "127.0.0.1   FALT" | sudo tee -a /etc/hosts
   ```

3. **Generate the SSL certificate and key:**
   ```bash
   sudo mkdir -p /opt/falt/certs
   sudo openssl req -x509 -newkey rsa:3072 \
     -keyout /opt/falt/certs/falt.key \
     -out /opt/falt/certs/falt.crt \
     -sha256 -days 825 \
     -nodes \
     -subj "/CN=FALT" \
     -addext "subjectAltName=DNS:FALT"
   ```

4. **Add the certificate to your OS trust store:**
   * **Debian / Ubuntu:**
     ```bash
     sudo cp /opt/falt/certs/falt.crt /usr/local/share/ca-certificates/falt.crt
     sudo update-ca-certificates
     ```
   * **Fedora / RHEL:**
     ```bash
     sudo cp /opt/falt/certs/falt.crt /etc/pki/ca-trust/source/anchors/
     sudo update-ca-trust
     ```
   * **Arch Linux:**
     ```bash
     sudo cp /opt/falt/certs/falt.crt /etc/ca-certificates/trust-source/anchors/
     sudo update-ca-trust
     ```
   * **openSUSE:**
     ```bash
     sudo cp /opt/falt/certs/falt.crt /etc/pki/trust/anchors/
     sudo update-ca-certificates
     ```

5. **Launch the FALT Proxy Daemon:**
   ```bash
   sudo python3 /opt/falt/falt_d.py --certfile /opt/falt/certs/falt.crt --keyfile /opt/falt/certs/falt.key
   ```

   Upon a successful launch, the terminal will report:
   ```text
   2026-12-02 19:02:24,814 - INFO - FALT HTTP listener active on 127.0.0.1:80
   2026-12-02 19:02:24,815 - INFO - FALT HTTPS listener active on 127.0.0.1:443
   ```

---

### Accessing FALT Addresses

Open your web browser (restart it first if it was open during certificate installation) and enter a FALT URL:

* **Sample IPv4 link:** `http://falt/aUqN6Mzh.test` — routes to `[test]` at `192.0.2.13:80` over HTTP.
* **Sample IPv6 link:** `https://falt/iUuCXcyxm6YcTAhz05HplJhU.test` — routes to `[test]` at `[2001:db8::13]:123` over HTTPS.

The daemon intercepts the request, decodes the target endpoint, rewrites the `Host:` header, and tunnels your traffic directly to the destination server.

---

## Deployment Instructions (macOS & Windows)

FALT includes automated setup scripts for **macOS** and **Windows** to handle local host redirection, SSL certificate generation and trusting, and background daemon registration.

### macOS Installation

* **Prerequisites:** Command Line Tools (`git`, `python3`, `openssl`).
* **Automated Setup:** Clone the repository and execute the installer script with `sudo` from the `scripts` directory:
  * *Recommended (Auto-renewing certificates):* `sudo ./Install-FALT-macOS.sh --auto-renew`
  * *Manual renewal:* `sudo ./Install-FALT-macOS.sh`
* **Management Scripts:**
  * `sudo /opt/falt/scripts/Refresh-FALT-macOS.sh` — Regenerates certificates, updates System Keychain, and restarts the daemon.
  * `sudo /opt/falt/scripts/Uninstall-FALT-macOS.sh` — Unloads jobs, removes keychain trust, cleans `/etc/hosts`, and deletes `/opt/falt`.
* **Browser Note:** Safari, Chrome, and Brave automatically trust system certificates. For **Firefox**, enable `security.enterprise_roots.enabled = true` in `about:config` or manually import `/opt/falt/certs/falt.crt`.

---

### Windows Installation

* **Prerequisites:** Python 3 (added to `PATH`) and Git for Windows.
* **Automated Setup:** Open **PowerShell as Administrator**, clone the repository, and run the installer from `scripts`:
  * *Recommended (Auto-renewing certificates):* `powershell -ExecutionPolicy Bypass -File .\Install-FALT.ps1 -AutoRenew`
  * *Manual renewal:* `powershell -ExecutionPolicy Bypass -File .\Install-FALT.ps1`
* **Management Scripts (Run as Administrator):**
  * `powershell -ExecutionPolicy Bypass -File C:\ProgramData\FALT\scripts\Refresh-FALT.ps1` — Rotates certificates and restarts the scheduled task.
  * `powershell -ExecutionPolicy Bypass -File C:\ProgramData\FALT\scripts\Uninstall-FALT.ps1` — Removes scheduled tasks, revokes trust, cleans `hosts`, and deletes data.
* **Browser Note:** Edge, Chrome, and Brave use the Windows Trusted Root store automatically. For **Firefox**, enable `security.enterprise_roots.enabled = true` or import `C:\ProgramData\FALT\certs\falt.crt`. Ensure ports `80` and `443` are free.

---

## How to generate a FALT link to share

Download falt_encode.py from the repository and run the following command

`python3 falt_encode.py`

follow the instructions prompted by the script.
If using SSL, change the generated link from http to https.

---

## - Notice to Hosts

To use unicode in your host name, simply apply standard percent-encoding and strip the percentage signs.  That is the hostname the FALT daemon will send to the nginx/apache server.  You can use host_helper.py to take any desired domain/hostname (including emojis, Unicode characters, or standard ASCII), generates the exact Host: / server_name string that falt_d.py sends to the backend web server, and outputs ready-to-paste Nginx and Apache virtual host snippets.

---

> ### - Legal Disclaimer
> 
> This software, FALT, is provided as a tool for educational, experimental, and developmental purposes only. It is intended to be used by students, developers, coders, and hobbyists for legitimate activities such as hosting class projects, sandbox testing, showcasing website demonstrations, and more.
>
> Limitations of Liability: The developer of FALT disclaims any liability for damages or losses resulting from the use or misuse of this software. Users assume full responsibility for their actions and any consequences arising from the use of FALT.
> 
> Intended Use: FALT is not designed to provide anonymity or to be used for illegal activities. While it offers certain privacy features, it does not obscure users' IP addresses from authorities. FALT is best for non-commercial use where having a publicly recognized domain is unnecessary.  Users are advised to comply with all applicable laws and regulations when using this software.
> 
> No Warranty: FALT is provided "as is," without warranty of any kind, express or implied, including but not limited to the warranties of merchantability, fitness for a particular purpose, and non-infringement. The developer makes no representations or guarantees regarding the functionality or security of the software.
> 
> User Responsibility: Users are responsible for ensuring that their use of FALT complies with all applicable laws and regulations. The developer encourages users to engage with the software ethically and responsibly.
> 
> By using FALT, you acknowledge that you have read, understood, and agree to this disclaimer.
