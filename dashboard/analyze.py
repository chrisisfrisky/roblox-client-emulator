import math
import re
from collections import Counter, OrderedDict

PATTERNS = [
    ("service", re.compile(r"^GetService (?P<what>.+)$")),
    ("listen", re.compile(r"^(?:connect|signal wait) (?P<what>.+)$")),
    ("invented", re.compile(r'^WaitForChild created (?P<in>.+) / "(?P<name>.*)"$')),
    ("waiting", re.compile(r'^WaitForChild (?P<in>.+) / "(?P<name>.*)"$')),
    ("miss", re.compile(r'^FindFirstChild miss (?P<in>.+) / "(?P<name>.*)"$')),
    ("write", re.compile(r"^(?:write|SetAttribute|SetCore\w*) (?P<what>.+)$")),
    ("create", re.compile(r"^Instance\.new (?P<what>.+)$")),
    ("error", re.compile(r"^(?:THREAD ERROR|MODULE ERROR) (?P<what>[\s\S]+)$")),
    ("unimplemented", re.compile(r"^unimplemented (?P<what>.+)$")),
    ("read", re.compile(r"^(?:read|index|GetAttribute) (?P<what>.+)$")),
    ("timer", re.compile(r"^task\.(?:wait|delay) (?P<what>.+)$")),
]


MISSING = re.compile(r'(?P<name>[^\s"]+) is not a valid member of (?P<cls>\w+) "(?P<parent>[^"]+)"')


MEMBER_CLASS = {
    "InvokeServer": "RemoteFunction",
    "OnClientInvoke": "RemoteFunction",
    "FireServer": "RemoteEvent",
    "OnClientEvent": "RemoteEvent",
    "Fire": "BindableEvent",
    "Event": "BindableEvent",
    "Invoke": "BindableFunction",
    "OnInvoke": "BindableFunction",
    "Value": "StringValue",
    "Changed": "StringValue",
    "Text": "TextLabel",
    "FontFace": "TextLabel",
    "Font": "TextLabel",
    "TextColor3": "TextLabel",
    "TextSize": "TextLabel",
    "TextTransparency": "TextLabel",
    "TextScaled": "TextLabel",
    "TextWrapped": "TextLabel",
    "RichText": "TextLabel",
    "MouseButton1Click": "TextButton",
    "MouseButton1Down": "TextButton",
    "Activated": "TextButton",
    "AutoButtonColor": "TextButton",
    "Image": "ImageLabel",
    "ImageColor3": "ImageLabel",
    "ImageTransparency": "ImageLabel",
    "Size": "Frame",
    "Position": "Frame",
    "Visible": "Frame",
    "BackgroundColor3": "Frame",
    "BackgroundTransparency": "Frame",
    "AnchorPoint": "Frame",
    "ZIndex": "Frame",
    "Enabled": "ScreenGui",
    "CanvasSize": "ScrollingFrame",
}


def guess_class(path):
    name = path.rsplit(".", 1)[-1].lower()
    parent = path.lower()

    if "function" in name or name.startswith(("get", "request", "invoke")) and "remote" in parent:
        return "RemoteFunction"

    if "remote" in parent or "event" in name or "events" in parent:
        return "RemoteEvent"

    if name.endswith("value"):
        return "StringValue"

    return "Folder"


def classify(line):
    for kind, pattern in PATTERNS:
        found = pattern.match(line)

        if found:
            return kind, found.groupdict()

    return "other", {}


def entropy(text):
    if not text:
        return 0.0

    total = len(text)
    return -sum(n / total * math.log2(n / total) for n in Counter(text).values())


def looks_encrypted(args):
    for arg in args:
        text = arg.get("text", "")

        if arg.get("type") == "buffer" or "bin[" in text or "buffer[" in text:
            return True

        if arg.get("type") == "string" and (arg.get("size") or 0) >= 20 and " " not in text and entropy(text) > 4.2:
            return True

    return False


