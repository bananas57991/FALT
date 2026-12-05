#!/usr/bin/env python3
"""
FALT daemon: HTTP/HTTPS front end, URL-safe FALT decoder, and TCP proxy.

HTTP:
    Listens on 127.0.0.1:80 by default.

HTTPS:
    Optional listener on 127.0.0.1:443. Enable it with a certificate and key:
        sudo python3 falt_d.py --certfile falt-local.crt --keyfile falt-local.key

    The certificate must be trusted by the client device and valid for the
    hostname used in the URL (FALT). This listener terminates client TLS, then
    opens a separate TLS connection to destinations on target port.

FALT payload format:
    urlsafe_base64( SHA1(domain)[:18] XOR packed_ip_and_port ) + "." + domain

IPv4 payloads decode to 6 bytes; IPv6 payloads decode to 18 bytes.
"""

import argparse
import asyncio
import base64
import hashlib
import ipaddress
import logging
import re
import ssl
import sys
from urllib.parse import urlsplit
from urllib.parse import unquote
import unicodedata


LISTEN_HOST = "127.0.0.1"
HTTP_PORT = 80
HTTPS_PORT = 443
MAX_HEADER_BYTES = 65536
READ_CHUNK_SIZE = 8192

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s - %(levelname)s - %(message)s",
)


def domain_hash(domain_name: str) -> bytes:
    return hashlib.sha1(domain_name.encode("utf-8")).digest()[:18]


def base64_to_bin(base64_string: str) -> bytes:
    """Decode unpadded URL-safe Base64 and reject malformed payloads."""
    if not base64_string:
        raise ValueError("Missing encoded destination prefix.")

    # The encoder strips padding. Restore it for Python's decoder.
    padded = base64_string + "=" * ((4 - len(base64_string) % 4) % 4)

    try:
        return base64.b64decode(
            padded.encode("ascii"),
            altchars=b"-_",
            validate=True,
        )
    except (ValueError, UnicodeEncodeError) as exc:
        raise ValueError("Prefix is not valid URL-safe Base64.") from exc


def xor_bytes(left: bytes, right: bytes) -> bytes:
    if len(left) != len(right):
        raise ValueError("Decoded payload has an unexpected byte length.")
    return bytes(a ^ b for a, b in zip(left, right))


def bin_to_ip_port(byte_data: bytes) -> tuple[str, int]:
    if len(byte_data) == 6:
        address = ipaddress.IPv4Address(byte_data[:4])
        port_bytes = byte_data[4:6]
    elif len(byte_data) == 18:
        address = ipaddress.IPv6Address(byte_data[:16])
        port_bytes = byte_data[16:18]
    else:
        raise ValueError(
            "Decoded destination must contain 6 bytes (IPv4) "
            "or 18 bytes (IPv6)."
        )

    port = int.from_bytes(port_bytes, byteorder="big")
    if not 1 <= port <= 65535:
        raise ValueError(f"Decoded destination contains invalid port {port}.")
    return str(address), port


def decode(encoded_string: str) -> tuple[str, int, str]:
    """Decode '<urlsafe-base64>.<percent-encoded-domain>' into IP, port, and domain."""
    try:
        base64_part, encoded_domain = encoded_string.split(".", 1)
    except ValueError as exc:
        raise ValueError(
            "FALT address must have the form prefix.domain."
        ) from exc

    if not base64_part or not encoded_domain:
        raise ValueError(
            "FALT address is missing its prefix or domain name."
        )

    # Recover the original Unicode domain for upstream processing.
    try:
        domain_name = unquote(
            encoded_domain,
            encoding="utf-8",
            errors="strict",
        )
    except UnicodeDecodeError as exc:
        raise ValueError(
            "FALT domain contains invalid UTF-8 encoding."
        ) from exc

    if (
        not domain_name
        or any(
            char.isspace() or unicodedata.category(char).startswith("C")
            for char in domain_name
        )
    ):
        raise ValueError("FALT domain contains unsupported characters.")

    domain_for_upstream = encoded_domain.replace("%", "")
    encoded_bytes = base64_to_bin(base64_part)

    # IMPORTANT: Hash the percent-encoded domain, not the decoded Unicode.
    mask = domain_hash(encoded_domain)

    if len(encoded_bytes) not in (6, 18):
        raise ValueError(
            "FALT prefix decoded to an unsupported destination size."
        )

    decoded_bytes = xor_bytes(
        encoded_bytes,
        mask[:len(encoded_bytes)]
    )

    remote_ip, remote_port = bin_to_ip_port(decoded_bytes)

    return remote_ip, remote_port, domain_name, domain_for_upstream


