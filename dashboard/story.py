import json
from pathlib import Path
from collections import Counter, OrderedDict

import tracestore

TIMING = ("time", "count", "report", "exit", "checkhits", "capped", "profile", "inspect")

SETUP = {
    "Instance.new",
    "write",
    "Destroy",
    "connect",
    "SetAttribute",
    "Clone",
    "clone",
    "BindToRenderStep",
    "BindAction",
    "SetCore",
    "SetCoreGuiEnabled",
}

WAITS = {"task.wait", "wait", "task.delay", "signal wait", "WaitForChild", "WaitForChild created"}

ASKS = {
    "GetService",
    "read",
    "index",
    "GetAttribute",
    "GetChildren",
    "GetDescendants",
    "FindFirstChild miss",
    "GetTagged",
    "GetCore",
    "require",
}

NAMES = {
    "setup": "set up objects",
    "ask": "asked the environment",
    "wait": "waited",
    "send": "sent to the server",
    "server": "the server talked (scenario)",
    "output": "printed",
    "error": "errors",
    "compare": "compared",
    "compute": "computed",
    "other": "other engine use",
}


def activity(row):
    k, api = row["k"], row["api"] or ""

    if k == "send":
        return "send"

    if k == "server":
        return "server"

    if k in ("print", "warn", "engine"):
        return "output"

    if k == "main":
        return "error" if row.get("status") in ("error", "load error") else "other"

    if api in ("thread error", "module error") or row.get("ok") == 0 or k == "caught":
        return "error"

    if k == "check":
        return "compare"

    if k == "read":
        return "ask"

    if api in SETUP:
        return "setup"

    if api in WAITS:
        return "wait"

    if api in ASKS:
        return "ask"

    if k == "call":
        return "compute" if "." in api or api[:1].islower() else "ask"

    return "other"


def rows_of(db, limit=400000):
    found = db.execute(
        "select seq, t, th, k, api, target, ok, site, line, case when k = 'main' then raw end raw from events "
        "where k not in (%s) order by seq limit ?" % ",".join("?" * len(TIMING)),
        list(TIMING) + [limit],
    ).fetchall()

    out = []

    for r in found:
        row = dict(r)
        raw = row.pop("raw")

        if raw:
            row["status"] = json.loads(raw).get("status")

        out.append(row)

    return out


def story(db, minimum=4):
    rows = rows_of(db)

    if not rows:
        return {"phases": [], "note": "no events"}

    kinds = [activity(r) for r in rows]
    phases = []
    start = 0

    for i in range(1, len(rows) + 1):
        if i < len(rows):
            same = kinds[i] == kinds[start]
            gap = (rows[i]["t"] or 0) - (rows[i - 1]["t"] or 0) > 0.5

            if same and not gap:
                continue

            if (
                not gap
                and kinds[i] not in ("error", "send", "server")
                and kinds[start] not in ("error", "send", "server")
            ):
                ahead = kinds[i : i + minimum]

                if len(ahead) == minimum and ahead.count(kinds[i]) < minimum - 1:
                    kinds[i] = kinds[start]
                    continue

        phases.append((start, i))
        start = i

    merged = []

    for a, b in phases:
        kind = kinds[a]

        if (
            merged
            and b - a < minimum
            and kind not in ("error", "send", "server")
            and kinds[merged[-1][0]] not in ("error", "send", "server")
        ):
            merged[-1] = (merged[-1][0], b)
        else:
            merged.append((a, b))

    out = []

    for a, b in merged:
        part = rows[a:b]
        counts = Counter(kinds[a:b])
        kind = counts.most_common(1)[0][0]
        apis = Counter(r["api"] or r["k"] for r in part)
        top = apis.most_common(6)
        loop = top[0][1] >= 0.6 * len(part) and len(part) >= 20
        title = ("repeated " + top[0][0]) if loop else NAMES.get(kind, kind)
        threads = sorted({r["th"] for r in part if r["th"]})

        out.append(
            {
                "title": title,
                "kind": "loop" if loop else kind,
                "from": part[0]["seq"],
                "to": part[-1]["seq"],
                "t0": part[0]["t"],
                "t1": part[-1]["t"],
                "events": len(part),
                "threads": threads,
                "top": [[name, n] for name, n in top],
                "mix": {k: n for k, n in counts.items()},
                "errors": [rows[j]["line"] or rows[j]["api"] for j in range(a, b) if kinds[j] == "error"][:3],
            }
        )

    end = db.execute("select raw from events where k = 'main' order by seq desc limit 1").fetchone()

    return {
        "phases": out,
        "ended": json.loads(end[0]) if end else None,
        "note": "cut where the kind of activity changes; a heuristic",
    }


