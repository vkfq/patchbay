"""PATCHBAY desktop peer: the other end of the M1.5 network spike.

Speaks the same wire protocol as the iOS app (PBInfrastructure/Wire):
every message is a 4-byte big-endian length followed by a UTF-8 JSON
header; a "file" header is followed by exactly `size` raw bytes, and the
receiver answers with an "ack" carrying the SHA-256 of what it got.

    python patchbay_peer.py serve            # be visible, receive files
    python patchbay_peer.py list             # show PATCHBAY devices nearby
    python patchbay_peer.py send FILE [--to NAME]

Plain TCP on the local network, for testing only.
"""

from __future__ import annotations

import argparse
import asyncio
import hashlib
import json
import os
import socket
import struct
import sys
import time
import uuid
from pathlib import Path

from zeroconf import IPVersion, ServiceStateChange
from zeroconf.asyncio import AsyncServiceBrowser, AsyncServiceInfo, AsyncZeroconf

SERVICE = "_patchbay._tcp.local."
VERSION = 1
CHUNK = 256 * 1024
MAX_HEADER = 64 * 1024


# ----------------------------------------------------------------- protocol

async def write_header(writer: asyncio.StreamWriter, header: dict) -> None:
    body = json.dumps(header, sort_keys=True).encode()
    writer.write(struct.pack(">I", len(body)) + body)
    await writer.drain()


async def read_header(reader: asyncio.StreamReader) -> dict:
    (length,) = struct.unpack(">I", await reader.readexactly(4))
    if not 0 < length <= MAX_HEADER:
        raise ValueError(f"bad header length {length}")
    return json.loads(await reader.readexactly(length))


def safe_name(name: str) -> str:
    name = name.replace("\\", "/").split("/")[-1]
    for ch in ':*?"<>|\0':
        name = name.replace(ch, "_")
    name = name.strip()
    return "file" if name in ("", ".", "..") else name


def unique_path(directory: Path, name: str) -> Path:
    path = directory / name
    stem, suffix, n = path.stem, path.suffix, 2
    while path.exists():
        path = directory / f"{stem} {n}{suffix}"
        n += 1
    return path


class Progress:
    def __init__(self, label: str, total: int):
        self.label, self.total, self.start, self.last = label, total, time.monotonic(), 0.0

    def update(self, done: int, final: bool = False) -> None:
        now = time.monotonic()
        if not final and now - self.last < 0.1:
            return
        self.last = now
        elapsed = max(now - self.start, 1e-6)
        pct = done / self.total * 100 if self.total else 100
        speed = done / elapsed / 1e6
        bar = "#" * int(pct / 4)
        print(f"\r  {self.label} [{bar:<25}] {pct:5.1f}%  {speed:6.1f} MB/s", end="", flush=True)
        if final:
            print()


# ----------------------------------------------------------------- network

def local_ip() -> str:
    """Address of the interface that routes to the LAN (no packet is sent).

    Pinning mDNS to this address matters on PCs with virtual adapters
    (Hyper-V, WSL, VPNs): otherwise announcements can go out the wrong one.
    """
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        try:
            s.connect(("192.168.0.1", 9))
            return s.getsockname()[0]
        except OSError:
            return "127.0.0.1"


def host_name() -> str:
    slug = "".join(c if c.isalnum() else "-" for c in socket.gethostname().lower()).strip("-")
    return f"patchbay-{slug or 'pc'}.local."


async def discover(zc: AsyncZeroconf, seconds: float) -> dict[str, tuple[str, int, str]]:
    """Browses for PATCHBAY services; returns name -> (address, port, platform)."""
    names: set[str] = set()

    def on_change(zeroconf, service_type, name, state_change):
        if state_change is ServiceStateChange.Added:
            names.add(name)

    browser = AsyncServiceBrowser(zc.zeroconf, [SERVICE], handlers=[on_change])
    await asyncio.sleep(seconds)
    found = {}
    for name in names:
        info = AsyncServiceInfo(SERVICE, name)
        if await info.async_request(zc.zeroconf, 3000):
            addresses = info.parsed_addresses(IPVersion.V4Only)
            if addresses and info.port:
                platform = (info.properties.get(b"platform") or b"?").decode()
                found[name.removesuffix("." + SERVICE)] = (addresses[0], info.port, platform)
    await browser.async_cancel()
    return found


# ----------------------------------------------------------------- serve

async def handle(reader, writer, inbox: Path, my_name: str) -> None:
    peer = writer.get_extra_info("peername")
    peer_name = f"{peer[0]}:{peer[1]}"
    print(f"Connection from {peer_name}", flush=True)
    try:
        await write_header(writer, {"kind": "hello", "name": my_name, "platform": "windows", "version": VERSION})
        while True:
            header = await read_header(reader)
            kind = header.get("kind")
            if kind == "hello":
                peer_name = header.get("name", peer_name)
                print(f"Hello from {peer_name} ({header.get('platform', '?')})")
            elif kind == "file":
                await receive_file(reader, writer, header, inbox, peer_name)
            else:
                raise ValueError(f"unexpected {kind}")
    except asyncio.IncompleteReadError:
        print(f"{peer_name} disconnected")
    except Exception as error:  # noqa: BLE001 - report and drop the connection
        print(f"\n{peer_name}: {error}")
    finally:
        writer.close()


