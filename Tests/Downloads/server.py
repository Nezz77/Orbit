from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Lock
from collections import Counter, defaultdict
import json
import time
import sys
import re

clip = Path("Resources/Wallpapers/Moonrise.mp4").read_bytes()
payload = (bytes(range(251)) * 70000)[:16 * 1024 * 1024 + 297]
(Path(sys.argv[1]) / "expected.bin").write_bytes(payload)
lock = Lock()
stats = defaultdict(Counter)

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def serve_binary(self):
        path = self.path
        size = 3 * 1024 * 1024 if path == "/straggler" else len(payload)
        if path == "/small":
            size = 1048575
        match = re.fullmatch(r"bytes=(\d+)-(\d+)", self.headers.get("Range", ""))
        start, end = (int(match[1]), min(size, int(match[2]) + 1)) if match else (0, size)
        with lock:
            counts = stats[path]
            counts["range" if match else "full"] += 1
            counts["first"] += int(start == 0)
            counts["validated"] += int(self.headers.get("If-Range") == '"test-v1"')
            counts["overlap"] += int(end - start == 65536)
            counts["active"] += 1
            counts["peak"] = max(counts["peak"], counts["active"])
            fail = path in ("/limited", "/drop") and start > 0 and not counts["fault"]
            counts["fault"] += int(fail)
            slow = path == "/straggler" and start == 0
            if path == "/straggler" and 0 < start < size // 2:
                counts["race"] += 1
        try:
            if fail and path == "/limited":
                self.send_response(429)
                self.send_header("Retry-After", "1")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            if path in ("/ignored", "/stream"):
                match, start, end = None, 0, size
            self.send_response(206 if match else 200)
            if match:
                reported = start + 1 if path == "/invalid" and start else start
                self.send_header("Content-Range", f"bytes {reported}-{end-1}/{size}")
            if path != "/unvalidated":
                tag = "test-v2" if path == "/changed" and start > 0 else "test-v1"
                self.send_header("ETag", f'"{tag}"')
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Disposition", 'attachment; filename="segments.bin"')
            if path != "/stream":
                self.send_header("Content-Length", str(end-start))
            self.end_headers()
            for offset in range(start, end, 65536):
                chunk = payload[offset:min(end, offset+65536)]
                if match and path == "/changed" and start == 0:
                    chunk = b"x" * len(chunk)
                self.wfile.write(chunk)
                if fail and path == "/drop":
                    return
                if offset + len(chunk) < end:
                    time.sleep(1 if slow else .009 if path == "/resume" else .002)
        except (BrokenPipeError, ConnectionResetError):
            pass
        finally:
            with lock:
                counts["active"] -= 1

    def do_GET(self):
        if self.path.startswith("/stats/"):
            with lock:
                body = json.dumps(stats[self.path[6:]]).encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path in ("/resume", "/changed", "/invalid", "/ignored", "/limited", "/small", "/stream",
                         "/drop", "/single", "/unvalidated", "/straggler", "/fast"):
            return self.serve_binary()
        video = self.path == "/clip.mp4"
        body = clip if video else b"<html><title>Orbit sample</title>"
        if self.path.startswith("/watch"):
            body += b'<video controls src="/clip.mp4"></video>'
        mime = "video/mp4" if video else "text/html"
        if re.fullmatch(r"/sample(?:[0-9]+\.ts|\.m3u8)", self.path):
            body = (Path(sys.argv[1]) / self.path[1:]).read_bytes()
            mime = "video/mp2t" if self.path.endswith(".ts") else "application/vnd.apple.mpegurl"
        self.send_response(200)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            for offset in range(0, len(body), 65536):
                self.wfile.write(body[offset:offset+65536])
                if video:
                    time.sleep(.025)
        except (BrokenPipeError, ConnectionResetError):
            pass

server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
print(f"http://127.0.0.1:{server.server_port}", flush=True)
server.serve_forever()
