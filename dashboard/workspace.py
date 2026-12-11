import json
import re
import sqlite3
import threading
import time

SCHEMA = """
create table if not exists cases (
    id integer primary key, game text not null, title text not null, goal text default '', script text,
    baseline text, state text default 'open', author text, created real, updated real
);
create table if not exists questions (
    id integer primary key, case_id integer not null, text text not null, state text default 'open',
    finding integer, author text, created real
);
create table if not exists findings (
    id integer primary key, case_id integer not null, text text not null, evidence text default '{}',
    author text, created real
);
create table if not exists experiments (
    id integer primary key, case_id integer not null, title text, base_run text, change text default '{}',
    run text, result text, author text, created real
);
create table if not exists notes (
    id integer primary key, game text not null, target text not null, text text not null, author text, created real
);
create table if not exists labels (
    game text not null, target text not null, name text not null, author text, created real,
    primary key (game, target)
);
create table if not exists pins (
    id integer primary key, game text not null, run text not null, seq integer not null, text text default '',
    author text, created real
);
create table if not exists activity (
    id integer primary key, game text, author text, kind text, text text, ref text, at real
);
create table if not exists messages (
    id integer primary key, game text, author text, text text, ref text, done integer default 0, at real
);
create index if not exists notes_target on notes (game, target);
create index if not exists activity_game on activity (game, id);
"""

CASE_STATES = ("open", "stuck", "done")
CLEARABLE = ("activity", "messages", "notes", "labels", "pins")
RUN_TEXT = re.compile(r"\d{8}-\d{6}-\d{3}_\d+")
AUTHORS = ("you", "agent")


def now():
    return round(time.time(), 3)


def text_of(value, limit, name):
    text = str(value if value is not None else "").strip()

    if not text:
        raise ValueError(name + " is empty")

    if len(text) > limit:
        raise ValueError("%s is longer than %d characters" % (name, limit))

    return text


def author_of(value):
    return value if value in AUTHORS else "you"


