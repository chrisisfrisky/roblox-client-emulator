import difflib
import json
import re
from collections import Counter

import tracestore

SKIP = ("time", "count", "report", "exit", "checkhits", "capped")
ADDRESS = re.compile(r"0x[0-9a-fA-F]+")


def signature(row):
    k = row["k"]
    parts = [k, row.get("api") or "", row.get("target") or ""]

    if row.get("args") is not None:
        parts.append(",".join(tracestore.show(a) for a in json.loads(row["args"])))
    elif row.get("line"):
        parts.append(row["line"])

    if k == "check":
        raw = json.loads(row["raw"])
        parts += [str(raw.get("a")), str(raw.get("b")), str(raw.get("r"))]

    if row.get("site"):
        parts.append(row["site"])

    return ADDRESS.sub("ADDR", "\x1f".join(parts))


def events(db, limit):
    found = db.execute(
        "select seq, k, api, target, args, line, site, raw from events where k not in (%s) order by seq limit ?"
        % ",".join("?" * len(SKIP)),
        list(SKIP) + [limit],
    ).fetchall()

    return [(row["seq"], signature(dict(row))) for row in found]


def brief(db, seq):
    found, _ = tracestore.query(db, "seq:%d" % seq, 0, 1)
    return tracestore.render(found[0]) if found else ""


def compare(db_a, db_b, window=400, limit=400000):
    a, b = events(db_a, limit), events(db_b, limit)
    prefix = 0

    while prefix < len(a) and prefix < len(b) and a[prefix][1] == b[prefix][1]:
        prefix += 1

    same_everywhere = prefix == len(a) == len(b)
    rows = []

    if not same_everywhere:
        left, right = a[prefix : prefix + window], b[prefix : prefix + window]
        matcher = difflib.SequenceMatcher(None, [s for _, s in left], [s for _, s in right], autojunk=False)

        for op, i1, i2, j1, j2 in matcher.get_opcodes():
            if op == "equal":
                rows.append({"op": "same", "n": i2 - i1, "a": left[i1][0], "b": right[j1][0]})
                continue

            for i in range(i1, i2):
                rows.append({"op": "a", "a": left[i][0], "text": brief(db_a, left[i][0])})

            for j in range(j1, j2):
                rows.append({"op": "b", "b": right[j][0], "text": brief(db_b, right[j][0])})

    only = Counter(s for _, s in a)
    only.subtract(Counter(s for _, s in b))

    return {
        "same_start": prefix,
        "identical": same_everywhere,
        "first": (
            None
            if same_everywhere
            else {
                "a": a[prefix][0] if prefix < len(a) else None,
                "b": b[prefix][0] if prefix < len(b) else None,
                "a_text": brief(db_a, a[prefix][0]) if prefix < len(a) else "(run ended)",
                "b_text": brief(db_b, b[prefix][0]) if prefix < len(b) else "(run ended)",
            }
        ),
        "events": [len(a), len(b)],
        "only_a": sum(n for n in only.values() if n > 0),
        "only_b": -sum(n for n in only.values() if n < 0),
        "aligned": rows,
        "aligned_window": window,
    }


def outcome(result, summary_a, summary_b):
    verdict_a, verdict_b = summary_a["result"]["verdict"], summary_b["result"]["verdict"]
    sends = summary_b["result"]["stats"]["sent"] - summary_a["result"]["stats"]["sent"]

    if result["identical"]:
        text = "nothing moved"
    elif verdict_a["text"] != verdict_b["text"]:
        text = "%s → %s" % (verdict_a["text"], verdict_b["text"])
    else:
        text = "it ended the same way, but did something different from event #%s on" % (result["same_start"] + 1)

    extra = []
    delta = result["events"][1] - result["events"][0]

    if delta:
        extra.append("%+d events" % delta)

    if sends:
        extra.append("%+d sends" % sends)

    return {
        "text": text + (" (" + ", ".join(extra) + ")" if extra else ""),
        "moved": not result["identical"],
        "verdict": verdict_b,
        "first": result["first"],
    }