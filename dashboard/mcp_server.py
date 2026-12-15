import json
import subprocess
import sys
import time
from urllib.parse import quote as url_quote
import urllib.error
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
SESSION = HERE / ".session.json"
PROTOCOLS = ("2025-06-18", "2025-03-26", "2024-11-05")
started_here = None


class Problem(Exception):
    pass


def quote(text):
    return url_quote(str(text), safe="")


def session():
    if SESSION.is_file():
        try:
            data = json.loads(SESSION.read_text("utf-8"))
            request("GET", "/api/v2/games", data=data, quick=True)

            return data
        except (ValueError, Problem, OSError):
            pass

    return start_dashboard()


def start_dashboard():
    global started_here

    for port in ("8770", "0"):
        try:
            SESSION.unlink()
        except OSError:
            pass

        started_here = subprocess.Popen(
            [sys.executable, str(HERE / "server.py"), "--port", port],
            cwd=str(HERE.parent),
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )

        for _ in range(100):
            if started_here.poll() is not None:
                break

            if SESSION.is_file():
                try:
                    return json.loads(SESSION.read_text("utf-8"))
                except ValueError:
                    pass

            time.sleep(0.1)

    raise Problem("could not start the dashboard server (python dashboard/server.py); is the host built?")


connection = {}


def request(method, path, body=None, data=None, quick=False):
    data = data or connection.get("session")

    if data is None:
        data = connection["session"] = session()

    req = urllib.request.Request(
        data["url"] + path,
        method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"X-Token": data["token"], "X-Author": "agent", "Content-Type": "application/json"},
    )

    try:
        with urllib.request.urlopen(req, timeout=5 if quick else 300) as reply:
            return json.loads(reply.read())
    except urllib.error.HTTPError as error:
        try:
            said = json.loads(error.read()).get("error")
        except ValueError:
            said = None

        raise Problem("%s (%d)" % (said or "request failed", error.code))
    except (urllib.error.URLError, ConnectionError, TimeoutError) as error:
        if quick:
            raise Problem(str(error))

        connection.pop("session", None)
        raise Problem("the dashboard server did not answer (%s); call again to reconnect" % error)


def get(path, **query):
    from urllib.parse import urlencode

    query = {k: v for k, v in query.items() if v is not None}
    return request("GET", path + ("?" + urlencode(query) if query else ""))


def post(path, body):
    return request("POST", path, body)


def clip(text, n=300):
    text = str(text)
    return text if len(text) <= n else text[:n] + "…"


def run_view(data, parts):
    result = data["result"]
    config = data["config"]

    out = {
        "id": data["id"],
        "script": (
            "chain:" + config["chain"]
            if config.get("chain")
            else ("mine:" + config["mine"]) if config.get("mine") else "dump:%s" % config.get("number")
        ),
        "path": config.get("path"),
        "running": data["running"],
        "verdict": result["verdict"]["text"],
        "level": result["verdict"]["level"],
        "events": data["events"],
        "stats": result["stats"],
        "settings": {
            k: config.get(k) for k in ("seconds", "rig", "invent", "deferred", "trace", "checks", "force", "watch")
        },
    }

    if "trust" in parts:
        out["trust"] = result["trust"]

    if "blockers" in parts:
        out["blockers"] = result["blockers"][:50]

    if "network" in parts:
        out["network"] = {
            "remotes": [
                {k: r.get(k) for k in ("method", "target", "count", "first", "last", "every", "encrypted")}
                | {"sample": r["samples"][0]["args"] if r.get("samples") else None}
                for r in result["network"]["remotes"][:50]
            ],
            "listens": result["network"]["listens"][:50],
        }

    if "checks" in parts:
        out["checks"] = [
            {k: c.get(k) for k in ("site", "line", "op", "a", "b", "r", "n", "level", "forced")}
            for c in result["checks"][:80]
        ]

    if "errors" in parts:
        out["errors"] = [clip(e["text"], 600) for e in result["errors"][:20]]
        out["caught"] = [clip(c["text"], 200) for c in result.get("caught", [])[:20]]

    if "output" in parts:
        out["output"] = [clip(o["kind"] + ": " + o["text"], 300) for o in result["output"][:60]]

    if "overview" in parts:
        overview = result["overview"]

        out["overview"] = {
            "services": overview["services"][:40],
            "creates": overview["creates"][:40],
            "writes": overview["writes"][:40],
            "reads": overview["reads"][:40],
            "timers": overview["timers"][:20],
        }

    if data.get("pins"):
        out["pins"] = [{"seq": p["seq"], "text": p["text"], "author": p["author"]} for p in data["pins"]]

    return out