def parse_request_target(target: str) -> tuple[str, str]:
    """Return the FALT payload path segment and the remaining upstream path."""
    parsed = urlsplit(target)
    path_segments = [segment for segment in parsed.path.split("/") if segment]

    if not path_segments:
        raise ValueError("Missing FALT payload in request path.")

    # Decode percent-encoded UTF-8 characters in the FALT address.
    try:
        payload = path_segments[0]
    except UnicodeDecodeError as exc:
        raise ValueError(
            "FALT URL contains invalid UTF-8 encoding."
        ) from exc

    if "." not in payload:
        raise ValueError("First path segment is not a FALT payload.")

    # Preserve query strings when forwarding to the destination.
    clean_path = "/" + "/".join(path_segments[1:])
    if parsed.query:
        clean_path += "?" + parsed.query

    return payload, clean_path

    # Preserve query strings when forwarding to the destination.
    clean_path = "/" + "/".join(path_segments[1:])
    if parsed.query:
        clean_path += "?" + parsed.query
    return payload, clean_path


async def read_http_headers(
    reader: asyncio.StreamReader,
) -> tuple[bytes, bytes]:
    """Read through CRLFCRLF and preserve any body bytes already received."""
    data = bytearray()
    marker = b"\r\n\r\n"

    while marker not in data:
        chunk = await reader.read(READ_CHUNK_SIZE)
        if not chunk:
            break
        data.extend(chunk)
        if len(data) > MAX_HEADER_BYTES:
            raise ValueError("HTTP headers exceed the configured size limit.")

    if marker not in data:
        raise ValueError("Incomplete HTTP request headers.")

    header_end = data.index(marker) + len(marker)
    return bytes(data[:header_end]), bytes(data[header_end:])


def build_upstream_headers(
    header_block: bytes,
    clean_path: str,
    clean_domain: str,
    domain_for_upstream: str,
) -> bytes:
    try:
        header_text = header_block.decode("iso-8859-1")
    except UnicodeDecodeError as exc:
        raise ValueError("Could not decode HTTP request headers.") from exc

    lines = header_text.split("\r\n")
    request_parts = lines[0].split()
    if len(request_parts) != 3:
        raise ValueError("Malformed HTTP request line.")

    method, _old_target, http_version = request_parts
    output = [f"{method} {clean_path} {http_version}", f"Host: {domain_for_upstream}"]

    for line in lines[1:]:
        if not line:
            continue
        if line.lower().startswith("host:"):
            continue
        # Avoid forwarding hop-by-hop connection management headers.
        header_name = line.split(":", 1)[0].strip().lower()
        if header_name in {
            "connection",
            "proxy-connection",
            "keep-alive",
            "upgrade",
        }:
            continue
        output.append(line)

    output.extend(["Connection: close", "", ""])
    return "\r\n".join(output).encode("iso-8859-1")


def make_upstream_ssl_context() -> ssl.SSLContext:
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.check_hostname = False
    context.verify_mode = ssl.CERT_NONE
    return context

async def pipe(
    source: asyncio.StreamReader,
    destination: asyncio.StreamWriter,
) -> None:
    try:
        while True:
            data = await source.read(READ_CHUNK_SIZE)
            if not data:
                break
            destination.write(data)
            await destination.drain()
    except (ConnectionError, asyncio.CancelledError):
        pass


