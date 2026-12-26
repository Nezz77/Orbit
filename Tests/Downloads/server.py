from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import time
import sys
import re

clip = Path("Resources/Wallpapers/Moonrise.mp4").read_bytes()

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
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
