"""
Stdlib-only RFC6455 WebSocket client used by the *_client.py round-trip tests.

No external deps: hand-rolled handshake, a buffered frame Reader, and masked
client-frame send. Import from a test:

    from wshelpers import ws_connect, Reader, send_text
"""
import socket, base64, os, struct


def ws_connect(host, port, path):
    key = base64.b64encode(os.urandom(16)).decode()
    req = (
        "GET %s HTTP/1.1\r\nHost: %s:%d\r\nUpgrade: websocket\r\n"
        "Connection: Upgrade\r\nSec-WebSocket-Key: %s\r\n"
        "Sec-WebSocket-Version: 13\r\n\r\n" % (path, host, port, key)
    )
    s = socket.create_connection((host, port), timeout=5)
    s.sendall(req.encode())
    buf = b""
    while b"\r\n\r\n" not in buf:
        buf += s.recv(4096)
    head, rest = buf.split(b"\r\n\r\n", 1)
    assert "101" in head.split(b"\r\n", 1)[0].decode(), "no 101:\n" + head.decode(errors="replace")
    return s, rest


class Reader:
    def __init__(self, s, buf):
        self.s, self.buf = s, buf

    def more(self, n):
        while len(self.buf) < n:
            b = self.s.recv(4096)
            if not b:
                raise EOFError("closed")
            self.buf += b

    def frame(self):
        self.more(2)
        b0, b1 = self.buf[0], self.buf[1]
        ln = b1 & 0x7F; off = 2
        if ln == 126:
            self.more(off + 2); ln = struct.unpack(">H", self.buf[off:off + 2])[0]; off += 2
        elif ln == 127:
            self.more(off + 8); ln = struct.unpack(">Q", self.buf[off:off + 8])[0]; off += 8
        self.more(off + ln)
        payload = self.buf[off:off + ln]; self.buf = self.buf[off + ln:]
        return (b0 & 0x0F), payload


def send_text(s, data):
    payload = data.encode(); hdr = bytearray([0x81]); mask = os.urandom(4); ln = len(payload)
    if ln < 126:
        hdr.append(0x80 | ln)
    elif ln < 65536:
        hdr.append(0x80 | 126); hdr += struct.pack(">H", ln)
    else:
        hdr.append(0x80 | 127); hdr += struct.pack(">Q", ln)
    hdr += mask
    s.sendall(bytes(hdr) + bytes(payload[i] ^ mask[i % 4] for i in range(ln)))
