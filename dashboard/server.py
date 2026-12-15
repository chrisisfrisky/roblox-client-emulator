import argparse
import base64
import ctypes
import gc
import json
import os
import re
import secrets
import shutil
import subprocess
import sys
import threading
import time
import traceback
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

import window
from analyze import analyze

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "emulator"))
import chain as chains
import executor
import tracestore
from chain import clean_scenario, lua_string, scenario_lua
from api import Api, NotFound

STREAM = re.compile(r"^/api/v2/(runs/[^/]+|activity)/stream$")
API = None

HERE = Path(__file__).resolve().parent
WORKSPACE = HERE.parent / "workspaces" / "workspace.sqlite"
SESSION = HERE / ".session.json"
STORAGE = HERE / ".webview"
EMULATOR = HERE.parent / "emulator"
GAMES = EMULATOR.parent / "games"
RUNS = HERE / "runs"
STATIC = HERE / "static"
MINE = EMULATOR.parent / "scripts"
SCRATCH = "-"
MINE_NAME = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9_ .()-]{0,80}\.(lua|luau|bin|txt)$")
SITE = re.compile(r"^[^\x00-\x1f=]{1,300}\|\d{1,6}\|\d{1,7}$")

CLASSES = [
    "Folder",
    "ScreenGui",
    "Frame",
    "TextLabel",
    "TextButton",
    "TextBox",
    "ImageLabel",
    "ScrollingFrame",
    "RemoteEvent",
    "UnreliableRemoteEvent",
    "RemoteFunction",
    "BindableEvent",
    "BindableFunction",
    "Part",
    "Model",
    "Configuration",
    "StringValue",
    "IntValue",
    "NumberValue",
    "BoolValue",
    "ObjectValue",
]

OBJECT_PATH = re.compile(r"^[A-Za-z]{1,40}(\.[^.\x00-\x1f]{1,100}){1,12}$")
TOKEN = secrets.token_urlsafe(24)
ENTRY = re.compile(r"^(\d+)(?:_\S+)?\s+\S+\s+(LocalScript|ModuleScript|Script)\s+(.+?)\s+(\d+)$")
RUN_ID = re.compile(r"^\d{8}-\d{6}-\d{3}_\d+$")

TYPES = {
    ".html": "text/html",
    ".js": "text/javascript",
    ".css": "text/css",
    ".woff2": "font/woff2",
    ".svg": "image/svg+xml",
}

WINDOWED = sys.stdout is None or Path(sys.executable).name.lower() == "pythonw.exe"

if WINDOWED:
    sys.stdout = sys.stderr = open(HERE / "dashboard.log", "a", buffering=1, encoding="utf-8")

PYTHON = (
    str(Path(sys.executable).with_name("python.exe"))
    if Path(sys.executable).name.lower() == "pythonw.exe"
    else sys.executable
)

NO_WINDOW = getattr(subprocess, "CREATE_NO_WINDOW", 0)

lock = threading.Lock()
processes = {}
starting = set()
MAX_RUNS = 3
trees = {}


def games():
    if not GAMES.is_dir():
        return []

    return sorted(p.name for p in GAMES.iterdir() if (p / "dump" / "_index.txt").is_file())


def known(game):
    return game == SCRATCH or game in games()


def folder_of(game):
    return MINE if game == SCRATCH else GAMES / game