def render(event):
    parts = ["%d" % event["seq"], "%.2f" % (event.get("t") or 0), "th%s" % event.get("th", "-"), event.get("k", "")]

    if event.get("k") == "check":
        parts.append(
            "%s %s %s -> %s%s"
            % (
                event.get("a"),
                event.get("api") or "==",
                event.get("b"),
                event.get("r"),
                " forced" if event.get("forced") else "",
            )
        )
    elif event.get("line") and not event.get("args"):
        parts.append(event["line"])
    else:
        parts.append(event.get("api") or "")

        if event.get("target"):
            parts.append(event["target"])

        if event.get("args") is not None:
            parts.append("(" + ", ".join(show(a) for a in listed(event["args"])) + ")")

        if event.get("ret") is not None:
            parts.append(
                ("->" if event.get("ok", 1) else "-> ERR") + " " + ", ".join(show(r) for r in listed(event["ret"]))
            )

    if event.get("site"):
        parts.append("@" + event["site"] + (":%s" % event["ln"] if event.get("ln") else ""))

    return clip(" ".join(parts), 600)


def listed(value):
    return value if isinstance(value, list) else []


def show(value):
    if not isinstance(value, dict):
        return str(value)

    kind = value.get("type")

    if kind == "Instance":
        return value.get("path") or "<%s>" % value.get("class")

    if kind == "string":
        return json.dumps(value.get("v", ""), ensure_ascii=False) + (
            "…(%d)" % value["n"] if value.get("n", 0) > len(value.get("v", "")) else ""
        )

    if kind == "buffer":
        return "buffer[%s]%s" % (value.get("n"), value.get("hex", ""))

    if kind == "boolean":
        return "true" if value.get("v") else "false"

    if "v" in value:
        return str(value["v"]) if kind == "number" else "%s(%s)" % (kind, value["v"])

    return kind or "?"


def wait_for(run_id, timeout):
    deadline = time.time() + max(1, min(float(timeout or 120), 600))

    while True:
        data = get("/api/v2/runs/" + quote(run_id))

        if not data["running"] or time.time() > deadline:
            return data

        time.sleep(0.5)


TOOLS = []


def tool(name, description, properties, required=()):
    def register(fn):
        TOOLS.append(
            {
                "name": name,
                "description": description,
                "inputSchema": {"type": "object", "properties": properties, "required": list(required)},
                "fn": fn,
            }
        )

        return fn

    return register


S = {"type": "string"}
I = {"type": "integer"}
B = {"type": "boolean"}

GAME = {
    "type": "string",
    "description": "game folder name from list_games, or - for single scripts in scripts with no game",
}

RUN = {"type": "string", "description": "run id"}

SETTINGS = {
    "type": "object",
    "description": "seconds (virtual, default 60), rig R15|R6, invent, deferred, trace (typed engine calls and the "
    "script's property reads, needed for call/read events and the surface), checks (record comparisons), profile "
    "(instructions per function and pc, library calls, buffer.create sizes; slower), input, player, place, gameid. "
    "executor settings: executor (bool, executor globals), network (bool, real HTTP), mock_network {url pattern with "
    "optional *: {status, body}} (wins over real), files {path: text} (executor files at start), persist_files (bool, "
    "writefile is kept per game), hwid, executor_name. http, chunk (loadstring) and file events are queryable as "
    "kind:http, kind:chunk, kind:file",
}

CHANGE = {
    "type": "object",
    "description": "force {site: true|false} (sites from a run's checks), add [{class, path}], watch [values], "
    "settings {…}, scenario [{fire: remote path, at: seconds, args: [json]} (the server fires OnClientEvent) | "
    "{reply: remote path, values: [json]} (the server answers InvokeServer)]",
}

TARGET = {
    "type": "string",
    "description": "kind:id - case:3, run:<id>, event:<run>:<seq>, site:<chunk|proto|pc>, instance:<path>, string:<text>, "
    "value:<text>, check:<site>, remote:<path>, script:<ref>, experiment:<id>, finding:<id>",
}


@tool("list_games", "games with a dump, and which runs are going now", {})
def list_games(_):
    return get("/api/v2/games")