def value_text(value):
    return tracestore.show(value) if isinstance(value, dict) else str(value)


def surface(db, config, limit=2000):
    questions = OrderedDict()
    watched = {str(config.get("gameid")), str(config.get("place")), json.dumps(config.get("player") or "LocalName")}
    called = {api for (api,) in db.execute("select distinct api from events where k = 'call'")}

    found = db.execute(
        "select seq, k, api, target, args, ret, ok, site, ln, line from events "
        "where k in ('read', 'call') or (k = 'touch' and api in ('GetService', 'GetAttribute', 'FindFirstChild miss', "
        "'WaitForChild', 'WaitForChild created', 'GetCore', 'read', 'require')) order by seq limit 200000"
    ).fetchall()

    for row in found:
        row = dict(row)
        args = json.loads(row["args"]) if row["args"] else []
        ret = json.loads(row["ret"]) if row["ret"] else []

        if row["k"] == "read":
            key = args[0].get("v") if args else "?"

            if ret and (ret[0].get("type") == "function" or (ret[0].get("type") == "nil" and key in called)):
                continue

            asked = "%s.%s" % (row["target"] or "?", key)
            answer = value_text(ret[0]) if ret else "nil"
        elif row["k"] == "call":
            asked = "%s(%s)" % (row["api"], ", ".join(value_text(a) for a in args))
            answer = ("ERR " if row["ok"] == 0 else "") + ", ".join(value_text(r) for r in ret)
        else:
            if called:
                continue

            asked = row["line"]
            answer = ""

        if len(questions) >= limit and asked not in questions:
            continue

        item = questions.setdefault(
            asked,
            {
                "asked": asked,
                "kind": row["k"] if row["k"] != "touch" else row["api"],
                "answers": Counter(),
                "n": 0,
                "first": row["seq"],
                "site": row["site"],
                "ln": row["ln"],
            },
        )

        item["n"] += 1
        item["answers"][answer[:300]] += 1

    compared = Counter()

    for (raw,) in db.execute("select raw from events where k = 'check'"):
        check = json.loads(raw)

        for side in (check.get("a"), check.get("b")):
            if side is not None:
                compared[str(side).strip('"')] += 1

    out = []

    for item in questions.values():
        answers = item.pop("answers")
        values = [a for a, _ in answers.most_common(5)]
        plain = [v.strip('"') for v in values]

        source = (
            "settings"
            if any(v in watched or json.dumps(v) in watched for v in plain)
            else ("invented" if item["kind"] == "WaitForChild created" else "emulator")
        )

        out.append(
            dict(
                item,
                answers=[[a, n] for a, n in answers.most_common(5)],
                distinct=len(answers),
                compared=sum(compared.get(v, 0) for v in plain if v),
                source=source,
            )
        )

    out.sort(key=lambda q: (-(q["compared"] > 0), q["first"]))

    return {
        "questions": out,
        "total": len(questions),
        "note": "source 'emulator' means the emulator's own rule or data; settings are your game id, place id and player name",
    }


def strings(db, limit=3000):
    seen = OrderedDict()

    for row in db.execute(
        "select seq, k, api, args, ret from events where (args is not null or ret is not null) and k in ('call', 'read', 'send') order by seq"
    ):
        for side, blob in (("in", row["args"]), ("out", row["ret"])):
            for value in json.loads(blob) if blob else []:
                if not isinstance(value, dict) or value.get("type") != "string":
                    continue

                text = value.get("v", "")
                item = seen.get(text)

                if item is None:
                    if len(seen) >= limit:
                        continue

                    item = seen[text] = {
                        "text": text,
                        "length": value.get("n", len(text)),
                        "n": 0,
                        "first": row["seq"],
                        "apis": Counter(),
                        "to_engine": 0,
                        "from_engine": 0,
                    }

                item["n"] += 1
                item["apis"][row["api"] or row["k"]] += 1
                item["to_engine" if side == "in" else "from_engine"] += 1

    out = []

    for item in seen.values():
        apis = item.pop("apis")
        out.append(dict(item, apis=[a for a, _ in apis.most_common(4)]))

    return {"strings": out, "total": len(out)}


def objects(db, limit=3000):
    seen = OrderedDict()

    for row in db.execute("select seq, k, api, target from events where target is not null order by seq"):
        item = seen.get(row["target"])

        if item is None:
            if len(seen) >= limit:
                continue

            item = seen[row["target"]] = {
                "path": row["target"],
                "first": row["seq"],
                "last": row["seq"],
                "n": 0,
                "what": Counter(),
            }

        item["n"] += 1
        item["last"] = row["seq"]
        item["what"][row["api"] or row["k"]] += 1

    out = [dict(item, what=[[a, n] for a, n in item.pop("what").most_common(6)]) for item in seen.values()]
    return {"objects": out, "total": len(out)}