def tree(game):
    if game == SCRATCH:
        return {"scripts": [], "remotes": [], "defaults": {"place": 0, "gameid": 0}, "files": {}}

    if game in trees:
        return trees[game]

    folder = GAMES / game / "dump"
    scripts, seen, files = [], set(), {}

    for line in (folder / "_index.txt").read_text("utf-8", "replace").splitlines():
        found = ENTRY.match(line)

        if not found:
            continue

        number, kind, path, size = found.groups()

        if path in seen:
            continue

        seen.add(path)

        if number not in files:
            match = sorted(folder.glob(number + "_*.bin")) or sorted((folder / "bc").glob(number + "_*.bin"))
            files[number] = (match[0], b"LPH" in match[0].read_bytes()) if match else None

        if files[number]:
            scripts.append(
                {"number": number, "kind": kind, "path": path, "size": int(size), "protected": files[number][1]}
            )

    remotes = []
    listing = folder / "_remotes.txt"

    if listing.is_file():
        for line in listing.read_text("utf-8", "replace").splitlines():
            kind, _, path = line.partition(" ")

            if path.strip():
                remotes.append({"kind": kind, "path": path.strip()})

    defaults = {"place": 0, "gameid": 0}
    notes = GAMES / game / "INSTRUCTIONS.md"

    if notes.is_file():
        text = notes.read_text("utf-8", "replace")

        for key, pattern in (("place", r"PlaceId\D{0,20}?(\d{5,})"), ("gameid", r"GameId[^\d\n]{0,30}?(\d{5,})")):
            found = re.search(pattern, text)

            if found:
                defaults[key] = int(found.group(1))

    trees[game] = {
        "scripts": scripts,
        "remotes": remotes,
        "defaults": defaults,
        "files": {n: f for n, f in files.items() if f},
    }

    return trees[game]


def mine():
    if not MINE.is_dir():
        return []

    return sorted(p.name for p in MINE.iterdir() if p.is_file() and MINE_NAME.match(p.name))


def mine_add(name, source, encoded):
    data = base64.b64decode(str(encoded), validate=True) if encoded else str(source or "").encode("utf-8")

    if not data.strip():
        raise ValueError("the script is empty")

    name = re.sub(r"[^A-Za-z0-9_ .()-]", "_", str(name or "")).strip(" .")
    stem, dot, suffix = name.rpartition(".")

    if not dot or suffix not in ("lua", "luau", "bin", "txt"):
        stem, suffix = name, "luau"

    stem = stem.lstrip(" .()-")[:60] or "script"
    MINE.mkdir(exist_ok=True)

    for count in range(1, 1000):
        path = MINE / ("%s%s.%s" % (stem, "" if count == 1 else " (%d)" % count, suffix))

        if not path.exists():
            path.write_bytes(data)
            return path.name

        if path.is_file() and path.read_bytes() == data:
            return path.name

    raise ValueError("too many scripts named %s" % stem)


def project(game):
    path = folder_of(game) / "project.json"

    try:
        data = json.loads(path.read_text("utf-8"))
        added = [a for a in data["add"] if a.get("class") in CLASSES and OBJECT_PATH.match(str(a.get("path")))]
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        added = []

    return {"add": added}


def chain_list(game):
    out = []

    for name in chains.names(folder_of(game)):
        try:
            data = chains.load(folder_of(game), name)

            out.append(
                {
                    "name": name,
                    "title": data.get("title") or name,
                    "about": data.get("about") or "",
                    "entry": data["entry"]["script"],
                }
            )
        except chains.ChainError as e:
            out.append({"name": name, "title": name, "about": "", "error": str(e)})

    return out


SAVED = "executor_files"


def saved_folder(game):
    if not known(game):
        raise ValueError("no such game")

    return folder_of(game) / SAVED


def saved_files(game):
    out = []

    for name, path in executor.Folder(saved_folder(game)).paths():
        out.append(
            {"name": name, "size": path.stat().st_size, "text": path.read_bytes()[:2000].decode("utf-8", "replace")}
        )

    return {"folder": saved_folder(game).relative_to(EMULATOR.parent).as_posix(), "files": out}


def saved_clear(game):
    shutil.rmtree(saved_folder(game), ignore_errors=True)
    return saved_files(game)


def game_files(game):
    if not known(game):
        raise ValueError("no such game")

    root = folder_of(game)
    out = []

    for folder, dirs, files in os.walk(root, followlinks=True):
        dirs[:] = sorted(d for d in dirs if not d.startswith(".") and d not in ("__pycache__", "chains", SAVED))

        for name in sorted(files):
            if name.endswith(chains.SOURCES):
                out.append(Path(folder, name).relative_to(root).as_posix())

                if len(out) >= 5000:
                    return out

    return out