@tool(
    "list_scripts",
    "scripts of a game (dumped ones as dump:<n>, scripts as mine:<file>, chains as chain:<name>), with protected "
    "flag, case and last run",
    {
        "game": GAME,
        "grep": {"type": "string", "description": "only paths containing this"},
        "protected_only": B,
        "limit": I,
    },
    ["game"],
)
def list_scripts(a):
    rows = get("/api/v2/scripts", game=a["game"])["scripts"]
    grep = (a.get("grep") or "").lower()
    out = []

    for s in rows:
        if grep and grep not in s["path"].lower():
            continue

        if a.get("protected_only") and not s.get("protected"):
            continue

        out.append(
            "%s %s%s%s%s"
            % (
                s["ref"],
                s["path"],
                " prot" if s.get("protected") else "",
                " case:%s" % s["case"] if s.get("case") else "",
                " last:%s %s" % (s["last"]["id"], s["last"]["verdict"]["text"]) if s.get("last") else "",
            )
        )

    limit = int(a.get("limit") or 100)

    return (
        "\n".join(out[:limit])
        + ("\n… %d more" % (len(out) - limit) if len(out) > limit else "")
        + "\n(%d scripts)" % len(out)
    )


@tool(
    "get_game", "a game's remotes, default place/game ids and the objects added to its tree", {"game": GAME}, ["game"]
)
def get_game(a):
    data = get("/api/v2/tree", game=a["game"])

    return {
        "remotes": data["remotes"],
        "defaults": data["defaults"],
        "added": data["added"],
        "classes": data["classes"],
    }


@tool(
    "list_chains",
    "a game's chains: setups that start several scripts in order, mount modules, add objects and script the server. "
    "run one with start_run script chain:<name>; the person edits the same files on the dashboard",
    {"game": GAME},
    ["game"],
)
def list_chains(a):
    return get("/api/v2/chains", game=a["game"])["chains"]


@tool("get_chain", "one chain's json and whether it is valid", {"game": GAME, "name": S}, ["game", "name"])
def get_chain(a):
    return get("/api/v2/chains/" + quote(a["name"]), game=a["game"])


@tool(
    "save_chain",
    "create or replace a chain (games/<game>/chains/<name>.json). keys: title, about, entry {script, path, name}, "
    "then [{script, path, class, after (s), env: script|executor}], tree (mount the dump, default true), mount [{class, path, file} or "
    "{class, under, glob, numbers [lo, hi]}], add [{class, path}], script_for {module path: script path}, scenario "
    '[{reply, values} | {fire|invoke, at, args}] ({"$buffer": hex} for buffers), lua (extra setup), settings '
    "{seconds, timeout, executor, network, mock_network, files, persist_files, hwid, executor_name, ...}. files are "
    "paths inside the game folder",
    {"game": GAME, "name": S, "chain": {"type": "object"}},
    ["game", "name", "chain"],
)
def save_chain(a):
    return post("/api/v2/chains/" + quote(a["name"]), {"game": a["game"], "chain": a["chain"]})


@tool(
    "remove_chain", "delete a chain file (games/<game>/chains/<name>.json)", {"game": GAME, "name": S}, ["game", "name"]
)
def remove_chain(a):
    return post("/api/v2/chains/" + quote(a["name"]) + "/remove", {"game": a["game"]})


@tool("remove_run", "delete one run folder and its events. refuses a run that is still going", {"run": RUN}, ["run"])
def remove_run(a):
    return post("/api/v2/runs/" + quote(a["run"]) + "/remove", {})


@tool(
    "clean_runs",
    "delete many runs at once. dry_run (default true) only lists what would go. by default keeps runs that a case "
    "still points at (experiments, baselines, pins, finding evidence) and runs still going; all: true drops that "
    "protection. older_than_hours keeps newer runs",
    {"game": GAME, "dry_run": B, "all": B, "older_than_hours": {"type": "number"}},
)
def clean_runs(a):
    return post("/api/v2/runs/clean", {k: a[k] for k in ("game", "dry_run", "all", "older_than_hours") if k in a})


@tool(
    "remove_case",
    "delete a case with its questions, findings and experiments (their runs stay; clean_runs removes them)",
    {"case": I},
    ["case"],
)
def remove_case(a):
    return post("/api/v2/cases/%d/remove" % a["case"], {})


@tool(
    "remove_item",
    "delete one finding, question, note, pin or experiment by id",
    {"kind": {"type": "string", "enum": ["findings", "questions", "notes", "pins", "experiments"]}, "id": I},
    ["kind", "id"],
)
def remove_item(a):
    return post("/api/v2/%s/%d/remove" % (a["kind"], a["id"]), {})


