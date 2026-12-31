"""Mock LG webOS TV (SSAP) for testing the app without a real TV (Python standard library only).

Port 3001: WebSocket over TLS (self-signed), port 3000: unencrypted.
Path /                                     -> SSAP (hello, register, request)
Path /resources/mock/netinput.pointer.sock -> pointer input socket (buttons)

Usage: python3 mock_lg.py <your-mac-ip> [--cert cert.pem] [--key key.pem]
"""
import argparse
import asyncio
import base64
import hashlib
import json
import ssl
import urllib.parse

GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
CLIENT_KEY = "LGKEY-0123456789"

parser = argparse.ArgumentParser(description="Mock LG webOS TV")
parser.add_argument("ip", help="IP address to listen on (your Mac's Wi-Fi IP)")
parser.add_argument("--cert", default="cert.pem", help="TLS certificate (default: cert.pem)")
parser.add_argument("--key", default="key.pem", help="TLS private key (default: key.pem)")
args = parser.parse_args()
HOST_IP = args.ip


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


def reply_for(uri, port):
    scheme = "wss" if port == 3001 else "ws"
    if uri.endswith("getPointerInputSocket"):
        return {"returnValue": True, "socketPath": f"{scheme}://{HOST_IP}:{port}/resources/mock/netinput.pointer.sock"}
    if uri.endswith("listLaunchPoints"):
        apps = [("netflix", "Netflix"), ("youtube.leanback.v4", "YouTube"), ("amazon", "Prime Video"),
                ("com.webos.app.livetv", "Live TV"), ("com.palm.app.settings", "Settings"),
                ("com.webos.app.browser", "Web Browser")]
        return {"returnValue": True, "launchPoints": [{"id": i, "title": t} for i, t in apps]}
    if uri.endswith("getExternalInputList"):
        devices = [("HDMI_1", "Game Console", True), ("HDMI_2", "HDMI2", False), ("HDMI_3", "Apple TV", True)]
        return {"returnValue": True, "devices": [{"id": i, "label": l, "connected": c} for i, l, c in devices]}
    if uri.endswith("getSystemInfo"):
        return {"returnValue": True, "modelName": "OLED55C9PLA", "features": {}}
    if uri.endswith("connectionmanager/getinfo"):
        return {"returnValue": True, "wiredInfo": {"ipAddress": HOST_IP, "macAddress": "aa:bb:cc:dd:ee:ff"},
                "wifiInfo": {"ipAddress": "", "macAddress": "11:22:33:44:55:66"}}
    return {"returnValue": True}


async def handle(reader, writer, port):
    try:
        method, path, headers = await read_request(reader)
    except Exception:
        writer.close()
        return
    if headers.get("upgrade", "").lower() != "websocket":
        writer.write(b"HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        await writer.drain()
        writer.close()
        return
    accept = base64.b64encode(hashlib.sha1((headers["sec-websocket-key"] + GUID).encode()).digest()).decode()
    writer.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                  f"Sec-WebSocket-Accept: {accept}\r\n\r\n").encode())
    await writer.drain()
    pointer = "netinput.pointer.sock" in path
    tag = f"[{port}{' pointer' if pointer else ''}]"
    log(f"{tag} WebSocket {urllib.parse.urlparse(path).path}")

    async def send(obj):
        await send_frame(writer, 1, json.dumps(obj, ensure_ascii=False).encode())

    try:
        while True:
            opcode, data = await read_frame(reader)
            if opcode == 8:
                log(f"{tag} closed")
                break
            if opcode == 9:
                await send_frame(writer, 10, data)
                continue
            if opcode != 1:
                continue
            text = data.decode()
            if pointer:
                log(f"{tag} <- {text!r}")
                continue
            msg = json.loads(text)
            mtype, mid = msg.get("type"), msg.get("id")
            if mtype == "hello":
                log(f"{tag} <- hello")
                await send({"type": "hello", "id": mid, "payload": {
                    "protocolVersion": 1, "deviceType": "tv", "deviceOS": "webOS",
                    "deviceOSVersion": "4.1.0", "deviceUUID": "mock-lg-uuid-42", "pairingTypes": ["PIN", "PROMPT"]}})
            elif mtype == "register":
                payload = msg.get("payload", {})
                key = payload.get("client-key")
                app = payload.get("manifest", {}).get("signed", {}).get("localizedAppNames", {}).get("")
                log(f"{tag} <- register app={app!r} client-key={key}")
                if key != CLIENT_KEY:
                    await send({"type": "response", "id": mid, "payload": {"pairingType": "PROMPT", "returnValue": True}})
                    log(f"{tag} TV shows 'Allow?' (simulated, 4 s)")
                    await asyncio.sleep(4)
                await send({"type": "registered", "id": mid, "payload": {"client-key": CLIENT_KEY}})
                log(f"{tag} -> registered")
            elif mtype == "request":
                uri = msg.get("uri")
                log(f"{tag} <- {uri} {json.dumps(msg.get('payload', {}), ensure_ascii=False)}")
                await send({"type": "response", "id": mid, "payload": reply_for(uri, port)})
    except (asyncio.IncompleteReadError, ConnectionError):
        log(f"{tag} disconnected")
    writer.close()


async def main():
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(args.cert, args.key)
    s1 = await asyncio.start_server(lambda r, w: handle(r, w, 3001), HOST_IP, 3001, ssl=context)
    s2 = await asyncio.start_server(lambda r, w: handle(r, w, 3000), HOST_IP, 3000)
    log(f"Mock LG TV running on {HOST_IP} (ports 3000, 3001)")
    async with s1, s2:
        await asyncio.gather(s1.serve_forever(), s2.serve_forever())


asyncio.run(main())
