import json
import re
import sqlite3

SCHEMA = """
create table if not exists events (
    seq integer primary key,
    t real, th integer, k text, api text, target text, tclass text,
    args text, ret text, ok integer, site text, ln integer, rep integer, line text, raw text
);
create table if not exists meta (key text primary key, value text);
create index if not exists events_k on events (k);
create index if not exists events_api on events (api);
create index if not exists events_site on events (site);
create index if not exists events_th on events (th);
create index if not exists events_target on events (target);
"""

FIRST_WORDS = [
    ("THREAD ERROR", "thread error"),
    ("MODULE ERROR", "module error"),
    ("FindFirstChild miss", "FindFirstChild miss"),
    ("WaitForChild created", "WaitForChild created"),
    ("signal wait", "signal wait"),
    ("loadstring called", "loadstring"),
    ("fell out of the world", "fell out of the world"),
    ("unimplemented", "unimplemented"),
    ("refused", "refused"),
]


def api_of(row):

    if row.get("api"):
        return str(row["api"])

    k = row.get("k")

    if k == "send":
        return str(row.get("method") or "send")

    if k == "check":
        return str(row.get("op") or "check")

    line = row.get("line")

    if not isinstance(line, str) or not line:
        return None

    if k == "call":
        return line.split(" ", 1)[0]

    for prefix, name in FIRST_WORDS:
        if line.startswith(prefix):
            return name

    return line.split(" ", 1)[0]


def target_of(row):
    target = row.get("target")

    if isinstance(target, dict):
        return target.get("path") or target.get("v"), target.get("class") or target.get("type")

    if isinstance(target, str):
        return target, None

    args = row.get("args")

    if row.get("k") == "call" and isinstance(args, list) and args and isinstance(args[0], dict):
        if args[0].get("type") == "Instance":
            return args[0].get("path"), args[0].get("class")

    return None, None


def connect(path):
    db = sqlite3.connect(str(path), timeout=10, check_same_thread=False)
    db.row_factory = sqlite3.Row
    db.executescript(SCHEMA)

    return db


def ingest(db, jsonl_path, batch=5000):
    row = db.execute("select value from meta where key = 'offset'").fetchone()
    offset = int(row[0]) if row else 0
    last = db.execute("select max(seq), (select t from events order by seq desc limit 1) from events").fetchone()
    seq, t = last[0] or 0, last[1] or 0
    added = 0
    pending = []

    try:
        handle = open(jsonl_path, "rb")
    except OSError:
        return 0

    with handle:
        handle.seek(offset)

        while True:
            raw = handle.readline()

            if not raw:
                break

            if not raw.endswith(b"\n"):
                break

            offset += len(raw)

            try:
                event = json.loads(raw.decode("utf-8", "replace"))
            except ValueError:
                continue

            if not isinstance(event, dict):
                continue

            seq += 1

            if isinstance(event.get("t"), (int, float)):
                t = event["t"]

            target, tclass = target_of(event)
            ok = event.get("ok")

            pending.append(
                (
                    seq,
                    t,
                    event.get("th"),
                    str(event.get("k") or ""),
                    api_of(event),
                    None if target is None else str(target)[:500],
                    tclass,
                    json.dumps(event["args"]) if "args" in event else None,
                    json.dumps(event["ret"]) if "ret" in event else None,
                    None if ok is None else (1 if ok else 0),
                    event.get("site"),
                    (
                        event.get("ln")
                        if event.get("ln") is not None
                        else event.get("line") if event.get("k") == "check" else None
                    ),
                    event.get("rep"),
                    event.get("line") if isinstance(event.get("line"), str) else event.get("text"),
                    raw.decode("utf-8", "replace").rstrip("\n"),
                )
            )

            if len(pending) >= batch:
                added += flush(db, pending)

    added += flush(db, pending)
    db.execute("insert or replace into meta values ('offset', ?)", (str(offset),))
    db.commit()

    return added


def flush(db, pending):
    if not pending:
        return 0

    db.executemany("insert into events values (%s)" % ",".join("?" * 15), pending)
    n = len(pending)
    pending.clear()

    return n


def rows(db):

    for (raw,) in db.execute("select raw from events order by seq"):
        try:
            yield json.loads(raw)
        except ValueError:
            continue