def chain_get(game, name):
    path = chains.path_of(folder_of(game), name)

    if not path.is_file():
        raise ValueError("no chain %s" % name)

    data = json.loads(path.read_text("utf-8"))

    try:
        chains.validate(dict(data))
        error = None
    except chains.ChainError as e:
        error = str(e)

    return {"name": name, "chain": data, "error": error}


def chain_save(game, name, data):
    if not known(game):
        raise ValueError("no such game")

    chains.save(folder_of(game), name, data)
    return chain_get(game, name)


def chain_remove(game, name):
    path = chains.path_of(folder_of(game), name)

    if not path.is_file():
        return False

    path.unlink()
    return True


def number_in(value, low, high, default):
    if isinstance(value, bool) or not isinstance(value, (int, float)) or value != value:
        return default

    return min(max(value, low), high)


def start(request):
    game = request.get("game") or SCRATCH

    if not known(game):
        raise ValueError("no such game")

    data = tree(game)
    own = request.get("mine")
    plan = None
    given = {k: request[k] for k in chains.ENV_SETTINGS if request.get(k) is not None}
    chains.check_settings(given)
    env = dict(given)
    request = {k: v for k, v in request.items() if k not in chains.ENV_SETTINGS}

    if request.get("chain"):
        frozen = RUNS / str(request.get("replay_of") or "") / "chain.json"

        if RUN_ID.match(str(request.get("replay_of") or "")) and frozen.is_file():
            plan = chains.load_file(frozen)
        else:
            plan = chains.load(folder_of(game), request["chain"])

        settings = plan.get("settings") or {}
        env = dict({k: v for k, v in settings.items() if k in chains.ENV_SETTINGS}, **given)
        skipped = ("timeout", "steps", *chains.ENV_SETTINGS)
        request = dict({k: v for k, v in settings.items() if k not in skipped}, **request)

        if plan["entry"].get("env") == "executor":
            env["executor"] = True

        source = chains.script_file(folder_of(game), plan["entry"]["script"], MINE)
        number, own, protected = "0", None, b"LPH" in source.read_bytes()
        entry = {"path": plan["entry"].get("path") or "chains/" + request["chain"]}
        name = plan["entry"].get("name") or chains.stem_name(source)
    elif own is not None:
        if own not in mine():
            raise ValueError("no such file in scripts")

        source = MINE / own
        number, entry, protected = "0", {"path": "scripts/" + own}, b"LPH" in source.read_bytes()
        name = Path(own).stem
    else:
        number = request.get("number")

        if number not in data["files"]:
            raise ValueError("no such script")

        entry = next(s for s in data["scripts"] if s["number"] == number)
        source, protected = data["files"][number][0], entry["protected"]
        name = entry["path"].split(".")[-1]

    force = request.get("force") if isinstance(request.get("force"), dict) else {}
    force = {site: value for site, value in list(force.items())[:50] if SITE.match(site) and isinstance(value, bool)}
    watch = request.get("watch") if isinstance(request.get("watch"), list) else []
    watch = [str(v)[:100] for v in watch[:20] if str(v)]
    checks = request.get("checks")
    checks = bool(force) or (checks if isinstance(checks, bool) else not protected)
    added = project(game)["add"]
    extra = request.get("add") if isinstance(request.get("add"), list) else []

    for item in extra[:50]:
        if (
            not isinstance(item, dict)
            or item.get("class") not in CLASSES
            or not OBJECT_PATH.match(str(item.get("path")))
        ):
            raise ValueError("an added object needs a class from the list and a full path")

    added = [a for a in added if a["path"] not in {e["path"] for e in extra}] + [
        {"path": e["path"], "class": e["class"]} for e in extra[:50]
    ]

    config = {
        "game": game,
        "number": number,
        "mine": own,
        "chain": request["chain"] if plan else None,
        "path": entry["path"],
        "name": name,
        "protected": protected,
        "checks": checks,
        "force": force,
        "watch": watch,
        "added": len(added),
        "seconds": number_in(request.get("seconds"), 1, 3600, 60),
        "invent": request.get("invent") is True,
        "deferred": request.get("deferred") is True,
        "trace": request.get("trace") is True,
        "profile": request.get("profile") is True,
        "rig": "R6" if request.get("rig") == "R6" else "R15",
        "input": (
            str(request.get("input") or "")[:500]
            if re.fullmatch(r"[A-Za-z0-9 .;,_\-]*", str(request.get("input") or ""))
            else ""
        ),
        "player": re.sub(r"[^A-Za-z0-9_]", "", str(request.get("player") or ""))[:20] or "LocalName",
        "place": int(number_in(request.get("place"), 0, 2**53, 0)),
        "gameid": int(number_in(request.get("gameid"), 0, 2**53, 0)),
        "started": time.time(),
        "case": request.get("case") if isinstance(request.get("case"), int) else None,
        "experiment": request.get("experiment") if isinstance(request.get("experiment"), int) else None,
        "author": "agent" if request.get("author") == "agent" else "you",
        "add": added,
        "scenario": clean_scenario(request.get("scenario") or []),
        "inspect": int(number_in(request.get("inspect"), 0, 10**9, 0)),
        "replay_of": request.get("replay_of") if RUN_ID.match(str(request.get("replay_of") or "")) else None,
        "env": env,
        **given,
    }

    with lock:
        alive = [i for i, p in processes.items() if p["process"].poll() is None]

        if len(alive) >= MAX_RUNS:
            raise RuntimeError("%d runs are already going (stop one first)" % len(alive))

        now = time.time()
        run_id = time.strftime("%Y%m%d-%H%M%S", time.localtime(now)) + "-%03d_%s" % (int(now % 1 * 1000), number)
        folder = RUNS / run_id
        starting.add(run_id)

        try:
            folder.mkdir(parents=True)
            (folder / "config.json").write_text(json.dumps(config), "utf-8")
            dump = folder_of(game) / "dump"

            if source.suffix == ".txt":
                copy = folder / "script.luau"
                copy.write_bytes(source.read_bytes())
                source = copy

            if plan:
                frozen = folder / "chain.json"
                frozen.write_text(json.dumps(plan, indent=2), "utf-8")
                start = ["--chain", str(frozen), "--chain-game", str(folder_of(game))]
            else:
                start = [str(source), "--name=" + name]

                if (dump / "_index.txt").is_file():
                    start += ["--tree", str(dump)]

            command = [
                PYTHON,
                str(EMULATOR / "run.py"),
                *start,
                "--seconds",
                str(config["seconds"]),
                "--rig",
                config["rig"],
                "--player",
                config["player"],
                "--place",
                str(config["place"]),
                "--game",
                str(config["gameid"]),
                "--work",
                str(folder / "work"),
                "--events",
                str(folder / "events.jsonl"),
                "--out",
                str(folder / "out.txt"),
                "--head",
                "0",
            ]

            original = RUNS / config["replay_of"] if config["replay_of"] else None
            run_env = env

            if original and (original / "env.json").is_file():
                run_env = json.loads((original / "env.json").read_text("utf-8"))

            if run_env:
                (folder / "env.json").write_text(json.dumps(run_env), "utf-8")
                command += ["--env", str(folder / "env.json")]

            if run_env.get("persist_files"):
                if original:
                    saved = folder / "work" / SAVED

                    if (original / "files_before").is_dir():
                        shutil.copytree(original / "files_before", saved)
                else:
                    saved = saved_folder(game)

                    if saved.is_dir():
                        shutil.copytree(saved, folder / "files_before")

                command += ["--files-dir", str(saved)]

            if config["inspect"]:
                command += ["--inspect", str(config["inspect"])]

            if config["input"].strip():
                command += ["--input", config["input"]]

            if not plan and (dump / "_remotes.txt").is_file():
                command += ["--remotes", str(dump / "_remotes.txt")]

            for flag in ("invent", "deferred", "trace", "checks", "profile"):
                command.append(("--" if config[flag] else "--no-") + flag)

            command += ["--watch=" + value for value in watch]
            command += ["--force=%s=%s" % (site, "true" if value else "false") for site, value in force.items()]

            if added or config["scenario"]:
                setup = folder / "added.lua"

                setup.write_text(
                    "".join(
                        "R.add(%s, %s)\n"
                        % (lua_string(a["class"]), lua_string(a["path"].replace("LocalName", config["player"])))
                        for a in added
                    )
                    + scenario_lua(config["scenario"], config["player"]),
                    "utf-8",
                )

                command += ["--setup", str(setup)]

            log = open(folder / "runner.txt", "wb")

            try:
                process = subprocess.Popen(
                    command, cwd=str(EMULATOR), stdout=log, stderr=subprocess.STDOUT, creationflags=NO_WINDOW
                )
            except BaseException:
                log.close()
                raise

            processes[run_id] = {"process": process, "stopped": False}
            starting.discard(run_id)
        except BaseException:
            starting.discard(run_id)
            raise

    def finish():
        process.wait()
        log.close()
        shutil.rmtree(folder / "work", ignore_errors=True)

        if processes[run_id]["stopped"]:
            (folder / "stopped").write_text("", "utf-8")

        for hook in finished_hooks:
            try:
                hook(run_id)
            except Exception as problem:
                print("after run %s: %s" % (run_id, problem), file=sys.stderr)

    threading.Thread(target=finish, daemon=True).start()
    return run_id