@tool(
    "clear",
    "empty one of a game's lists: activity, messages, notes, labels or pins",
    {"game": GAME, "what": {"type": "string", "enum": ["activity", "messages", "notes", "labels", "pins"]}},
    ["game", "what"],
)
def clear(a):
    return post("/api/v2/clear/" + quote(a["what"]), {"game": a["game"]})


@tool(
    "start_run",
    "run a script in the emulator. returns the run id at once; use wait_run for the result. prefer run_experiment "
    "inside a case, so the person sees what was tried",
    {
        "game": GAME,
        "script": {"type": "string", "description": "dump:<n>, mine:<file> or chain:<name>"},
        "settings": SETTINGS,
        "force": {"type": "object"},
        "watch": {"type": "array", "items": S},
        "add": {"type": "array", "items": {"type": "object"}},
        "case": I,
    },
    ["game", "script"],
)
def start_run(a):
    body = dict(a.get("settings") or {}, game=a["game"], script=a["script"])

    for key in ("force", "watch", "add", "case"):
        if a.get(key) is not None:
            body[key] = a[key]

    return post("/api/v2/runs", body)


@tool(
    "wait_run",
    "wait until a run ends (or the timeout passes) and return its summary",
    {"run": RUN, "timeout": {"type": "number", "description": "seconds, at most 600"}},
    ["run"],
)
def wait_run(a):
    return run_view(wait_for(a["run"], a.get("timeout")), {"trust", "blockers", "errors"})


@tool("stop_run", "stop a run", {"run": RUN}, ["run"])
def stop_run(a):
    return post("/api/v2/runs/%s/stop" % quote(a["run"]), {})


@tool(
    "get_run",
    "summary of a run. parts: trust, blockers, network, checks, errors, output, overview (default trust, blockers, errors)",
    {"run": RUN, "parts": {"type": "array", "items": S}},
    ["run"],
)
def get_run(a):
    parts = set(a.get("parts") or ["trust", "blockers", "errors"])
    return run_view(get("/api/v2/runs/" + quote(a["run"])), parts)


@tool(
    "list_runs",
    "runs, newest first",
    {"game": GAME, "case": I, "script": S, "limit": I},
)
def list_runs(a):
    rows = get(
        "/api/v2/runs", game=a.get("game"), case=a.get("case"), script=a.get("script"), limit=a.get("limit") or 20
    )

    return (
        "\n".join(
            "%s %s %s%s %s events, %s sent%s"
            % (
                r["id"],
                r["script"],
                "[running] " if r["running"] else "",
                r["verdict"]["text"],
                r["events"],
                r["sent"],
                " (exp %s)" % r["experiment"] if r.get("experiment") else "",
            )
            for r in rows["runs"]
        )
        or "no runs"
    )


@tool(
    "query_events",
    "events of a run, one line each: seq t thread kind api target (args) -> results @site:line. filter: kind:call "
    'api:buffer.* th:1 t:0..5 seq:100..200 site:<chunk>|14|* target:Players.* "text" (* wildcard; terms and-ed, '
    "same field twice or-ed). kinds: touch call send print warn engine check main time count report exit",
    {
        "run": RUN,
        "filter": S,
        "after": {"type": "integer", "description": "only events with seq above this"},
        "limit": I,
        "last": {
            "type": "boolean",
            "description": "the newest matching events instead of the oldest (how a run ended)",
        },
    },
    ["run"],
)
def query_events(a):
    limit = max(1, min(int(a.get("limit") or 100), 500))

    data = get(
        "/api/v2/runs/%s/events" % quote(a["run"]),
        q=a.get("filter") or "",
        after=a.get("after") or 0,
        limit=limit,
        last=1 if a.get("last") else None,
    )

    lines = [render(e) for e in data["events"]]

    tail = "(%d shown of %d events in the run%s)" % (
        len(lines),
        data["total"],
        ", more after seq %s" % data["next"] if data["next"] else "",
    )

    return "\n".join(lines + [tail])


@tool(
    "events_around",
    "the events just before and after one event of a run",
    {"run": RUN, "seq": I, "before": I, "after": I},
    ["run", "seq"],
)
def events_around(a):
    seq = int(a["seq"])
    low, high = max(1, seq - int(a.get("before") or 15)), seq + int(a.get("after") or 15)
    data = get("/api/v2/runs/%s/events" % quote(a["run"]), q="seq:%d..%d" % (low, high), limit=high - low + 1)

    return "\n".join(("> " if e["seq"] == seq else "  ") + render(e) for e in data["events"]) or "no such events"


