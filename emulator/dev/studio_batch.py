import re
import subprocess
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
TESTS = HERE / "tests" / "studio"
PORT = 8766


def source(name):
    harness, body = (TESTS / "harness.luau").read_text("utf-8"), (TESTS / (name + ".luau")).read_text("utf-8")
    return harness + "\n" + body + "\nfinish()\n"


class Handler(BaseHTTPRequestHandler):
    def name(self, prefix):
        found = re.fullmatch(prefix + r"/(\w+)", self.path)
        return found.group(1) if found and (TESTS / (found.group(1) + ".luau")).exists() else None

    def answer(self, code, body=b""):
        self.send_response(code)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        name = self.name("/probe")
        self.answer(200, source(name).encode("utf-8")) if name else self.answer(404)

    def do_POST(self):
        name = self.name("/result")

        if not name:
            return self.answer(404)

        body = self.rfile.read(int(self.headers["Content-Length"]))
        (TESTS / (name + ".expected")).write_bytes(body)
        print("captured", name, len(body.splitlines()), "lines", flush=True)
        self.answer(200)


def lines(text):
    out = {}

    for line in text.splitlines():
        label, sep, rest = line.partition(" => ")

        if sep:
            out[label] = rest

    return out


def ours(name):
    work = HERE / "_work" / "studio"
    work.mkdir(parents=True, exist_ok=True)
    script, out = work / (name + ".luau"), work / (name + ".out")
    script.write_text(source(name), "utf-8")

    done = subprocess.run(
        [sys.executable, str(HERE / "run.py"), str(script), "--seconds", "60", "--out", str(out)],
        cwd=HERE,
        capture_output=True,
        text=True,
    )

    if done.returncode:
        sys.exit(done.stderr[-2000:])

    text = out.read_text("utf-8", errors="replace")
    return lines("\n".join(l[7:] for l in text.splitlines() if l.startswith("print: ")))


def diff(name, quiet=False):
    want = lines((TESTS / (name + ".expected")).read_text("utf-8"))
    got = ours(name)
    wrong = [k for k in want if want[k] != got.get(k)]
    print(f"{name}: {len(want) - len(wrong)}/{len(want)} match")

    if not quiet:
        for k in wrong:
            print(f"- {k}\n    S {want[k][:300]}\n    E {str(got.get(k))[:300]}")


if __name__ == "__main__":
    if sys.argv[1] == "serve":
        ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
    elif sys.argv[1] == "all":
        for path in sorted(TESTS.glob("*.expected")):
            diff(path.stem, quiet=True)
    else:
        diff(sys.argv[2])