async def receive_file(reader, writer, header, inbox: Path, peer_name: str) -> None:
    size, file_id = int(header["size"]), header["id"]
    inbox.mkdir(parents=True, exist_ok=True)
    path = unique_path(inbox, safe_name(header.get("name") or file_id))
    print(f"Receiving {path.name} ({size / 1e6:.1f} MB) from {peer_name}")
    digest, done = hashlib.sha256(), 0
    progress = Progress("in ", size)
    try:
        with open(path, "wb") as out:
            while done < size:
                chunk = await reader.read(min(CHUNK, size - done))
                if not chunk:
                    raise asyncio.IncompleteReadError(b"", size - done)
                out.write(chunk)
                digest.update(chunk)
                done += len(chunk)
                progress.update(done)
    except BaseException:
        path.unlink(missing_ok=True)
        raise
    progress.update(done, final=True)
    sha = digest.hexdigest()
    await write_header(writer, {"kind": "ack", "id": file_id, "ok": True, "sha256": sha})
    print(f"  saved {path}  sha256 {sha[:12]}…")


async def serve(args) -> None:
    name = args.name
    inbox = Path(args.dir).resolve()
    server = await asyncio.start_server(lambda r, w: handle(r, w, inbox, name), "0.0.0.0", args.port)
    port = server.sockets[0].getsockname()[1]
    ip = local_ip()

    zc = AsyncZeroconf(interfaces=[ip], ip_version=IPVersion.V4Only)
    info = AsyncServiceInfo(
        SERVICE, f"{name}.{SERVICE}",
        addresses=[socket.inet_aton(ip)], port=port,
        properties={"platform": "windows", "v": str(VERSION)},
        # The SRV target must be a clean, unique host name. zeroconf's
        # default reuses the service name (spaces and all), which iOS may
        # fail to resolve; and Windows itself answers for "<pc>.local" with
        # every adapter's address, virtual ones included.
        server=host_name(),
    )
    await zc.async_register_service(info, allow_name_change=True)
    print(f"Advertising “{name}” at {ip}:{port} ({host_name()}). Files go to {inbox}")
    print("Waiting for the iPhone… (Ctrl+C to stop)")
    try:
        async with server:
            await server.serve_forever()
    finally:
        await zc.async_unregister_service(info)
        await zc.async_close()


# ----------------------------------------------------------------- client

async def send(args) -> None:
    path = Path(args.file)
    if not path.is_file():
        sys.exit(f"No such file: {path}")
    zc = AsyncZeroconf(interfaces=[local_ip()], ip_version=IPVersion.V4Only)
    print("Looking for PATCHBAY devices…")
    peers = await discover(zc, args.wait)
    await zc.async_close()
    peers = {n: p for n, p in peers.items() if n != args.name}
    if not peers:
        sys.exit("No PATCHBAY device found. Is PB Lab open on the Network Lab screen?")
    target = args.to or next(iter(peers))
    if target not in peers:
        sys.exit(f"“{target}” not found. Seen: {', '.join(peers)}")
    host, port, platform = peers[target]
    print(f"Sending to {target} ({platform}) at {host}:{port}")

    reader, writer = await asyncio.open_connection(host, port)
    await write_header(writer, {"kind": "hello", "name": args.name, "platform": "windows", "version": VERSION})
    size, file_id = path.stat().st_size, str(uuid.uuid4())
    await write_header(writer, {"kind": "file", "id": file_id, "name": path.name, "size": size})
    digest, done = hashlib.sha256(), 0
    progress = Progress("out", size)
    with open(path, "rb") as source:
        while chunk := source.read(CHUNK):
            digest.update(chunk)
            writer.write(chunk)
            await writer.drain()
            done += len(chunk)
            progress.update(done)
    progress.update(done, final=True)

    while True:
        header = await read_header(reader)
        if header.get("kind") == "ack":
            break
    ok = header.get("ok") and header.get("sha256") == digest.hexdigest()
    print("  verified ✓ checksums match" if ok else f"  ✗ checksum mismatch: {header}")
    writer.close()
    if not ok:
        sys.exit(1)


async def list_peers(args) -> None:
    zc = AsyncZeroconf(interfaces=[local_ip()], ip_version=IPVersion.V4Only)
    peers = await discover(zc, args.wait)
    await zc.async_close()
    if not peers:
        print("No PATCHBAY devices found.")
    for name, (host, port, platform) in sorted(peers.items()):
        print(f"{name:30} {platform:8} {host}:{port}")


def main() -> None:
    parser = argparse.ArgumentParser(description="PATCHBAY desktop peer (network spike)")
    parser.add_argument("--name", default=f"PC {socket.gethostname()}", help="name shown to other devices")
    sub = parser.add_subparsers(dest="command", required=True)

    p_serve = sub.add_parser("serve", help="be visible and receive files")
    p_serve.add_argument("--dir", default="received", help="where incoming files go")
    p_serve.add_argument("--port", type=int, default=0, help="TCP port (default: any free one)")

    p_send = sub.add_parser("send", help="send a file to a device")
    p_send.add_argument("file")
    p_send.add_argument("--to", help="device name (default: the first found)")
    p_send.add_argument("--wait", type=float, default=3, help="seconds to look for devices")

    p_list = sub.add_parser("list", help="list devices nearby")
    p_list.add_argument("--wait", type=float, default=3)

    args = parser.parse_args()
    command = {"serve": serve, "send": send, "list": list_peers}[args.command]
    try:
        asyncio.run(command(args))
    except KeyboardInterrupt:
        print("\nStopped.")


if __name__ == "__main__":
    main()
