import json
import queue
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

PORT = 8765
CACHE = Path(__file__).resolve().parent / "rbx" / "data" / "oracle_cache.json"
SCRIPT = Path(__file__).resolve().parent / "studio" / "studio_bridge.luau"


class Oracle:
    def __init__(self):
        self.cache = json.loads(CACHE.read_text(encoding="utf-8")) if CACHE.exists() else {}
        self.jobs = queue.Queue()
        self.replies = {}
        self.arrived = threading.Condition()
        self.server = None
        self.next = 0
        self.loaded = len(self.cache)
        self.alive = False
        self.asked = self.answered = self.missed = 0

    def serve(self):
        oracle = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def reply(self, body):
                data = body.encode()
                self.send_response(200)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

            def do_GET(self):
                if self.path == "/bridge":
                    self.reply(SCRIPT.read_text(encoding="utf-8"))
                    return

                oracle.alive = True

                try:
                    self.reply(oracle.jobs.get(timeout=2))
                except queue.Empty:
                    self.reply("")

            def do_POST(self):
                message = json.loads(self.rfile.read(int(self.headers["Content-Length"])))

                with oracle.arrived:
                    oracle.replies[message["id"]] = message
                    oracle.arrived.notify_all()

                self.reply("")

        self.server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def ask(self, request):
        self.asked += 1

        if request in self.cache:
            self.answered += 1
            return self.cache[request]

        if self.server is None:
            self.missed += 1
            return ""

        job = json.loads(request)
        self.next += 1
        job["id"] = self.next
        self.jobs.put(json.dumps(job))

        with self.arrived:
            if not self.arrived.wait_for(lambda: job["id"] in self.replies, timeout=20 if self.alive else 90):
                self.missed += 1
                return ""

            message = self.replies.pop(job["id"])

        if "results" not in message:
            self.missed += 1
            return ""

        answer = json.dumps(message["results"], separators=(",", ":"))
        self.cache[request] = answer
        self.answered += 1

        return answer

    def close(self):
        if len(self.cache) != self.loaded:
            spare = CACHE.with_name(CACHE.name + ".new")
            spare.write_text(json.dumps(self.cache, indent=0, sort_keys=True), encoding="utf-8")
            spare.replace(CACHE)

        if self.server:
            self.server.shutdown()