@tool(
    "inspect_event",
    "stop a replay of a run at one event and return the script's stack there: per frame its site and line, every "
    "register (r0.. of the frame, params first), upvalues and constants (no local names: dumped bytecode has none). "
    "same=false means the replay did not reach the same event, so the stack may not be the run's",
    {
        "run": RUN,
        "seq": I,
        "constants": {"type": "boolean", "description": "include each frame's constants (default false)"},
    },
    ["run", "seq"],
)
def inspect_event(a):
    data = post("/api/v2/runs/%s/inspect" % quote(a["run"]), {"seq": int(a["seq"])})
    lines = ["event: " + (data.get("event") or "-").strip(), "replay reached the same event: %s" % data["same"]]

    if data.get("note"):
        lines.append(data["note"])

    for i, f in enumerate(data["frames"]):
        lines.append(
            "%s %s line %s%s"
            % ("now" if i == 0 else "caller %d" % i, f["site"], f["line"], " " + f["name"] if f.get("name") else "")
        )

        lines += ["  r%d%s %s" % (r, " (arg)" if r < f["params"] else "", v) for r, v in enumerate(f["registers"])]
        lines += ["  u%d %s" % (u, v) for u, v in enumerate(f["upvalues"])]

        if a.get("constants"):
            lines += ["  k%d %s" % (k, v) for k, v in enumerate(f["constants"])]
        else:
            lines.append("  (%d constants)" % f["constant_count"])

    return "\n".join(lines)


@tool(
    "get_story",
    "a run cut into phases where the kind of activity changes (set up, asked the environment, waited, repeated X, "
    "sent, died), with counts and seq ranges; read this before reading events",
    {"run": RUN},
    ["run"],
)
def get_story(a):
    data = get("/api/v2/runs/%s/story" % quote(a["run"]))
    lines = []

    for p in data.get("phases", []):
        lines.append(
            "#%d-%d %.2fs %s: %d events; %s"
            % (
                p["from"],
                p["to"],
                p["t0"] or 0,
                p["title"],
                p["events"],
                ", ".join("%s x%d" % (n, c) for n, c in p["top"]),
            )
        )

        lines += ["   error: " + clip(e, 300) for e in p.get("errors") or []]

    if data.get("ended"):
        lines.append("ended: %s %s" % (data["ended"].get("status"), clip(data["ended"].get("text") or "", 300)))

    return "\n".join(lines) or "no events"


@tool(
    "get_surface",
    "every distinct question the script put to the engine (property reads, engine calls) with the answers, where the "
    "answer came from (settings, emulator, invented) and whether the value showed up in a comparison. needs trace",
    {"run": RUN, "grep": S, "compared_only": B, "limit": I},
    ["run"],
)
def get_surface(a):
    data = get("/api/v2/runs/%s/surface" % quote(a["run"]))
    grep = (a.get("grep") or "").lower()

    rows = [
        q
        for q in data.get("questions", [])
        if (not grep or grep in q["asked"].lower()) and (q["compared"] or not a.get("compared_only"))
    ]

    limit = int(a.get("limit") or 80)

    lines = [
        "%s = %s  (x%d, %s%s) #%d"
        % (
            clip(q["asked"], 160),
            " | ".join(clip(x, 80) for x, _ in q["answers"]),
            q["n"],
            q["source"],
            ", compared" if q["compared"] else "",
            q["first"],
        )
        for q in rows[:limit]
    ]

    return "\n".join(lines + ["(%d of %d questions)" % (min(limit, len(rows)), data.get("total", 0))])


@tool(
    "list_strings",
    "every string that crossed between the script and the engine, once, with where it went",
    {"run": RUN, "grep": S, "limit": I},
    ["run"],
)
def list_strings(a):
    data = get("/api/v2/runs/%s/strings" % quote(a["run"]))
    grep = (a.get("grep") or "").lower()
    rows = [x for x in data["strings"] if not grep or grep in x["text"].lower()]
    limit = int(a.get("limit") or 100)

    return "\n".join(
        "%s (len %d, x%d, via %s) #%d"
        % (json.dumps(clip(x["text"], 200), ensure_ascii=False), x["length"], x["n"], ", ".join(x["apis"]), x["first"])
        for x in rows[:limit]
    ) + "\n(%d strings)" % len(rows)


