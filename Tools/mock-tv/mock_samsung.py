"""Mock Samsung Tizen TV for testing the app without a real TV (Python standard library only).

Port 8001: HTTP device info (/api/v2/) and an unencrypted WebSocket
Port 8002: WebSocket over TLS with a self-signed certificate and a token

Usage: python3 mock_samsung.py <your-mac-ip> [--cert cert.pem] [--key key.pem]
"""
import argparse
import asyncio
import base64
import hashlib
import json
import ssl
import urllib.parse

GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
TOKEN = "12345678"

parser = argparse.ArgumentParser(description="Mock Samsung Tizen TV")
parser.add_argument("ip", help="IP address to listen on (your Mac's Wi-Fi IP)")
parser.add_argument("--cert", default="cert.pem", help="TLS certificate (default: cert.pem)")
parser.add_argument("--key", default="key.pem", help="TLS private key (default: key.pem)")
args = parser.parse_args()
HOST_IP = args.ip

INFO = {
    "device": {
        "FrameTVSupport": "false", "OS": "Tizen", "PowerState": "on",
        "TokenAuthSupport": "true", "countryCode": "US", "id": "uuid:mock-tv-0001",
        "ip": HOST_IP, "modelName": "QE55MOCK", "name": "[TV] Test TV",
        "networkType": "wireless", "type": "Samsung SmartTV", "wifiMac": "00:11:22:33:44:55",
    },
    "id": "uuid:mock-tv-0001", "name": "[TV] Test TV", "type": "Samsung SmartTV",
    "uri": f"http://{HOST_IP}:8001/api/v2/", "version": "2.0.25",
}

APPS = [
    {"appId": "3201907018807", "app_type": 2, "name": "Netflix"},
    {"appId": "111299001912", "app_type": 2, "name": "YouTube"},
    {"appId": "3201606009684", "app_type": 2, "name": "Spotify - Music and Podcasts"},
    {"appId": "3201710015037", "app_type": 2, "name": "ARD Mediathek"},
    {"appId": "org.tizen.browser", "app_type": 4, "name": "Internet"},
]


def log(*items):
    print(*items, flush=True)


async def read_request(reader):
    head = (await reader.readuntil(b"\r\n\r\n")).decode()
    lines = head.split("\r\n")
    method, path, _ = lines[0].split(" ", 2)
    headers = {}
    for line in lines[1:]:
        if ":" in line:
            key, value = line.split(":", 1)
            headers[key.strip().lower()] = value.strip()
    return method, path, headers


async def send_frame(writer, opcode, payload):
    header = bytearray([0x80 | opcode])
    n = len(payload)
    if n < 126:
        header.append(n)
    elif n < 65536:
        header.append(126)
        header += n.to_bytes(2, "big")
    else:
        header.append(127)
        header += n.to_bytes(8, "big")
    writer.write(bytes(header) + payload)
    await writer.drain()


async def read_frame(reader):
    b1, b2 = await reader.readexactly(2)
    opcode, masked, n = b1 & 0x0F, b2 & 0x80, b2 & 0x7F
    if n == 126:
        n = int.from_bytes(await reader.readexactly(2), "big")
    elif n == 127:
        n = int.from_bytes(await reader.readexactly(8), "big")
    mask = await reader.readexactly(4) if masked else b"\0\0\0\0"
    data = bytearray(await reader.readexactly(n))
    for i in range(n):
        data[i] ^= mask[i % 4]
    return opcode, bytes(data)


async def handle(reader, writer, port):
    try:
        method, path, headers = await read_request(reader)
    except Exception:
        writer.close()
        return
    url = urllib.parse.urlparse(path)

    if headers.get("upgrade", "").lower() != "websocket":
        body = json.dumps(INFO).encode() if url.path.rstrip("/") == "/api/v2" else b"{}"
        writer.write(b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n"
                     b"Content-Length: %d\r\nConnection: close\r\n\r\n" % len(body) + body)
        await writer.drain()
        writer.close()
        log(f"[{port}] HTTP {method} {path}")
        return

    query = urllib.parse.parse_qs(url.query)
    name = base64.b64decode(query.get("name", [""])[0]).decode(errors="replace")
    token = query.get("token", [None])[0]
    log(f"[{port}] WebSocket {url.path} name={name!r} token={token}")
    accept = base64.b64encode(hashlib.sha1((headers["sec-websocket-key"] + GUID).encode()).digest()).decode()
    writer.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                  f"Sec-WebSocket-Accept: {accept}\r\n\r\n").encode())
    await writer.drain()

    async def approve():
        if token != TOKEN:
            log(f"[{port}] TV shows 'Allow?' (simulated, 4 s)")
            await asyncio.sleep(4)
        data = {"clients": [], "id": "mock"}
        if port == 8002:
            data["token"] = TOKEN
        await send_frame(writer, 1, json.dumps({"event": "ms.channel.connect", "data": data}).encode())
        log(f"[{port}] -> ms.channel.connect")

    asyncio.ensure_future(approve())
    try:
        while True:
            opcode, data = await read_frame(reader)
            if opcode == 8:
                log(f"[{port}] closed")
                break
            if opcode == 9:
                await send_frame(writer, 10, data)
                log(f"[{port}] ping -> pong")
            elif opcode == 1:
                message = json.loads(data)
                log(f"[{port}] <- {json.dumps(message, ensure_ascii=False)}")
                if message.get("params", {}).get("event") == "ed.installedApp.get":
                    reply = {"data": {"data": APPS}, "event": "ed.installedApp.get", "from": "host"}
                    await send_frame(writer, 1, json.dumps(reply).encode())
    except (asyncio.IncompleteReadError, ConnectionError):
        log(f"[{port}] disconnected")
    writer.close()


async def main():
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(args.cert, args.key)
    s1 = await asyncio.start_server(lambda r, w: handle(r, w, 8001), HOST_IP, 8001)
    s2 = await asyncio.start_server(lambda r, w: handle(r, w, 8002), HOST_IP, 8002, ssl=context)
    log(f"Mock Samsung TV running on {HOST_IP} (ports 8001, 8002)")
    async with s1, s2:
        await asyncio.gather(s1.serve_forever(), s2.serve_forever())


asyncio.run(main())
