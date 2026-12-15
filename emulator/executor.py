import base64
import collections
import os
import socket
import threading
import time
import urllib.parse
import json
import re
import ssl
import sys
import urllib.error
import urllib.request
from pathlib import Path

REPLY_LIMIT = 50 * 1024 * 1024
FILES_LIMIT = 2000
BYTES_LIMIT = 100 * 1024 * 1024
RESERVED = re.compile(r"^(con|prn|aux|nul|com\d|lpt\d)(\.|$)", re.I)


def url_pattern(pattern):
    return re.compile(".*".join(map(re.escape, pattern.split("*"))))


def context():
    try:
        import certifi
    except ImportError:
        return ssl.create_default_context()

    return ssl.create_default_context(cafile=certifi.where())


def merged(headers):
    found = {}

    for key, value in headers.items():
        found[key] = found[key] + ", " + value if key in found else value

    return found


class Socket:
    def __init__(self, url, headers):
        parts = urllib.parse.urlsplit(url)
        secure = parts.scheme == "wss"
        port = parts.port or (443 if secure else 80)
        stream = socket.create_connection((parts.hostname, port), timeout=15)

        if secure:
            stream = context().wrap_socket(stream, server_hostname=parts.hostname)

        key = base64.b64encode(os.urandom(16)).decode()
        target = (parts.path or "/") + ("?" + parts.query if parts.query else "")
        stream.sendall((
            "GET %s HTTP/1.1\r\nHost: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
            "Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n%s\r\n" % (target, parts.netloc, key, "".join("%s: %s\r\n" % pair for pair in headers.items()))
        ).encode())
        self.stream = stream
        self.reader = stream.makefile("rb")

        if b" 101 " not in self.reader.readline():
            raise OSError("handshake refused")

        while self.reader.readline() not in (b"\r\n", b""):
            pass

        stream.settimeout(None)
        self.received = collections.deque()
        self.open = True
        self.lock = threading.Lock()
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        message = b""

        try:
            while self.open:
                first, second = self.reader.read(2)
                size = second & 127

                if size > 125:
                    size = int.from_bytes(self.reader.read(2 if size == 126 else 8), "big")

                if size > REPLY_LIMIT:
                    break

                mask = self.reader.read(4) if second & 128 else b""
                payload = self.reader.read(size)

                if mask:
                    payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))

                kind = first & 15

                if kind == 8:
                    break

                if kind == 9:
                    self.send(payload, 10)
                elif kind in (0, 1, 2):
                    message += payload

                    if first & 128:
                        self.received.append(message)
                        message = b""
        except (OSError, ValueError):
            pass

        self.open = False

    def send(self, payload, kind=1):
        size = len(payload)

        if size < 126:
            head = bytes([128 | kind, 128 | size])
        elif size < 65536:
            head = bytes([128 | kind, 254]) + size.to_bytes(2, "big")
        else:
            head = bytes([128 | kind, 255]) + size.to_bytes(8, "big")

        mask = os.urandom(4)

        with self.lock:
            self.stream.sendall(head + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(payload)))

    def close(self):
        try:
            self.send(b"", 8)
            self.stream.close()
        except OSError:
            pass

        self.open = False


class Network:
    def __init__(self, mocks, live):
        self.mocks = [(url_pattern(pattern), reply) for pattern, reply in (mocks or {}).items()]
        self.live = bool(live)
        self.sockets = []

    def socket(self, method, url, body, headers):
        if method == "WSOPEN":
            self.sockets.append(Socket(url, headers))

            return 200, str(len(self.sockets) - 1).encode(), "live", {}

        held = self.sockets[int(url)]

        if method == "WSSEND":
            held.send(body)
        elif method == "WSCLOSE":
            held.close()
        else:
            if held.open and not held.received:
                time.sleep(1 / 60)

            if held.received:
                return 200, held.received.popleft(), "live", {}

            if not held.open:
                return 410, b"", "live", {}

        return 204, b"", "live", {}

    def answer(self, text):
        try:
            request = json.loads(text)
            method, url = request["m"], request["u"]
            body = bytes.fromhex(request.get("b") or "")

            if method.startswith("WS"):
                if not self.live:
                    return 503, b"", "offline", {}

                return self.socket(method, url, body, request.get("h") or {})

            for pattern, reply in self.mocks:
                if pattern.search(url):
                    content = reply.get("body", "")
                    content = content if isinstance(content, str) else json.dumps(content)

                    return reply.get("status", 200), content.encode("utf-8"), "mock", reply.get("headers") or {}

            if not self.live:
                return 503, b"", "offline", {}

            sent = urllib.request.Request(url, method=method, headers=request.get("h") or {}, data=body or None)

            try:
                with urllib.request.urlopen(sent, timeout=30, context=context()) as reply:
                    return reply.getcode(), reply.read(REPLY_LIMIT), "live", merged(reply.headers)
            except urllib.error.HTTPError as problem:
                return problem.code, problem.read(REPLY_LIMIT), "live", merged(problem.headers)
        except Exception as problem:
            print("[network] error: %s" % problem, file=sys.stderr, flush=True)
            return 503, b"", "error", {}


def encode(part):
    part = re.sub(r'[%<>:"\\|?*\x00-\x1f]', lambda m: "%%%02X" % ord(m.group()), part)

    if RESERVED.match(part):
        part = "%%%02X" % ord(part[0]) + part[1:]

    if part.endswith((".", " ")):
        part = part[:-1] + "%%%02X" % ord(part[-1])

    return part


def decode(part):
    return re.sub(r"%([0-9A-F]{2})", lambda m: chr(int(m.group(1), 16)), part)


class Folder:
    def __init__(self, root):
        self.root = Path(root)
        self.sizes = {name: path.stat().st_size for name, path in self.paths()}

    def paths(self):
        if not self.root.is_dir():
            return []

        return [
            ("/".join(decode(p) for p in path.relative_to(self.root).parts), path)
            for path in sorted(self.root.rglob("*"))
            if path.is_file() and not path.is_symlink()
        ]

    def write(self, name, content):
        parts = [encode(p) for p in name.split("/") if p]
        total = sum(self.sizes.values()) - self.sizes.get(name, 0) + len(content)

        if not parts or total > BYTES_LIMIT or (name not in self.sizes and len(self.sizes) >= FILES_LIMIT):
            print("[files] not saved (limit or empty name): %s" % name[:200], file=sys.stderr, flush=True)
            return

        try:
            path = self.root.joinpath(*parts)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(content)
            self.sizes[name] = len(content)
        except OSError as problem:
            print("[files] not saved: %s" % problem, file=sys.stderr, flush=True)