@tool(
    "get_profile",
    "for a run made with profile: script functions by instructions with their hot pcs and opcodes (a dispatch loop "
    "stands out), library and fast calls, decoding signs and buffer.create sizes",
    {"run": RUN},
    ["run"],
)
def get_profile(a):
    data = get("/api/v2/runs/%s/profile" % quote(a["run"]))

    if not data.get("protos"):
        return data.get("note") or "no profile"

    lines = []

    for p in data["protos"][:15]:
        lines.append(
            "%.1f%% %s %s line %s: %d instructions, %d of %d pcs run"
            % (100 * p["share"], p["proto"], p.get("name") or "", p["line"], p["steps"], p["pcs_run"], p["size"])
        )

        lines += ["   pc %d x%d %s (line %s)" % (h["pc"], h["n"], h["op"], h["line"]) for h in p["hot"][:8]]

    lines.append("decoding signs: " + (", ".join("%s x%d" % (n, c) for n, c in data["decode"]) or "none"))
    lines.append("buffer.create sizes: " + (", ".join("%s x%d" % (n, c) for n, c in data["buffer_sizes"]) or "none"))
    lines.append("library calls: " + ", ".join("%s x%d" % (n, c) for n, c in data["calls"][:30]))

    return "\n".join(lines)


@tool(
    "find_value_origin",
    "the engine calls and reads that took or gave exactly this value (as shown in a comparison or event). a match of "
    "values, not data flow: a value the script computed is not followed",
    {"run": RUN, "value": S},
    ["run", "value"],
)
def find_value_origin(a):
    data = get("/api/v2/runs/%s/origin" % quote(a["run"]), value=a["value"])

    return (
        "\n".join(
            "#%d %s %s %s %d %s"
            % (m["seq"], m["api"] or m["k"], m["target"] or "", m["side"], m["index"], m.get("site") or "")
            for m in data["matches"]
        )
        or "no engine call took or gave exactly this value"
    )


@tool("get_log", "the text output of a run (the end of it)", {"run": RUN, "lines": I}, ["run"])
def get_log(a):
    data = get("/api/v2/runs/%s/log" % quote(a["run"]))
    n = max(1, min(int(a.get("lines") or 80), 1500))

    return "\n".join(data["lines"][-n:]) + "\n(%d lines in all)" % data["total"]


@tool(
    "compare_runs",
    "two runs aligned by what each event is: where they first differ, how many events only one has, what was set up "
    "differently, and the aligned events after the first difference",
    {"a": RUN, "b": RUN, "window": I},
    ["a", "b"],
)
def compare_runs(a):
    data = get("/api/v2/compare", a=a["a"], b=a["b"], window=min(int(a.get("window") or 60), 400))

    lines = [
        "identical" if data["identical"] else "same for the first %d events" % data["same_start"],
        "events: a %d, b %d; only in a %d, only in b %d"
        % (data["events"][0], data["events"][1], data["only_a"], data["only_b"]),
        "setup differs: "
        + (", ".join("%s %s -> %s" % (s["setting"], s["a"], s["b"]) for s in data["setup"]) or "nothing"),
    ]

    if data["first"]:
        lines += ["first difference:", "  a: " + data["first"]["a_text"], "  b: " + data["first"]["b_text"], "aligned:"]

        for row in data["aligned"]:
            if row["op"] == "same":
                lines.append("  = %d same" % row["n"])
            else:
                lines.append("  %s %s" % ("-" if row["op"] == "a" else "+", clip(row["text"], 300)))

    return "\n".join(lines)


@tool("list_cases", "the cases (investigations) of a game", {"game": GAME}, ["game"])
def list_cases(a):
    rows = get("/api/v2/cases", game=a["game"])["cases"]

    return (
        "\n".join(
            "case %d [%s] %s (%s) baseline %s; %d open questions, %d findings, %d experiments"
            % (
                c["id"],
                c["state"],
                c["title"],
                c.get("script"),
                c.get("baseline"),
                c["questions_open"],
                c["findings"],
                c["experiments"],
            )
            for c in rows
        )
        or "no cases"
    )


@tool(
    "get_case",
    "a case: goal, baseline, state of the newest run against the baseline, open questions, findings, experiments",
    {"case": I},
    ["case"],
)
def get_case(a):
    c = get("/api/v2/cases/%d" % int(a["case"]))
    state = c["state_line"]

    return {
        "id": c["id"],
        "title": c["title"],
        "goal": c["goal"],
        "state": c["state"],
        "script": c["script"],
        "baseline": c["baseline"],
        "latest": state.get("latest") and {k: state["latest"][k] for k in ("id", "verdict", "events", "experiment")},
        "against_baseline": state.get("against_baseline"),
        "questions": [
            {"id": q["id"], "text": q["text"], "state": q["state"], "author": q["author"]} for q in c["questions"]
        ],
        "findings": [
            {"id": f["id"], "text": f["text"], "evidence": f["evidence"], "author": f["author"]} for f in c["findings"]
        ],
        "experiments": [
            {
                "id": e["id"],
                "title": e["title"],
                "run": e["run"],
                "result": e["result"] and e["result"]["text"],
                "author": e["author"],
            }
            for e in c["experiments"][:40]
        ],
    }