finished_hooks = []


def stop(run_id=None):

    with lock:
        if run_id is None:
            alive = [i for i, p in processes.items() if p["process"].poll() is None]
            run_id = max(alive) if alive else None

        entry = processes.get(run_id)

        if entry and entry["process"].poll() is None:
            entry["stopped"] = True

            subprocess.run(
                ["taskkill", "/T", "/F", "/PID", str(entry["process"].pid)],
                capture_output=True,
                creationflags=NO_WINDOW,
            )

            return True

    return False


def remove_run(run_id):
    if not RUN_ID.match(str(run_id)):
        raise ValueError("bad run id")

    if run_id in alive_runs():
        raise ValueError("run %s is still running, stop it first" % run_id)

    folder = RUNS / run_id

    if not folder.is_dir():
        return False

    gc.collect()
    shutil.rmtree(folder, ignore_errors=True)

    if folder.exists():
        raise ValueError("could not remove every file of %s, something still has it open" % run_id)

    processes.pop(run_id, None)

    return True


def alive_runs():
    return sorted(i for i, p in processes.items() if p["process"].poll() is None)


stores = threading.Lock()


def store_of(folder):
    db = tracestore.connect(folder / "events.sqlite")

    try:
        with stores:
            tracestore.ingest(db, folder / "events.jsonl")
    except BaseException:
        db.close()
        raise

    return db