async def handle_falt_request(
    client_reader: asyncio.StreamReader,
    client_writer: asyncio.StreamWriter,
    upstream_ssl_context: ssl.SSLContext,
) -> None:
    remote_writer = None
    peer = client_writer.get_extra_info("peername")

    try:
        header_block, initial_body = await read_http_headers(client_reader)
        request_line = header_block.split(b"\r\n", 1)[0].decode(
            "iso-8859-1", errors="replace"
        )
        request_parts = request_line.split()
        if len(request_parts) != 3:
            raise ValueError("Malformed HTTP request line.")

        _method, request_target, _http_version = request_parts
        payload, clean_path = parse_request_target(request_target)
        remote_ip, remote_port, clean_domain, upstream_domain = decode(payload)

        logging.info(
            "FALT request from %s -> %s:%d (Host: %s)",
            peer,
            remote_ip,
            remote_port,
            clean_domain,
        )

        incoming_tls = client_writer.get_extra_info("ssl_object") is not None
        upstream_tls = incoming_tls
        remote_reader, remote_writer = await asyncio.open_connection(
            remote_ip,
            remote_port,
            ssl=upstream_ssl_context if upstream_tls else None,
            server_hostname=upstream_domain if upstream_tls else None,
        )

        upstream_headers = build_upstream_headers(
            header_block,
            clean_path,
            clean_domain,
            upstream_domain,
        )
        logging.info("UPSTREAM HOST HEADER: %s", upstream_domain)
        remote_writer.write(upstream_headers)
        if initial_body:
            remote_writer.write(initial_body)
        await remote_writer.drain()

        # Relay response and any subsequent request-body bytes until either
        # side closes. The upstream request uses Connection: close.
        async def client_to_remote():
            try:
                if not initial_body:
                    pass
                while True:
                    data = await client_reader.read(READ_CHUNK_SIZE)
                    if not data:
                        break
                    remote_writer.write(data)
                    await remote_writer.drain()
            except (ConnectionError, asyncio.CancelledError):
                pass
            finally:
                if remote_writer and not remote_writer.is_closing():
                    remote_writer.close()

        async def remote_to_client():
            try:
                while True:
                    data = await remote_reader.read(READ_CHUNK_SIZE)
                    if not data:
                        break
                    client_writer.write(data)
                    await client_writer.drain()
            except (ConnectionError, asyncio.CancelledError):
                pass
            finally:
                if not client_writer.is_closing():
                    client_writer.close()

        await asyncio.gather(client_to_remote(), remote_to_client())

    except ValueError as exc:
        logging.warning("Rejected request from %s: %s", peer, exc)
        await send_error(client_writer, 400, "Bad Request", str(exc))
    except ssl.SSLCertVerificationError as exc:
        logging.error("Upstream TLS certificate verification failed: %s", exc)
        await send_error(
            client_writer,
            502,
            "Bad Gateway",
            "Upstream TLS certificate verification failed.",
        )
    except (OSError, ssl.SSLError) as exc:
        logging.error("Could not connect to FALT destination: %s", exc)
        await send_error(client_writer, 502, "Bad Gateway", "Destination connection failed.")
    except Exception:
        logging.exception("Unexpected FALT proxy error")
        await send_error(client_writer, 500, "Internal Server Error", "FALT proxy error.")
    finally:
        if remote_writer is not None and not remote_writer.is_closing():
            remote_writer.close()
            try:
                await remote_writer.wait_closed()
            except (ConnectionError, ssl.SSLError):
                pass
        if not client_writer.is_closing():
            client_writer.close()
            try:
                await client_writer.wait_closed()
            except (ConnectionError, ssl.SSLError):
                pass


async def send_error(
    writer: asyncio.StreamWriter,
    status: int,
    reason: str,
    message: str,
) -> None:
    if writer.is_closing():
        return
    body = message.encode("utf-8", errors="replace")
    response = (
        f"HTTP/1.1 {status} {reason}\r\n"
        "Content-Type: text/plain; charset=utf-8\r\n"
        f"Content-Length: {len(body)}\r\n"
        "Connection: close\r\n\r\n"
    ).encode("ascii") + body
    try:
        writer.write(response)
        await writer.drain()
    except ConnectionError:
        pass
    finally:
        writer.close()


async def run_server(args: argparse.Namespace) -> None:
    upstream_ssl_context = make_upstream_ssl_context()

    async def handler(reader, writer):
        await handle_falt_request(reader, writer, upstream_ssl_context)

    servers = []

    http_server = await asyncio.start_server(
        handler,
        args.listen_host,
        args.http_port,
    )
    servers.append(http_server)
    logging.info("FALT HTTP listener active on %s:%d", args.listen_host, args.http_port)

    if args.certfile or args.keyfile:
        if not (args.certfile and args.keyfile):
            raise ValueError("Both --certfile and --keyfile must be provided.")

        tls_context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        tls_context.minimum_version = ssl.TLSVersion.TLSv1_2
        tls_context.load_cert_chain(args.certfile, args.keyfile)

        https_server = await asyncio.start_server(
            handler,
            args.listen_host,
            args.https_port,
            ssl=tls_context,
        )
        servers.append(https_server)
        logging.info(
            "FALT HTTPS listener active on %s:%d",
            args.listen_host,
            args.https_port,
        )
    else:
        logging.warning(
            "HTTPS listener is disabled. Supply --certfile and --keyfile "
            "to enable port %d.",
            args.https_port,
        )

    try:
        await asyncio.gather(*(server.serve_forever() for server in servers))
    finally:
        for server in servers:
            server.close()
            await server.wait_closed()


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="FALT HTTP/HTTPS routing daemon"
    )
    parser.add_argument("--listen-host", default=LISTEN_HOST)
    parser.add_argument("--http-port", type=int, default=HTTP_PORT)
    parser.add_argument("--https-port", type=int, default=HTTPS_PORT)
    parser.add_argument("--certfile", help="PEM certificate for the local HTTPS listener")
    parser.add_argument("--keyfile", help="PEM private key for the local HTTPS listener")
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    try:
        asyncio.run(run_server(args))
    except KeyboardInterrupt:
        logging.info("FALT daemon halted.")
    except (OSError, ValueError) as exc:
        logging.critical("Could not start FALT daemon: %s", exc)
        sys.exit(1)


if __name__ == "__main__":
    main()