@tool(
    "create_case",
    "start an investigation of a script. runs it once and makes that run the baseline",
    {
        "game": GAME,
        "script": {"type": "string", "description": "dump:<n>, mine:<file> or chain:<name>"},
        "title": S,
        "goal": S,
        "settings": SETTINGS,
    },
    ["game", "script"],
)
def create_case(a):
    c = post(
        "/api/v2/cases", {k: a.get(k) for k in ("game", "script", "title", "goal", "settings") if a.get(k) is not None}
    )

    return {"case": c["id"], "baseline": c["baseline"]}


@tool(
    "update_case",
    "change a case: title, goal, state (open|stuck|done) or baseline (a run id)",
    {"case": I, "title": S, "goal": S, "state": S, "baseline": RUN},
    ["case"],
)
def update_case(a):
    c = post("/api/v2/cases/%d" % int(a["case"]), {k: a.get(k) for k in ("title", "goal", "state", "baseline")})
    return {"case": c["id"], "state": c["state"], "baseline": c["baseline"]}


@tool(
    "run_experiment",
    "try one change against the case's baseline (or base_run): force a comparison, add objects, watch values, change "
    "settings. runs it, and with wait (default true) returns what moved against the base",
    {"case": I, "change": CHANGE, "title": S, "base_run": RUN, "wait": B, "timeout": {"type": "number"}},
    ["case", "change"],
)
def run_experiment(a):
    e = post(
        "/api/v2/cases/%d/experiments" % int(a["case"]),
        {k: a.get(k) for k in ("change", "title", "base_run") if a.get(k) is not None},
    )

    if a.get("wait") is False:
        return {"experiment": e["id"], "run": e["run"]}

    data = wait_for(e["run"], a.get("timeout"))

    for _ in range(20):
        e = get("/api/v2/experiments/%d" % e["id"])

        if e.get("result") or data["running"]:
            break

        time.sleep(0.25)

    return {
        "experiment": e["id"],
        "run": e["run"],
        "title": e["title"],
        "result": e.get("result"),
        "run_summary": run_view(data, {"trust"}),
    }


@tool("add_question", "add an open question to a case", {"case": I, "text": S}, ["case", "text"])
def add_question(a):
    return post("/api/v2/cases/%d/questions" % int(a["case"]), {"text": a["text"]})


@tool(
    "close_question",
    "close a question, optionally with the finding that answers it",
    {"question": I, "finding": I},
    ["question"],
)
def close_question(a):
    return post("/api/v2/questions/%d" % int(a["question"]), {"state": "closed", "finding": a.get("finding")})


@tool(
    "add_finding",
    "record something now known in a case, with the evidence that shows it (run, seq, experiment, site). only what the "
    "evidence shows, not a guess",
    {"case": I, "text": S, "evidence": {"type": "object"}},
    ["case", "text"],
)
def add_finding(a):
    return post("/api/v2/cases/%d/findings" % int(a["case"]), {"text": a["text"], "evidence": a.get("evidence") or {}})


@tool(
    "add_note",
    "a note on anything (shown to the person next to it)",
    {"game": GAME, "target": TARGET, "text": S},
    ["game", "target", "text"],
)
def add_note(a):
    return post("/api/v2/notes", a)


@tool(
    "set_label",
    "name a site, value or string; the page shows the name instead of the raw text. empty name removes it",
    {"game": GAME, "target": TARGET, "name": S},
    ["game", "target"],
)
def set_label(a):
    return post("/api/v2/labels", {"game": a["game"], "target": a["target"], "name": a.get("name") or ""})


@tool("list_labels", "labels and notes of a game", {"game": GAME}, ["game"])
def list_labels(a):
    labels = get("/api/v2/labels", game=a["game"])["labels"]
    notes = get("/api/v2/notes", game=a["game"])["notes"]

    return {
        "labels": [{"target": l["target"], "name": l["name"], "author": l["author"]} for l in labels],
        "notes": [
            {"id": n["id"], "target": n["target"], "text": clip(n["text"], 400), "author": n["author"]}
            for n in notes[:100]
        ],
    }


