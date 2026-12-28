"""A tiny MQTT-over-WebSocket broker for the multiplayer test: python broker.py <port>. Standard library only."""
import asyncio, base64, hashlib, sys
subs = {}   # writer -> [topic filter, will]
def frame(p):
    n = len(p); return (bytes([0x82, n]) if n < 126 else bytes([0x82, 126]) + n.to_bytes(2, "big")) + p
def pack(head, body):
    n, out = len(body), bytearray([head])
    while True:
        d = n & 127; n >>= 7; out.append(d | (128 if n else 0))
        if not n: return bytes(out) + body
def publish(body):
    t = body[2:2 + int.from_bytes(body[:2], "big")].decode()
    for w, (f, _) in list(subs.items()):
        if f and t.rsplit("/", 1)[0] == f[:-2]: w.write(frame(pack(0x30, body)))
async def client(r, w):
    head = (await r.readuntil(b"\r\n\r\n")).decode(); key = [l.split(": ", 1)[1] for l in head.split("\r\n") if l.lower().startswith("sec-websocket-key")][0]
    w.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Protocol: mqtt\r\nSec-WebSocket-Accept: %s\r\n\r\n" % base64.b64encode(hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()).encode()); buf = b""; subs[w] = [None, b""]
    try:
        while True:
            a, b = await r.readexactly(2); n = b & 127
            if n == 126: n = int.from_bytes(await r.readexactly(2), "big")
            elif n == 127: n = int.from_bytes(await r.readexactly(8), "big")
            m = await r.readexactly(4); d = bytes(c ^ m[i & 3] for i, c in enumerate(await r.readexactly(n)))
            if a & 15 == 8: break
            buf += d
            while len(buf) >= 2:
                i, size, shift = 1, 0, 0
                while True:
                    size |= (buf[i] & 127) << shift; shift += 7; i += 1
                    if buf[i - 1] < 128: break
                if len(buf) < i + size: break
                kind, body, buf = buf[0] >> 4, buf[i:i + size], buf[i + size:]
                if kind == 1:   # connect: name(6) level flags keepalive(2) client id, will topic, will payload
                    parts, q = [], 10
                    while q < len(body): l = int.from_bytes(body[q:q + 2], "big"); parts.append(body[q + 2:q + 2 + l]); q += 2 + l
                    subs[w][1] = len(parts[1]).to_bytes(2, "big") + parts[1] + parts[2]; w.write(frame(pack(0x20, b"\0\0")))
                elif kind == 8: subs[w][0] = body[4:-1].decode(); w.write(frame(pack(0x90, body[:2] + b"\0")))
                elif kind == 3: publish(body)
                elif kind == 12: w.write(frame(b"\xd0\0"))
    except (asyncio.IncompleteReadError, ConnectionError): pass
    will = subs.pop(w)[1]
    if will: publish(will)
    w.close()
async def main(): await (await asyncio.start_server(client, "127.0.0.1", int(sys.argv[1]))).serve_forever()
asyncio.run(main())