def median(values):
    if not values:
        return None

    ordered = sorted(values)
    return ordered[len(ordered) // 2]


def clip(text, n=300):
    return text if len(text) <= n else text[:n] + "…"


def analyze(rows, info):
    main = exit_row = report = None
    touches = OrderedDict()
    sends, output, calls = [], [], 0
    checks, hits, caught = [], {}, []
    capped = False
    reached = 0

    for row in rows:
        kind = row.get("k")

        if kind == "touch":
            if (row.get("rep") or 1) > 1:
                continue

            line = str(row.get("line", ""))
            target = row.get("target") if isinstance(row.get("target"), dict) else {}

            touches[line] = {
                "line": line,
                "t": row.get("t", 0),
                "n": 1,
                "last": row.get("t", 0),
                "path": target.get("path"),
            }
        elif kind == "count":
            item = touches.get(row.get("line"))

            if item:
                item["n"], item["last"] = row.get("n", 1), row.get("last", item["t"])
        elif kind == "send":
            sends.append(row)
        elif kind in ("print", "warn", "engine"):
            output.append(row)
        elif kind == "call":
            calls += 1
        elif kind == "main":
            main = row
        elif kind == "exit":
            exit_row = row
        elif kind == "report":
            report = row
        elif kind == "time":
            reached = max(reached, row.get("t", 0) or 0)
        elif kind == "capped":
            capped = True
        elif kind == "check":
            checks.append(row)
        elif kind == "checkhits" and isinstance(row.get("hits"), dict):
            hits = row["hits"]
        elif kind == "caught":
            caught.append(str(row.get("text", "")))

    groups = {}

    for item in touches.values():
        kind, parts = classify(item["line"])
        item["kind"], item["parts"] = kind, parts
        groups.setdefault(kind, []).append(item)

    def of(kind):
        return groups.get(kind, [])

    status = (main or {}).get("status")
    code = (exit_row or {}).get("code")

    if info.get("stopped"):
        verdict = ("warn", "stopped")
    elif info.get("running"):
        verdict = ("run", "running")
    elif code == 3:
        verdict = ("bad", "out of step budget (endless loop)")
    elif status == "load error":
        verdict = ("bad", "did not load: " + clip(str(main.get("text", "")), 200))
    elif status == "error":
        verdict = ("bad", "died: " + clip(str(main.get("text", "")), 200))
    elif code not in (0, None) or exit_row is None:
        verdict = ("bad", "emulator stopped (exit %s)" % code)
    elif status == "yielded":
        verdict = ("ok", "still waiting")
    elif status == "returned":
        verdict = ("ok", "returned")
    else:
        verdict = ("warn", "ended, see log")

    network = OrderedDict()

    for row in sends:
        key = (row.get("method", "?"), row.get("target", "?"))

        entry = network.setdefault(
            key, {"method": key[0], "target": key[1], "times": [], "samples": [], "encrypted": False}
        )

        entry["times"].append(row.get("t", 0))
        args = row.get("args") or []

        if isinstance(args, dict):
            args = []

        text = ", ".join(str(a.get("text", "")) for a in args)

        if len(entry["samples"]) < 20:
            entry["samples"].append({"t": row.get("t", 0), "args": clip(text, 600)})

        entry["encrypted"] = entry["encrypted"] or looks_encrypted(args)

    remotes = []

    for entry in network.values():
        times = entry.pop("times")
        gaps = [b - a for a, b in zip(times, times[1:])]
        entry.update(count=len(times), first=times[0], last=times[-1], every=median(gaps))
        remotes.append(entry)

    listens = [
        {
            "what": (i["path"] + "." + i["parts"]["what"].rsplit(".", 1)[-1]) if i.get("path") else i["parts"]["what"],
            "t": i["t"],
        }
        for i in of("listen")
    ]

    server = [l for l in listens if "OnClientEvent" in l["what"] or "OnClientInvoke" in l["what"]]

    blockers, listed = [], set()

    for kind, text in (("invented", "invented"), ("waiting", "waited for"), ("miss", "not found")):
        for item in of(kind):
            what = item["parts"]["in"] + "." + item["parts"]["name"]

            if what not in listed:
                listed.add(what)
                blockers.append({"kind": kind, "what": what, "state": text, "n": item["n"], "guess": guess_class(what)})

    added_paths = {a.get("path") for a in info.get("added_list") or []}
    died_text = [str((main or {}).get("text", ""))] + [i["parts"]["what"] for i in of("error")]

    for text in died_text:
        for found in MISSING.finditer(text):
            parent, name = found.group("parent"), found.group("name")
            what = parent + "." + name

            if what in listed:
                continue

            listed.add(what)

            if name in MEMBER_CLASS and parent in added_paths:
                blockers.append(
                    {
                        "kind": "retype",
                        "what": parent,
                        "member": name,
                        "state": "is the wrong kind of object",
                        "n": 1,
                        "guess": MEMBER_CLASS[name],
                    }
                )
            elif name in MEMBER_CLASS and found.group("cls") == "Folder":
                blockers.append(
                    {
                        "kind": "standin",
                        "what": parent,
                        "member": name,
                        "state": "is a stand-in folder",
                        "n": 1,
                        "guess": MEMBER_CLASS[name],
                        "full": "." in parent,
                    }
                )
            elif name in MEMBER_CLASS:
                blockers.append(
                    {
                        "kind": "nomember",
                        "what": what,
                        "member": name,
                        "state": "the emulator's object has no " + name,
                        "n": 1,
                    }
                )
            else:
                blockers.append(
                    {"kind": "missing", "what": what, "state": "not in the dump", "n": 1, "guess": guess_class(what)}
                )

    errors = [{"t": i["t"], "text": clip(i["parts"]["what"], 400), "n": i["n"]} for i in of("error")]

    if status == "error":
        died = str(main.get("text", "")) + "\n" + str(main.get("trace", ""))
        errors.insert(0, {"t": main.get("t", 0), "text": clip(died.strip(), 1200), "n": 1})

    def names(kind):
        return clip(", ".join(i["parts"]["name"] for i in of(kind)), 80)

    trust = []

    if info.get("stopped"):
        trust.append("stopped early")

    if status == "error" or code == 3:
        trust.append("did not finish")

    if info.get("protected") and (status == "error" or code == 3):
        trust.append("likely an emulator difference")

    if of("invented"):
        trust.append("invented: " + names("invented"))

    if of("waiting"):
        trust.append("waiting on: " + names("waiting"))

    if of("unimplemented"):
        trust.append("not emulated: " + clip(", ".join(i["parts"]["what"] for i in of("unimplemented")), 120))

    if server:
        trust.append("server never answers (%d listened)" % len(server))

    forced = [c for c in checks if c.get("forced")]

    if forced:
        trust.append("forced comparisons: %d" % len(forced))

    if info.get("added"):
        trust.append("added objects: %d" % info["added"])

    if capped:
        trust.append("event limit reached")

    oracle = (exit_row or {}).get("oracle") or [0, 0]

    if oracle[1] > oracle[0]:
        trust.append("inexact datatype results: %d of %d" % (oracle[1] - oracle[0], oracle[1]))

    timeline = []

    for item in touches.values():
        kind = "error" if item["kind"] in ("error", "unimplemented") else "engine"

        timeline.append(
            {"t": item["t"], "kind": kind, "text": clip(item["line"]), "n": item["n"], "last": item["last"]}
        )

    for row in sends:
        args = row.get("args") or []

        if isinstance(args, dict):
            args = []

        timeline.append(
            {
                "t": row.get("t", 0),
                "kind": "send",
                "text": clip(
                    "%s %s (%s)"
                    % (row.get("method"), row.get("target"), ", ".join(str(a.get("text", "")) for a in args))
                ),
                "n": 1,
                "last": row.get("t", 0),
            }
        )

    for row in output:
        timeline.append(
            {
                "t": row.get("t", 0),
                "kind": "output",
                "text": clip("%s: %s" % (row["k"], row.get("text", ""))),
                "n": 1,
                "last": row.get("t", 0),
            }
        )

    if status == "error":
        timeline.append(
            {
                "t": main.get("t", 0),
                "kind": "error",
                "text": clip("died: " + str(main.get("text", ""))),
                "n": 1,
                "last": main.get("t", 0),
            }
        )

    timeline.sort(key=lambda e: e["t"])

    end = max([reached, report.get("t", 0) if report else 0] + [e["t"] for e in timeline])

    compared = [
        {
            "site": c.get("site", ""),
            "line": c.get("line"),
            "op": c.get("op"),
            "a": c.get("a", ""),
            "b": c.get("b", ""),
            "r": c.get("r"),
            "level": c.get("level", 0),
            "forced": bool(c.get("forced")),
            "n": hits.get(str(c.get("id")), 1),
        }
        for c in checks
    ]

    compared.sort(key=lambda c: -c["level"])
    errors_caught = [{"text": clip(text, 400)} for text in caught]

    return {
        "checks": compared[:2000],
        "checked": bool(info.get("checks")),
        "caught": errors_caught[:300],
        "verdict": {"level": verdict[0], "text": verdict[1]},
        "stats": {
            "sent": len(sends),
            "listeners": len(listens),
            "errors": len(errors),
            "calls": calls,
            "checks": sum(1 for c in compared if c["level"] > 0),
            "watched": sum(1 for c in compared if c["level"] == 2),
            "caught": len(errors_caught),
            "seconds": (exit_row or {}).get("seconds"),
            "virtual": end,
        },
        "trust": trust,
        "overview": {
            "services": [i["parts"]["what"] for i in of("service")],
            "creates": [[i["parts"]["what"], i["n"]] for i in of("create")],
            "writes": [[i["line"], i["n"]] for i in of("write")],
            "reads": [[i["line"], i["n"]] for i in of("read")],
            "timers": [[i["line"], i["n"]] for i in of("timer")],
            "other": [[i["line"], i["n"]] for i in of("other")],
        },
        "network": {"remotes": remotes, "listens": listens},
        "blockers": blockers,
        "errors": errors,
        "output": [
            {"t": r.get("t", 0), "kind": r["k"], "text": clip(str(r.get("text", "")), 600)} for r in output[:500]
        ],
        "timeline": timeline[:3000],
    }