class Workspace:
    def __init__(self, path):
        path.parent.mkdir(parents=True, exist_ok=True)
        self.db = sqlite3.connect(str(path), check_same_thread=False, timeout=10)
        self.db.row_factory = sqlite3.Row
        self.db.executescript(SCHEMA)
        self.lock = threading.RLock()
        self.listeners = threading.Condition()

    def write(self, game, author, kind, text, ref, sql, params=()):
        with self.lock:
            cursor = self.db.execute(sql, params)
            row_id = cursor.lastrowid

            self.db.execute(
                "insert into activity (game, author, kind, text, ref, at) values (?,?,?,?,?,?)",
                (game, author_of(author), kind, text[:300], ref.replace("{id}", str(row_id)) if ref else None, now()),
            )

            self.db.commit()

        with self.listeners:
            self.listeners.notify_all()

        return row_id

    def log(self, game, author, kind, text, ref=None):
        with self.lock:
            self.db.execute(
                "insert into activity (game, author, kind, text, ref, at) values (?,?,?,?,?,?)",
                (game, author_of(author), kind, text[:300], ref, now()),
            )

            self.db.commit()

        with self.listeners:
            self.listeners.notify_all()

    def rows(self, sql, params=()):
        with self.lock:
            return [dict(r) for r in self.db.execute(sql, params).fetchall()]

    def one(self, sql, params=()):
        found = self.rows(sql, params)
        return found[0] if found else None

    def cases(self, game):
        out = self.rows("select * from cases where game = ? order by updated desc", (game,))

        for case in out:
            case["questions_open"] = self.one(
                "select count(*) n from questions where case_id = ? and state = 'open'", (case["id"],)
            )["n"]

            case["findings"] = self.one("select count(*) n from findings where case_id = ?", (case["id"],))["n"]
            case["experiments"] = self.one("select count(*) n from experiments where case_id = ?", (case["id"],))["n"]

        return out

    def case(self, case_id):
        case = self.one("select * from cases where id = ?", (case_id,))

        if not case:
            raise ValueError("no such case")

        case["questions"] = self.rows("select * from questions where case_id = ? order by id", (case_id,))

        case["findings"] = [
            dict(f, evidence=json.loads(f["evidence"] or "{}"))
            for f in self.rows("select * from findings where case_id = ? order by id", (case_id,))
        ]

        case["experiments"] = [
            self._experiment(e)
            for e in self.rows("select * from experiments where case_id = ? order by id desc", (case_id,))
        ]

        return case

    def new_case(self, game, title, script, goal, author):
        title = text_of(title, 200, "title")
        stamp = now()

        case_id = self.write(
            game,
            author,
            "case",
            "made case %s" % title,
            "case:{id}",
            "insert into cases (game, title, goal, script, state, author, created, updated) values (?,?,?,?,?,?,?,?)",
            (game, title, str(goal or "")[:2000], script, "open", author_of(author), stamp, stamp),
        )

        return self.case(case_id)

    def change_case(self, case_id, author, title=None, goal=None, state=None, baseline=None, script=None):
        case = self.case(case_id)
        sets, params, said = [], [], []

        if title is not None:
            sets.append("title = ?")
            params.append(text_of(title, 200, "title"))
            said.append("title")

        if goal is not None:
            sets.append("goal = ?")
            params.append(str(goal)[:2000])
            said.append("goal")

        if state is not None:
            if state not in CASE_STATES:
                raise ValueError("state is one of " + ", ".join(CASE_STATES))

            sets.append("state = ?")
            params.append(state)
            said.append("state " + state)

        if baseline is not None:
            sets.append("baseline = ?")
            params.append(baseline)
            said.append("baseline " + baseline)

        if script is not None:
            sets.append("script = ?")
            params.append(script)
            said.append("script")

        if not sets:
            return case

        sets.append("updated = ?")
        params.append(now())

        self.write(
            case["game"],
            author,
            "case",
            "changed %s of case %s" % (", ".join(said), case["title"]),
            "case:%d" % case_id,
            "update cases set %s where id = ?" % ", ".join(sets),
            params + [case_id],
        )

        return self.case(case_id)

    def touch_case(self, case_id):
        with self.lock:
            self.db.execute("update cases set updated = ? where id = ?", (now(), case_id))
            self.db.commit()

    def ask(self, case_id, text, author):
        case = self.case(case_id)
        self.touch_case(case_id)

        return self.write(
            case["game"],
            author,
            "question",
            "asked: " + text_of(text, 1000, "question"),
            "question:{id}",
            "insert into questions (case_id, text, author, created) values (?,?,?,?)",
            (case_id, text_of(text, 1000, "question"), author_of(author), now()),
        )

    def change_question(self, question_id, author, state=None, finding=None, text=None):
        question = self.one("select * from questions where id = ?", (question_id,))

        if not question:
            raise ValueError("no such question")

        case = self.case(question["case_id"])

        if state is not None and state not in ("open", "closed"):
            raise ValueError("state is open or closed")

        self.write(
            case["game"],
            author,
            "question",
            "%s: %s" % ("closed" if (state or question["state"]) == "closed" else "changed", question["text"]),
            "question:%d" % question_id,
            "update questions set state = ?, finding = ?, text = ? where id = ?",
            (
                state or question["state"],
                finding if finding is not None else question["finding"],
                text_of(text, 1000, "question") if text is not None else question["text"],
                question_id,
            ),
        )

        return self.one("select * from questions where id = ?", (question_id,))

    def find(self, case_id, text, evidence, author):
        case = self.case(case_id)
        evidence = evidence if isinstance(evidence, dict) else {}
        evidence = {k: evidence[k] for k in ("run", "seq", "experiment", "site") if k in evidence}
        self.touch_case(case_id)

        return self.write(
            case["game"],
            author,
            "finding",
            "found: " + text_of(text, 2000, "finding"),
            "finding:{id}",
            "insert into findings (case_id, text, evidence, author, created) values (?,?,?,?,?)",
            (case_id, text_of(text, 2000, "finding"), json.dumps(evidence), author_of(author), now()),
        )

    def remove(self, table, row_id, author):
        if table not in ("findings", "questions", "notes", "pins", "experiments"):
            raise ValueError("cannot remove that")

        row = self.one("select * from %s where id = ?" % table, (row_id,))

        if not row:
            raise ValueError("no such " + table[:-1])

        game = row.get("game") or self.case(row["case_id"])["game"]

        self.write(
            game,
            author,
            "remove",
            "removed %s %d" % (table[:-1], row_id),
            None,
            "delete from %s where id = ?" % table,
            (row_id,),
        )

        return True

    def remove_case(self, case_id, author):
        case = self.one("select * from cases where id = ?", (case_id,))

        if not case:
            raise ValueError("no such case")

        with self.lock:
            for table in ("questions", "findings", "experiments"):
                self.db.execute("delete from %s where case_id = ?" % table, (case_id,))

            self.db.execute("delete from cases where id = ?", (case_id,))
            self.db.commit()

        self.log(case["game"], author, "remove", "removed case %d (%s)" % (case_id, case["title"]))

        return True

    def clear(self, what, game, author):
        if what not in CLEARABLE:
            raise ValueError("clear takes one of " + ", ".join(CLEARABLE))

        with self.lock:
            count = self.db.execute("delete from %s where game = ?" % what, (game,)).rowcount
            self.db.commit()

        self.log(game, author, "remove", "cleared %s (%d)" % (what, count))

        return count

    def run_refs(self):
        refs = set()

        for row in self.rows("select base_run, run from experiments"):
            refs.update(v for v in (row["base_run"], row["run"]) if v)

        refs.update(row["baseline"] for row in self.rows("select baseline from cases where baseline is not null"))
        refs.update(row["run"] for row in self.rows("select run from pins"))

        for row in self.rows("select evidence from findings"):
            refs.update(RUN_TEXT.findall(row["evidence"] or ""))

        return refs

    def _experiment(self, row):
        row = dict(row)
        row["change"] = json.loads(row.get("change") or "{}")
        row["result"] = json.loads(row["result"]) if row.get("result") else None

        return row

    def experiment(self, experiment_id):
        row = self.one("select * from experiments where id = ?", (experiment_id,))

        if not row:
            raise ValueError("no such experiment")

        return self._experiment(row)

    def new_experiment(self, case_id, title, base_run, change, author):
        case = self.case(case_id)
        self.touch_case(case_id)

        return self.write(
            case["game"],
            author,
            "experiment",
            "experiment: " + (title or describe_change(change)),
            "experiment:{id}",
            "insert into experiments (case_id, title, base_run, change, author, created) values (?,?,?,?,?,?)",
            (case_id, (title or describe_change(change))[:200], base_run, json.dumps(change), author_of(author), now()),
        )

    def set_experiment_run(self, experiment_id, run_id):
        with self.lock:
            self.db.execute("update experiments set run = ? where id = ?", (run_id, experiment_id))
            self.db.commit()

    def set_experiment_result(self, experiment_id, author, result):
        row = self.experiment(experiment_id)
        game = self.case(row["case_id"])["game"]

        self.write(
            game,
            author,
            "result",
            "experiment %d: %s" % (experiment_id, result.get("text", "")),
            "experiment:%d" % experiment_id,
            "update experiments set result = ? where id = ?",
            (json.dumps(result), experiment_id),
        )

    def notes(self, game, target=None):
        if target:
            return self.rows("select * from notes where game = ? and target = ? order by id", (game, target))

        return self.rows("select * from notes where game = ? order by id desc limit 500", (game,))

    def note(self, game, target, text, author):
        target = text_of(target, 400, "target")

        return self.write(
            game,
            author,
            "note",
            "note on %s: %s" % (target, text_of(text, 4000, "note")),
            "note:{id}",
            "insert into notes (game, target, text, author, created) values (?,?,?,?,?)",
            (game, target, text_of(text, 4000, "note"), author_of(author), now()),
        )

    def labels(self, game):
        return self.rows("select * from labels where game = ? order by target", (game,))

    def label(self, game, target, name, author):
        target = text_of(target, 400, "target")

        if name in (None, ""):
            self.write(
                game,
                author,
                "label",
                "unlabelled " + target,
                None,
                "delete from labels where game = ? and target = ?",
                (game, target),
            )

            return None

        name = text_of(name, 80, "label")

        self.write(
            game,
            author,
            "label",
            "labelled %s as %s" % (target, name),
            "label:" + target,
            "insert or replace into labels (game, target, name, author, created) values (?,?,?,?,?)",
            (game, target, name, author_of(author), now()),
        )

        return name

    def pins(self, game, run=None):
        if run:
            return self.rows("select * from pins where game = ? and run = ? order by seq", (game, run))

        return self.rows("select * from pins where game = ? order by id desc limit 500", (game,))

    def pin(self, game, run, seq, text, author):
        return self.write(
            game,
            author,
            "pin",
            "pinned %s seq %d %s" % (run, seq, str(text or "")[:200]),
            "event:%s:%d" % (run, seq),
            "insert into pins (game, run, seq, text, author, created) values (?,?,?,?,?,?)",
            (game, run, int(seq), str(text or "")[:500], author_of(author), now()),
        )

    def activity(self, game=None, after=0, limit=200):
        if game:
            return self.rows(
                "select * from activity where (game = ? or game is null) and id > ? order by id limit ?",
                (game, after, limit),
            )

        return self.rows("select * from activity where id > ? order by id limit ?", (after, limit))

    def wait_activity(self, after, timeout):
        with self.listeners:
            if (self.one("select max(id) n from activity")["n"] or 0) > after:
                return True

            self.listeners.wait(timeout)

        return (self.one("select max(id) n from activity")["n"] or 0) > after

    def message(self, game, text, ref, author):
        return self.write(
            game,
            author,
            "ask",
            "asked the agent: " + text_of(text, 2000, "message"),
            ref,
            "insert into messages (game, author, text, ref, at) values (?,?,?,?,?)",
            (game, author_of(author), text_of(text, 2000, "message"), ref, now()),
        )

    def messages(self, game=None, pending=True):
        sql = "select * from messages where 1"
        params = []

        if game:
            sql += " and game = ?"
            params.append(game)

        if pending:
            sql += " and done = 0"

        return self.rows(sql + " order by id", params)

    def done_message(self, message_id, author):
        row = self.one("select * from messages where id = ?", (message_id,))

        if not row:
            raise ValueError("no such message")

        self.write(
            row["game"],
            author,
            "ask",
            "picked up: " + row["text"][:200],
            None,
            "update messages set done = 1 where id = ?",
            (message_id,),
        )

        return True


def describe_change(change):
    parts = []

    for site, value in (change.get("force") or {}).items():
        parts.append("force %s = %s" % (site, "true" if value else "false"))

    for item in change.get("add") or []:
        parts.append("add %s %s" % (item.get("class"), item.get("path")))

    for value in change.get("watch") or []:
        parts.append("watch %s" % value)

    for step in change.get("scenario") or []:
        if "fire" in step or "invoke" in step:
            key = "fire" if "fire" in step else "invoke"

            parts.append(
                "server %ss %s at %ss %s"
                % (key, step.get(key), step.get("at", 0), json.dumps(step.get("args", [])))
            )
        else:
            parts.append("server answers %s with %s" % (step.get("reply"), json.dumps(step.get("values", []))))

    for key, value in (change.get("settings") or {}).items():
        parts.append("%s=%s" % (key, json.dumps(value) if isinstance(value, bool) else value))

    return "; ".join(parts) or "rerun"