def rows_of(folder):
    if not (folder / "events.jsonl").is_file():
        return []

    db = store_of(folder)

    try:
        return [row for row in tracestore.rows(db) if isinstance(row, dict)]
    finally:
        db.close()


def log_of(run_id):
    if not RUN_ID.match(run_id):
        raise ValueError("no such run")

    path = RUNS / run_id / "out.txt"
    text = path.read_text("utf-8", "replace") if path.is_file() else ""
    lines = text.splitlines()

    return {"total": len(lines), "lines": [l[:500] for l in lines[-1500:]]}


def running(run_id):
    if run_id in starting:
        return True

    entry = processes.get(run_id)
    return entry is not None and entry["process"].poll() is None


def read_run(run_id):
    if not RUN_ID.match(run_id or ""):
        raise ValueError("no such run")

    folder = RUNS / run_id

    if not (folder / "config.json").is_file():
        raise ValueError("no such run")

    config = json.loads((folder / "config.json").read_text("utf-8"))
    live = running(run_id)
    stopped = (folder / "stopped").is_file() or (processes.get(run_id, {}).get("stopped", False))
    rows = rows_of(folder)

    result = analyze(
        rows,
        {
            "running": live,
            "stopped": stopped,
            "protected": config.get("protected"),
            "checks": config.get("checks"),
            "added": config.get("added"),
            "added_list": config.get("add") or [],
        },
    )

    if not live and not rows:
        runner = folder / "runner.txt"
        said = runner.read_text("utf-8", "replace").strip() if runner.is_file() else ""

        if not stopped:
            result["verdict"] = {
                "level": "bad",
                "text": "did not start: " + (said.splitlines()[-1][:300] if said else "no output"),
            }

        result["errors"].append({"t": 0, "n": 1, "text": said[-1500:] or "no events"})

    return {
        "id": run_id,
        "config": config,
        "running": live,
        "elapsed": time.time() - config["started"] if live else None,
        "events": len(rows),
        "result": result,
    }