def threads(db):

    rows = db.execute(
        "select th, min(seq) a, max(seq) b, min(t) t0, max(t) t1, count(*) n from events "
        "where th is not null and k not in ('time', 'count', 'report', 'exit', 'checkhits') group by th order by th"
    ).fetchall()

    out = []

    for r in rows:
        last = db.execute(
            "select seq, k, api, line, target from events where th = ? and k not in ('time','count','report','exit','checkhits') order by seq desc limit 1",
            (r["th"],),
        ).fetchone()

        state = "ran"

        if last["k"] == "main" or (last["api"] or "") in ("thread error", "module error"):
            state = "died"
        elif (last["api"] or "") in WAITS:
            state = "waits: " + (last["line"] or last["api"])

        out.append(
            {
                "th": r["th"],
                "from": r["a"],
                "to": r["b"],
                "t0": r["t0"],
                "t1": r["t1"],
                "events": r["n"],
                "state": state,
                "last": last["line"] or last["api"] or last["k"],
            }
        )

    return {"threads": out}


BYTECODE = (
    Path(__file__).resolve().parents[1]
    / "tools"
    / "luau-src"
    / "luau-0.748"
    / "Common"
    / "include"
    / "Luau"
    / "Bytecode.h"
)


def enum_names(prefix, enum):

    try:
        text = BYTECODE.read_text("utf-8", "replace")
    except OSError:
        return []

    body = text[text.index("enum " + enum) :]
    body = body[: body.index("};")]

    return [line.strip().rstrip(",").split()[0] for line in body.splitlines() if line.strip().startswith(prefix)]


def profile(db):
    found = db.execute("select raw from events where k = 'profile' order by seq desc limit 1").fetchone()

    if not found:
        return {"protos": [], "note": "no profile in this run: run it with profile=true"}

    data = json.loads(found[0])
    opcodes = enum_names("LOP_", "LuauOpcode")
    builtins = enum_names("LBF_", "LuauBuiltinFunction")
    total = sum(p["steps"] for p in data["protos"]) or 1

    for p in data["protos"]:
        p["share"] = p["steps"] / total

        p["hot"] = [
            {"pc": pc, "n": n, "op": opcodes[op][4:] if op < len(opcodes) else str(op), "line": line}
            for pc, n, op, line in p["hot"]
        ]

    calls = sorted(data["calls"].items(), key=lambda kv: -kv[1])

    fast = sorted(
        ((builtins[int(i)][4:].lower() if int(i) < len(builtins) else i, n) for i, n in data["fast"].items()),
        key=lambda kv: -kv[1],
    )

    decode = [
        [name, n]
        for name, n in calls + fast
        if any(
            name.startswith(x)
            for x in ("buffer", "string.char", "string.byte", "string.sub", "bit32", "string_", "bit32_")
        )
    ]

    return {
        "protos": data["protos"],
        "calls": [[a, n] for a, n in calls],
        "fast": [[a, n] for a, n in fast],
        "buffer_sizes": sorted(data["buffer_sizes"], key=lambda s: -s[1]),
        "decode": decode,
        "total": total,
        "note": "instructions counted per script function; a dispatch loop is one function whose few hot pcs run most",
    }


def origin(db, text, limit=200):

    text = str(text).strip()

    if text.startswith('"') and text.endswith('"') and len(text) >= 2:
        text = text[1:-1]

    out = []

    for row in db.execute(
        "select seq, t, th, k, api, target, args, ret, site, ln from events where k in ('call', 'read', 'send', 'server') order by seq"
    ):
        for side, blob in (("gave", row["ret"]), ("took", row["args"])):
            for i, value in enumerate(json.loads(blob) if blob else []):
                if not isinstance(value, dict):
                    continue

                shown = tracestore.show(value)
                plain = str(value.get("v")) if "v" in value else shown

                if text in (shown, plain, shown.strip('"')) or (
                    value.get("type") == "number" and _same_number(text, value.get("v"))
                ):
                    out.append(
                        {
                            "seq": row["seq"],
                            "t": row["t"],
                            "k": row["k"],
                            "api": row["api"],
                            "target": row["target"],
                            "side": side,
                            "index": i + 1,
                            "site": row["site"],
                            "ln": row["ln"],
                        }
                    )

                    break

        if len(out) >= limit:
            break

    return {
        "value": text,
        "matches": out,
        "note": "events whose arguments or results are exactly this value; computed values are not followed",
    }


def _same_number(text, number):
    try:
        return float(text) == float(number)
    except (TypeError, ValueError):
        return False