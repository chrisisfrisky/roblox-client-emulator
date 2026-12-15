import http.server
import json
from pathlib import Path

PORT = 8799
OUT = Path(__file__).resolve().parent / "_work" / "headers.json"
SKIP = {"host", "content-length", "connection"}
seen = {}


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        kind = self.path.strip("/")
        seen[kind] = {k: v for k, v in self.headers.items() if k.lower() not in SKIP}
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b"ok")

    def log_message(self, *args):
        pass


server = http.server.HTTPServer(("127.0.0.1", PORT), Handler)
url = "http://127.0.0.1:%d/" % PORT
print("run this in your executor:")
print('game:HttpGet("%sHttpGet") request({Url = "%srequest", Method = "GET"})' % (url, url))

while not {"HttpGet", "request"} <= set(seen):
    server.handle_request()

OUT.parent.mkdir(exist_ok=True)
OUT.write_text(json.dumps(seen, indent=2), encoding="utf-8")
print("saved", OUT)
print("it holds your executor's ids, pass it with --headers only if you want the server to see them")