class Handler(BaseHTTPRequestHandler):
    server_version = "dashboard"

    def log_message(self, *args):
        pass

    def reply(self, code, body, content="application/json"):
        if not isinstance(body, bytes):
            body = json.dumps(body).encode("utf-8")

        self.send_response(code)
        self.send_header("Content-Type", content + "; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "default-src 'self'; frame-ancestors 'none'")
        self.end_headers()
        self.wfile.write(body)

    def local(self):
        port = self.server.server_address[1]
        return self.headers.get("Host") in ("127.0.0.1:%d" % port, "localhost:%d" % port)

    def allowed(self):
        return self.local() and secrets.compare_digest(self.headers.get("X-Token", "").encode(), TOKEN.encode())

    def page(self, path):
        name = path.lstrip("/")

        if name in ("", "index.html"):
            body = (STATIC / "index.html").read_bytes().replace(b"__TOKEN__", TOKEN.encode())
            return self.reply(200, body, "text/html")

        if not re.fullmatch(r"js/[a-z0-9_]+\.js|[a-z0-9_]+\.(css|svg)|fonts/[a-z0-9_]+\.woff2", name):
            return self.reply(404, {"error": "not found"})

        file = STATIC / name

        if not file.is_file():
            return self.reply(404, {"error": "not found"})

        return self.reply(200, file.read_bytes(), TYPES[file.suffix])

    def v2(self, method, path, query, body):
        author = "agent" if self.headers.get("X-Author") == "agent" else "you"

        try:
            return self.reply(200, API.handle(method, path, query, body, author))
        except NotFound as problem:
            return self.reply(404, {"error": str(problem)})
        except RuntimeError as problem:
            return self.reply(409, {"error": str(problem)})
        except (ValueError, TypeError, KeyError) as problem:
            return self.reply(400, {"error": str(problem)})
        except Exception as problem:
            traceback.print_exc()
            return self.reply(500, {"error": "%s: %s" % (type(problem).__name__, problem)})

    def stream(self, path, query):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()

        try:
            after = int(query.get("after") or 0)
        except ValueError:
            after = 0

        started = time.time()

        def send(data, event=None):
            head = ("event: %s\n" % event) if event else ""
            self.wfile.write((head + "data: " + json.dumps(data) + "\n\n").encode("utf-8"))

        try:
            if path.endswith("/activity/stream"):
                while time.time() - started < 3600:
                    for row in API.ws.activity(query.get("game"), after, 200):
                        after = row["id"]
                        send(row)

                    self.wfile.write(b": alive\n\n")
                    self.wfile.flush()
                    API.ws.wait_activity(after, 15)

                return

            run_id = path.split("/")[4]
            filter_text = query.get("q", "")

            while time.time() - started < 3600:
                live = running(run_id)
                data = API.events(run_id, filter_text, after, 1000)

                for row in data["events"]:
                    after = row["seq"]
                    send(row)

                if not data["events"]:
                    self.wfile.write(b": alive\n\n")

                self.wfile.flush()

                if not live and not data["next"] and not data["events"]:
                    send({}, "end")
                    self.wfile.flush()

                    return

                if not data["next"]:
                    time.sleep(0.3)
        except (NotFound, ValueError) as problem:
            send({"error": str(problem)}, "error")
        except (ConnectionError, OSError):
            pass

    def do_GET(self):
        if not self.local():
            return self.reply(403, {"error": "wrong host"})

        url = urlsplit(self.path)
        query = {k: v[0] for k, v in parse_qs(url.query).items()}

        if STREAM.match(url.path):
            if not (self.local() and secrets.compare_digest(query.get("token", "").encode(), TOKEN.encode())):
                return self.reply(403, {"error": "reload the page"})

            return self.stream(url.path, query)

        if not url.path.startswith("/api/"):
            return self.page(url.path)

        if not self.allowed():
            return self.reply(403, {"error": "reload the page"})

        if url.path.startswith("/api/v2/"):
            return self.v2("GET", url.path, query, {})

        return self.reply(404, {"error": "not found"})

    def do_POST(self):
        if not self.allowed():
            return self.reply(403, {"error": "reload the page"})

        try:
            length = int(self.headers.get("Content-Length") or 0)

            if length > (16_000_000 if self.path == "/api/v2/scripts/add" else 4_000_000):
                raise ValueError("too big")

            request = json.loads(self.rfile.read(length) or b"{}")

            if not isinstance(request, dict):
                raise ValueError("bad request")

            if self.path.startswith("/api/v2/"):
                return self.v2("POST", urlsplit(self.path).path, {}, request)

            return self.reply(404, {"error": "not found"})
        except RuntimeError as problem:
            return self.reply(409, {"error": str(problem)})
        except ValueError as problem:
            return self.reply(400, {"error": str(problem)})


def fail(message):
    if WINDOWED:
        ctypes.windll.user32.MessageBoxW(None, message, "roblox-client-emulator", 0x10)

    raise SystemExit(message)


def open_browser(url):
    for path in (
        r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
    ):
        if Path(path).is_file():
            subprocess.Popen([path, "--app=" + url])
            return

    webbrowser.open(url)


def main():
    parser = argparse.ArgumentParser(description="local dashboard for the emulator")
    parser.add_argument("--port", type=int, default=8770)
    parser.add_argument("--open", action="store_true", help="open it in its own window")
    parser.add_argument("--browser", action="store_true", help="with --open: an Edge app window instead")
    args = parser.parse_args()

    if not (EMULATOR / "host" / "build" / "emuhost.exe").is_file():
        fail("build the host first: python host/build.py")

    app = args.open and not args.browser and window.available()
    url = "http://127.0.0.1:%d/" % args.port

    class Server(ThreadingHTTPServer):
        allow_reuse_address = False
        daemon_threads = True

    try:
        server = Server(("127.0.0.1", args.port), Handler)
    except OSError:
        try:
            url = json.loads(SESSION.read_text("utf-8"))["url"] + "/"
        except (OSError, ValueError, KeyError):
            pass

        print("port %d is taken (is the dashboard already running?)" % args.port)

        if app:
            window.run(url, STORAGE)
        elif args.open:
            open_browser(url)

        return

    global API

    API = Api(sys.modules[__name__], WORKSPACE)
    port = server.server_address[1]
    url = "http://127.0.0.1:%d/" % port
    SESSION.write_text(json.dumps({"url": "http://127.0.0.1:%d" % port, "token": TOKEN}), "utf-8")
    print("dashboard on", url, "(close the window to quit)" if app else "(ctrl+c to quit)")

    try:
        if app:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            window.run(url, STORAGE)
            server.shutdown()
        else:
            if args.open:
                open_browser(url)

            server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        for run_id in alive_runs():
            stop(run_id)

        try:
            SESSION.unlink()
        except OSError:
            pass


if __name__ == "__main__":
    main()