@tool(
    "pin_event", "bookmark an event of a run", {"game": GAME, "run": RUN, "seq": I, "text": S}, ["game", "run", "seq"]
)
def pin_event(a):
    return post("/api/v2/pins", a)


@tool(
    "get_ui_selection",
    "what the person has selected on the page right now (so 'look at this' can be answered)",
    {},
)
def get_ui_selection(_):
    return get("/api/v2/ui")


@tool(
    "point_user_to",
    "show the person something: it appears in their activity line with a go button (and opens if they follow)",
    {"game": GAME, "target": TARGET},
    ["game", "target"],
)
def point_user_to(a):
    return post("/api/v2/ui/focus", a)


@tool("get_messages", "what the person asked the agent from the page ([ask]), still pending", {"game": GAME})
def get_messages(a):
    return get("/api/v2/messages", game=a.get("game"))["messages"]


@tool("mark_message_done", "mark a message from the page as picked up", {"message": I}, ["message"])
def mark_message_done(a):
    return post("/api/v2/messages/%d/done" % int(a["message"]), {})


@tool(
    "get_activity",
    "what happened in the workspace (by the person and the agent), oldest first after the given id",
    {"game": GAME, "after": I, "limit": I},
)
def get_activity(a):
    rows = get("/api/v2/activity", game=a.get("game"), after=a.get("after") or 0, limit=a.get("limit") or 50)[
        "activity"
    ]

    return (
        "\n".join(
            "%d %s %s %s %s"
            % (r["id"], time.strftime("%H:%M:%S", time.localtime(r["at"])), r["author"], r["text"], r["ref"] or "")
            for r in rows
        )
        or "nothing new"
    )


@tool("dashboard_url", "where the person can open the page", {})
def dashboard_url(_):
    data = connection.get("session") or session()
    connection["session"] = data

    return data["url"] + "/"


def respond(message_id, result=None, error=None):
    out = {"jsonrpc": "2.0", "id": message_id}

    if error:
        out["error"] = error
    else:
        out["result"] = result

    sys.stdout.write(json.dumps(out) + "\n")
    sys.stdout.flush()


def call_tool(params):
    name = params.get("name")
    found = next((t for t in TOOLS if t["name"] == name), None)

    if not found:
        return {"content": [{"type": "text", "text": "no tool " + str(name)}], "isError": True}

    try:
        result = found["fn"](params.get("arguments") or {})
    except Problem as problem:
        return {"content": [{"type": "text", "text": str(problem)}], "isError": True}
    except (KeyError, ValueError, TypeError) as problem:
        return {"content": [{"type": "text", "text": "bad arguments: %s" % problem}], "isError": True}
    except Exception as problem:
        return {"content": [{"type": "text", "text": "%s: %s" % (type(problem).__name__, problem)}], "isError": True}

    text = result if isinstance(result, str) else json.dumps(result, ensure_ascii=False, indent=1)
    return {"content": [{"type": "text", "text": text}], "isError": False}


def main():
    sys.stdin.reconfigure(encoding="utf-8")
    sys.stdout.reconfigure(encoding="utf-8")

    for line in sys.stdin:
        line = line.strip()

        if not line:
            continue

        try:
            message = json.loads(line)
        except ValueError:
            respond(None, error={"code": -32700, "message": "parse error"})
            continue

        method, message_id = message.get("method"), message.get("id")

        if message_id is None:
            continue

        params = message.get("params") or {}

        if method == "initialize":
            asked = params.get("protocolVersion")

            respond(
                message_id,
                {
                    "protocolVersion": asked if asked in PROTOCOLS else PROTOCOLS[0],
                    "capabilities": {"tools": {}},
                    "serverInfo": {"name": "roblox-client-emulator", "version": "0.1"},
                    "instructions": "work on the emulator's cases with the person using the dashboard page. start "
                    "from list_cases / get_case; try ideas with run_experiment so they are kept; record what the "
                    "evidence shows with add_finding; read query_events with a filter instead of whole runs; check "
                    "get_messages for what the person asked.",
                },
            )
        elif method == "tools/list":
            respond(message_id, {"tools": [{k: t[k] for k in ("name", "description", "inputSchema")} for t in TOOLS]})
        elif method == "tools/call":
            respond(message_id, call_tool(params))
        elif method == "ping":
            respond(message_id, {})
        else:
            respond(message_id, error={"code": -32601, "message": "no method " + str(method)})


if __name__ == "__main__":
    main()