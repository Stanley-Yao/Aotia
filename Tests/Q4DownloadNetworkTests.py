"""Exercise URLSession success, HTTP failure and cancellation without a 1 GB download."""
import http.server
import subprocess
import sys
import threading
import time

DATA = bytes([0x47, 0x47, 0x55, 0x46, 3, 0, 0, 0] + [8] * 24)

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass
    def do_GET(self):
        if self.path == '/slow':
            time.sleep(1)
        self.send_response(503 if self.path == '/fail' else 200)
        self.send_header('Content-Length', str(len(DATA)))
        self.end_headers()
        try:
            self.wfile.write(DATA)
        except (BrokenPipeError, ConnectionResetError):
            pass

with http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler) as server:
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        subprocess.run([sys.argv[1], f'http://127.0.0.1:{server.server_port}'], check=True)
    finally:
        server.shutdown()
print('PASS: real URLSession download, HTTP rejection, network cancellation')