def count(db):
    return db.execute("select count(*) from events").fetchone()[0]


TERM = re.compile(r'(-)?(?:(\w+):)?("(?:[^"\\]|\\.)*"|\S+)')
FIELDS = {"kind": "k", "k": "k", "api": "api", "target": "target", "site": "site", "th": "th", "thread": "th"}


def parse_filter(text):

    clauses, params, either = [], [], {}

    for negate, name, value in TERM.findall(text or ""):
        if value.startswith('"') and value.endswith('"') and len(value) >= 2:
            value = value[1:-1].replace('\\"', '"')

        name = name.lower()

        if name == "t":
            low, _, high = value.partition("..")

            try:
                if low:
                    clauses.append("t >= ?")
                    params.append(float(low))

                if high:
                    clauses.append("t <= ?")
                    params.append(float(high))
            except ValueError:
                raise ValueError("t wants a range like 0..5")
        elif name == "seq":
            low, _, high = value.partition("..")

            if low:
                clauses.append("seq >= ?")
                params.append(int(low))

            if high or not _:
                clauses.append("seq <= ?")
                params.append(int(high or low))
        elif name == "is":
            groups = {
                "error": "((k = 'main' and raw like '%error%') or k = 'caught' or api in ('thread error', 'module error') or ok = 0)",
                "network": "(k in ('send', 'server'))",
                "output": "(k in ('print', 'warn', 'engine'))",
                "echo": "(k = 'touch' and api in ('GetService', 'WaitForChild', 'require', 'GetChildren', 'GetDescendants', 'GetAttribute', 'SetAttribute', 'Destroy', 'GetTagged'))",
            }

            if value not in groups:
                raise ValueError("is: takes " + ", ".join(groups))

            clauses.append(("not " if negate else "") + groups[value])
        elif name in FIELDS and negate:
            column = FIELDS[name]

            if column == "th":
                clauses.append("(th is null or th != ?)")
                params.append(int(value))
            else:
                op = "glob" if ("*" in value or "?" in value) else "="
                clauses.append("(%s is null or not %s %s ?)" % (column, column, op))
                params.append(value)
        elif name in FIELDS:
            column = FIELDS[name]

            if column == "th":
                either.setdefault(column, []).append(("th = ?", int(value)))
            elif "*" in value or "?" in value:
                either.setdefault(column, []).append(("%s glob ?" % column, value))
            else:
                either.setdefault(column, []).append(("%s = ?" % column, value))
        elif name:
            raise ValueError("unknown field %s: (kind api target site th t seq is)" % name)
        else:
            clauses.append("(raw like ? escape '\\')")
            params.append("%" + value.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%")

    for options in either.values():
        clauses.append("(" + " or ".join(sql for sql, _ in options) + ")")
        params.extend(value for _, value in options)

    return " and ".join(clauses) or "1", params


def query(db, text="", after=0, limit=200, fields=None, last=False):

    where, params = parse_filter(text)
    limit = max(1, min(int(limit), 5000))

    columns = fields or [
        "seq",
        "t",
        "th",
        "k",
        "api",
        "target",
        "tclass",
        "args",
        "ret",
        "ok",
        "site",
        "ln",
        "rep",
        "line",
        "raw",
    ]

    found = db.execute(
        "select %s from events where seq > ? and %s order by seq %s limit ?"
        % (",".join(columns), where, "desc" if last else ""),
        [after] + params + [limit + 1],
    ).fetchall()

    if last:
        found = found[:limit][::-1]

    out = []

    for row in found[:limit]:
        item = dict(row)

        for key in ("args", "ret"):
            if item.get(key):
                item[key] = json.loads(item[key])

        raw = item.pop("raw", None)

        if item.get("k") in ("http", "chunk", "file") and raw:
            row_raw = json.loads(raw)

            item.update(
                {k: row_raw[k] for k in ("status", "source", "size", "body", "headers", "request") if k in row_raw}
            )

        if item.get("k") == "check" and raw:
            check = json.loads(raw)
            item.update(a=check.get("a"), b=check.get("b"), r=check.get("r"), level=check.get("level"))

            if check.get("forced"):
                item["forced"] = True

        out.append({key: value for key, value in item.items() if value is not None})

    return out, (out[-1]["seq"] if len(found) > limit else None)


def density(db, text="", buckets=200):

    where, params = parse_filter(text)
    buckets = max(10, min(int(buckets), 1000))

    low, high = db.execute(
        "select min(t), max(t) from events where k not in ('time','count','report','exit') and " + where, params
    ).fetchone()

    if low is None:
        return {"start": 0, "end": 0, "buckets": []}

    total = db.execute(
        "select count(*) from events where k not in ('time','count','report','exit') and " + where, params
    ).fetchone()[0]

    width = (high - low) / buckets or 1
    by = "t"

    if (
        high - low < 1e-6
        or db.execute(
            "select max(n) from (select count(*) n from events where k not in ('time','count','report','exit') and "
            + where
            + " group by min(cast((t - ?) / ? as integer), ?))",
            params + [low, width, buckets - 1],
        ).fetchone()[0]
        > 0.6 * total
    ):
        by = "seq"

        low, high = db.execute(
            "select min(seq), max(seq) from events where k not in ('time','count','report','exit') and " + where, params
        ).fetchone()

        width = (high - low) / buckets or 1

    out = [{"n": 0, "error": 0, "send": 0, "call": 0} for _ in range(buckets)]

    found = db.execute(
        "select min(cast((" + by + " - ?) / ? as integer), ?) b, "
        "sum(case when k in ('error','main') or api in ('thread error','module error') or ok = 0 then 1 else 0 end), "
        "sum(case when k = 'send' then 1 else 0 end), sum(case when k = 'call' then 1 else 0 end), count(*) "
        "from events where k not in ('time','count','report','exit') and " + where + " group by b",
        [low, width, buckets - 1] + params,
    ).fetchall()

    for b, error, send, call, n in found:
        out[b] = {"n": n, "error": error, "send": send, "call": call}

    return {"start": low, "end": high, "by": by, "buckets": out}


def show(value):
    if not isinstance(value, dict):
        return str(value)

    kind = value.get("type")

    if kind == "Instance":
        return "game" if value.get("class") == "DataModel" else value.get("path") or "<%s>" % value.get("class")

    if kind == "string":
        text = json.dumps(value.get("v", ""), ensure_ascii=False)
        return text if value.get("n", 0) <= len(value.get("v", "")) else text + "…(%d)" % value["n"]

    if kind == "buffer":
        return "buffer[%s]%s" % (value.get("n"), value.get("hex", ""))

    if kind == "nil":
        return "nil"

    if "v" in value:
        if kind == "boolean":
            return "true" if value["v"] else "false"

        return str(value["v"]) if kind == "number" else "%s(%s)" % (kind, value["v"])

    return kind or "?"


def render(row):
    k = row.get("k")
    parts = ["%6d %8.2f" % (row.get("seq", 0), row.get("t") or 0), "th%-3s" % (row.get("th") or "-"), "%-6s" % k]

    if row.get("line") and not row.get("args"):
        parts.append(row["line"])
    else:
        parts.append(row.get("api") or "")

        if row.get("target"):
            parts.append(row["target"])

        if row.get("args") is not None:
            parts.append("(" + ", ".join(show(a) for a in row["args"]) + ")")

        if row.get("ret") is not None:
            parts.append(("-> " if row.get("ok", 1) else "-> ERR ") + ", ".join(show(r) for r in row["ret"]))

    if row.get("site"):
        parts.append("@" + row["site"])

    return " ".join(parts)


def main():
    import argparse

    parser = argparse.ArgumentParser(description="load a run's events and query them")
    parser.add_argument("events", help="events.jsonl of a run")
    parser.add_argument("--db", default=None, help="store file, default next to the events (events.sqlite)")
    parser.add_argument("filter", nargs="*", help='kind:call api:Get* th:1 t:0..5 site:… target:… "text"')
    parser.add_argument("--limit", type=int, default=50)
    parser.add_argument("--after", type=int, default=0)
    args = parser.parse_args()
    from pathlib import Path

    path = Path(args.events)
    db = connect(args.db or path.with_suffix(".sqlite"))
    ingest(db, path)
    found, more = query(db, " ".join(args.filter), args.after, args.limit)

    for row in found:
        print(render(row))

    print("-- %d of %d events%s" % (len(found), count(db), ", more after %d" % more if more else ""))


if __name__ == "__main__":
    main()