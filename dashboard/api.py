import json
import re
import threading
import time
from urllib.parse import unquote

import chain as chains
import compare as comparing
import story
import tracestore
from workspace import Workspace, describe_change

SETTINGS = {
    "seconds": (int, float),
    "rig": str,
    "invent": bool,
    "deferred": bool,
    "trace": bool,
    "checks": bool,
    "input": str,
    "player": str,
    "place": int,
    "gameid": int,
    "profile": bool,
    **{key: chains.SETTINGS[key] for key in chains.ENV_SETTINGS},
}


def settings_of(config):
    env = config.get("env") or {}

    return {k: env.get(k) if k in chains.ENV_SETTINGS else config.get(k) for k in SETTINGS}


class NotFound(Exception):
    pass


TARGET = re.compile(r"^(case|run|event|site|instance|string|value|check|remote|script|experiment|finding):.{1,380}$")


class Api:
    def __init__(self, server, workspace_path):
        self.s = server
        self.ws = Workspace(workspace_path)
        self.configs = {}
        self.summaries = {}
        self.lock = threading.Lock()
        self.ui = {"selection": None, "follow": False}
        self.unblocking = set()
        server.finished_hooks.append(self.after_run)

    def config(self, run_id):
        if run_id in self.configs:
            return self.configs[run_id]

        if not self.s.RUN_ID.match(run_id or ""):
            raise NotFound("no such run")

        path = self.s.RUNS / run_id / "config.json"

        if not path.is_file():
            raise NotFound("no such run")

        config = json.loads(path.read_text("utf-8"))
        self.configs[run_id] = config

        return config

    def summary(self, run_id):

        if run_id in self.summaries:
            return self.summaries[run_id]

        self.config(run_id)
        folder = self.s.RUNS / run_id
        cached = folder / "summary.json"

        if cached.is_file():
            try:
                data = json.loads(cached.read_text("utf-8"))
                self.summaries[run_id] = data

                return data
            except ValueError:
                pass

        data = self.s.read_run(run_id)

        if not data["running"] and finished(folder):
            cached.write_text(json.dumps(data), "utf-8")
            self.summaries[run_id] = data

        return data

    def runs(self, game=None, case=None, script=None, limit=50):
        out = []

        if not self.s.RUNS.is_dir():
            return out

        for folder in sorted(self.s.RUNS.iterdir(), reverse=True):
            if not self.s.RUN_ID.match(folder.name) or not (folder / "config.json").is_file():
                continue

            config = self.config(folder.name)

            if config.get("replay_of"):
                continue

            if game and config.get("game") != game:
                continue

            if case is not None and config.get("case") != case:
                continue

            if script and script_ref(config) != script:
                continue

            data = self.summary(folder.name)

            out.append(
                {
                    "id": folder.name,
                    "script": script_ref(config),
                    "name": config.get("name"),
                    "case": config.get("case"),
                    "experiment": config.get("experiment"),
                    "author": config.get("author", "you"),
                    "running": data["running"],
                    "verdict": data["result"]["verdict"],
                    "events": data["events"],
                    "sent": data["result"]["stats"]["sent"],
                }
            )

            if len(out) >= limit:
                break

        return out

    def start_run(self, body, author):
        request = dict(body)
        script = request.pop("script", None)

        if script:
            request.update(parse_script(script))

        request["author"] = author
        run_id = self.s.start(request)
        config = self.config(run_id)

        self.ws.log(
            config["game"],
            author,
            "run",
            "started %s %s" % (config["name"], describe_settings(config)),
            "run:" + run_id,
        )

        if config.get("case"):
            self.ws.touch_case(config["case"])

        return run_id

    def after_run(self, run_id):
        self.configs.pop(run_id, None)
        self.summaries.pop(run_id, None)
        config = self.config(run_id)

        if config.get("replay_of"):
            return

        data = self.summary(run_id)

        self.ws.log(
            config["game"],
            config.get("author"),
            "run",
            "%s ended: %s" % (config["name"], data["result"]["verdict"]["text"]),
            "run:" + run_id,
        )

        if config.get("experiment"):
            experiment = self.ws.experiment(config["experiment"])

            if experiment.get("base_run"):
                result = self.compare(experiment["base_run"], run_id)

                self.ws.set_experiment_result(
                    experiment["id"],
                    experiment.get("author"),
                    comparing.outcome(result, self.summary(experiment["base_run"]), data),
                )

    def events(self, run_id, q="", after=0, limit=200, last=False):
        self.config(run_id)
        folder = self.s.RUNS / run_id

        if not (folder / "events.jsonl").is_file():
            return {"events": [], "next": None, "total": 0}

        db = self.s.store_of(folder)

        try:
            found, more = tracestore.query(db, q[:500], after, limit, last=last)

            if last:
                more = None

            return {"events": found, "next": more, "total": tracestore.count(db)}
        finally:
            db.close()

    def inspect(self, run_id, seq, author, timeout=300):

        config = self.config(run_id)
        seq = int(seq)

        if seq < 1:
            raise ValueError("seq starts at 1")

        cached = self.s.RUNS / run_id / ("inspect_%d.json" % seq)

        if cached.is_file():
            return json.loads(cached.read_text("utf-8"))

        request = settings_of(config)
        request.update(parse_script(script_ref(config)))

        request.update(
            game=config["game"],
            force=config.get("force") or {},
            watch=config.get("watch") or [],
            add=config.get("add") or [],
            scenario=config.get("scenario") or [],
            inspect=seq,
            replay_of=run_id,
            author=author,
        )

        replay = self.s.start(request)
        started = time.time()

        while self.s.running(replay) and time.time() - started < timeout:
            time.sleep(0.25)

        if self.s.running(replay):
            self.s.stop(replay)
            raise ValueError("the replay did not reach event %d within %d s" % (seq, timeout))

        original = self.s.store_of(self.s.RUNS / run_id)

        try:
            again = self.s.store_of(self.s.RUNS / replay)
        except BaseException:
            original.close()
            raise

        try:
            found = again.execute("select raw from events where k = 'inspect' limit 1").fetchone()
            mine = original.execute("select * from events where seq = ?", (seq,)).fetchone()
            theirs = again.execute("select * from events where seq = ?", (seq,)).fetchone()
            same = bool(mine and theirs and comparing.signature(dict(mine)) == comparing.signature(dict(theirs)))

            result = {
                "run": run_id,
                "seq": seq,
                "replay": replay,
                "same": same,
                "event": comparing.brief(original, seq) if mine else None,
                "replay_event": comparing.brief(again, seq) if theirs else None,
                "frames": json.loads(found[0])["frames"] if found else [],
                "note": None if found else "the replay ended before event %d" % seq,
            }
        finally:
            original.close()
            again.close()

        if found:
            cached.write_text(json.dumps(result), "utf-8")

        self.ws.log(
            config["game"],
            author,
            "inspect",
            "inspected %s at #%d%s" % (config["name"], seq, "" if same else " (replay differed)"),
            "event:%s:%d" % (run_id, seq),
        )

        return result

    def origin(self, run_id, value):
        self.config(run_id)
        folder = self.s.RUNS / run_id

        if not (folder / "events.jsonl").is_file():
            return {"value": value, "matches": []}

        db = self.s.store_of(folder)

        try:
            return story.origin(db, value[:400])
        finally:
            db.close()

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
        "MouseButton1Click": "TextButton",
        "Text": "TextLabel",
    }

    def unblock(self, case_id, author, rounds=8):

        case = self.ws.case(case_id)
        state = self.case(case_id)["state_line"]
        start = (state.get("latest") or {}).get("id") or case.get("baseline")

        if not start:
            raise ValueError("the case has no run yet")

        with self.lock:
            if case_id in self.unblocking:
                raise RuntimeError("already adding missing objects for this case")

            self.unblocking.add(case_id)

        def work():
            run_id = start

            try:
                for round_ in range(1, rounds + 1):
                    while self.s.running(run_id):
                        time.sleep(0.5)

                    data = self.summary(run_id)

                    if data["result"]["verdict"]["level"] != "bad":
                        waits = [b["what"] for b in data["result"]["blockers"] if b["kind"] == "waiting"]

                        self.ws.log(
                            case["game"],
                            author,
                            "unblock",
                            "it no longer fails after %d round(s): %s%s"
                            % (
                                round_ - 1,
                                data["result"]["verdict"]["text"],
                                "; still waits for " + ", ".join(waits) if waits else "",
                            ),
                            "run:" + run_id,
                        )

                        return

                    added = {a["path"]: a["class"] for a in self.config(run_id).get("add") or []}
                    change = []

                    for b in data["result"]["blockers"]:
                        if b["kind"] == "retype":
                            change.append({"class": b["guess"], "path": b["what"]})
                            continue

                        if b["kind"] not in ("missing", "waiting"):
                            continue

                        parent, _, member = b["what"].rpartition(".")

                        if (
                            parent in added
                            and member in self.MEMBER_CLASS
                            and added[parent] != self.MEMBER_CLASS[member]
                        ):
                            change.append({"class": self.MEMBER_CLASS[member], "path": parent})
                        elif b["what"] not in added:
                            change.append({"class": b.get("guess") or "Folder", "path": b["what"]})

                    if not change:
                        self.ws.log(
                            case["game"],
                            author,
                            "unblock",
                            "nothing more is missing after %d round(s): %s"
                            % (round_ - 1, data["result"]["verdict"]["text"]),
                            "run:" + run_id,
                        )

                        return

                    experiment = self.new_experiment(
                        case_id,
                        {
                            "change": {"add": change},
                            "base_run": run_id,
                            "title": "auto: add "
                            + ", ".join(c["path"].rsplit(".", 1)[-1] + " (" + c["class"] + ")" for c in change),
                        },
                        author,
                    )

                    run_id = experiment["run"]

                self.ws.log(
                    case["game"],
                    author,
                    "unblock",
                    "stopped after %d rounds; it may still be missing things" % rounds,
                    "run:" + run_id,
                )
            except Exception as problem:
                self.ws.log(case["game"], author, "unblock", "adding missing objects stopped: %s" % problem, None)
            finally:
                self.unblocking.discard(case_id)

        threading.Thread(target=work, daemon=True).start()

        self.ws.log(
            case["game"],
            author,
            "unblock",
            "adding missing objects to %s, one round at a time" % case["title"],
            "case:%d" % case_id,
        )

        return {"started": True, "from": start}

    def view(self, run_id, name):
        config = self.config(run_id)
        folder = self.s.RUNS / run_id

        if not (folder / "events.jsonl").is_file():
            return {}

        cached = folder / ("view_%s.json" % name)

        if cached.is_file():
            try:
                return json.loads(cached.read_text("utf-8"))
            except ValueError:
                pass

        db = self.s.store_of(folder)

        try:
            data = story.surface(db, config) if name == "surface" else getattr(story, name)(db)
        finally:
            db.close()

        if not self.s.running(run_id) and finished(folder):
            cached.write_text(json.dumps(data), "utf-8")

        return data

    def density(self, run_id, q, buckets):
        self.config(run_id)
        folder = self.s.RUNS / run_id

        if not (folder / "events.jsonl").is_file():
            return {"start": 0, "end": 0, "buckets": []}

        db = self.s.store_of(folder)

        try:
            return tracestore.density(db, q[:500], buckets)
        finally:
            db.close()

    def compare(self, a, b, window=400):
        self.config(a)
        self.config(b)
        db_a = self.s.store_of(self.s.RUNS / a)

        try:
            db_b = self.s.store_of(self.s.RUNS / b)

            try:
                result = comparing.compare(db_a, db_b, window=window)
            finally:
                db_b.close()
        finally:
            db_a.close()

        config_a, config_b = self.config(a), self.config(b)
        result["setup"] = setup_difference(config_a, config_b)
        result["runs"] = [a, b]

        return result

    def case(self, case_id):
        case = self.ws.case(case_id)
        runs = self.runs(case["game"], case=case_id, limit=200)
        case["runs"] = runs
        latest = runs[0] if runs else None
        state = {"latest": latest}

        if latest and case.get("baseline") and latest["id"] != case["baseline"] and not latest["running"]:
            try:
                result = self.compare(case["baseline"], latest["id"], window=50)

                state["against_baseline"] = comparing.outcome(
                    result, self.summary(case["baseline"]), self.summary(latest["id"])
                )
            except NotFound:
                pass

        case["state_line"] = state
        return case

    def new_case(self, body, author):
        game = self.game(body.get("game"))
        script = body.get("script")

        if script:
            parse_script(script)

        case = self.ws.new_case(game, body.get("title") or script or "case", script, body.get("goal"), author)

        if script and body.get("run", True):
            settings = clean_settings(body.get("settings") or {})
            run_id = self.start_run(dict(settings, game=game, script=script, case=case["id"]), author)
            case = self.ws.change_case(case["id"], author, baseline=run_id)

        return self.case(case["id"])

    def new_experiment(self, case_id, body, author):
        case = self.ws.case(case_id)
        base = body.get("base_run") or case.get("baseline")

        if not base:
            raise ValueError("the case has no baseline run yet: run its script first")

        base_config = self.config(base)
        change = clean_change(body.get("change") or {})
        request = settings_of(base_config)
        request.update(change.get("settings", {}))
        request["game"] = base_config["game"]
        request.update(parse_script(script_ref(base_config)))
        request["force"] = dict(base_config.get("force") or {}, **change.get("force", {}))
        request["watch"] = list(dict.fromkeys((base_config.get("watch") or []) + change.get("watch", [])))
        base_added = [a for a in base_config.get("add") or []]
        merged = {a["path"]: a for a in base_added}
        merged.update({a["path"]: a for a in change.get("add", [])})
        request["add"] = list(merged.values())
        request["scenario"] = (base_config.get("scenario") or []) + change.get("scenario", [])

        if change.get("force"):
            request["checks"] = True

        experiment_id = self.ws.new_experiment(case_id, body.get("title"), base, change, author)
        request["case"], request["experiment"] = case_id, experiment_id

        try:
            run_id = self.start_run(request, author)
        except Exception:
            self.ws.remove("experiments", experiment_id, author)
            raise

        self.ws.set_experiment_run(experiment_id, run_id)
        return self.ws.experiment(experiment_id)

    def run_game(self, run_id):
        try:
            return self.config(run_id).get("game")
        except (NotFound, ValueError):
            return None

    def forget_run(self, run_id):
        removed = self.s.remove_run(run_id)
        self.summaries.pop(run_id, None)
        self.configs.pop(run_id, None)

        return removed

    def clean_runs(self, body, author):
        game = body.get("game")
        keep = set() if body.get("all") else self.ws.run_refs()
        hours = body.get("older_than_hours")
        cutoff = time.time() - float(hours) * 3600 if hours else None
        alive = set(self.s.alive_runs())
        picked, kept = [], []

        if self.s.RUNS.is_dir():
            for folder in sorted(self.s.RUNS.iterdir()):
                if not self.s.RUN_ID.match(folder.name):
                    continue

                config = {}

                try:
                    config = self.config(folder.name)
                except (NotFound, ValueError):
                    pass

                if game and config.get("game") != game:
                    continue

                held = folder.name in keep or config.get("replay_of") in keep or folder.name in alive

                if held or cutoff and folder.stat().st_mtime > cutoff:
                    kept.append(folder.name)
                else:
                    picked.append(folder.name)

        if body.get("dry_run", True):
            return {"would_remove": picked, "kept": kept}

        removed, failed = [], {}

        for run_id in picked:
            try:
                self.forget_run(run_id)
                removed.append(run_id)
            except ValueError as e:
                failed[run_id] = str(e)

        self.ws.log(game, author, "remove", "cleaned %d runs, kept %d" % (len(removed), len(kept)))

        return {"removed": removed, "kept": kept, "failed": failed}

    def game(self, game):
        if not self.s.known(game):
            raise ValueError("no such game")

        return game

    def scripts(self, game):
        game = self.game(game)
        data = self.s.tree(game)
        last = {}

        for run in self.runs(game, limit=500):
            last.setdefault(run["script"], run)

        cases = {}

        for case in self.ws.cases(game):
            if case.get("script"):
                cases.setdefault(case["script"], case["id"])

        out = []

        for item in data["scripts"]:
            ref = "dump:" + item["number"]
            run = last.get(ref)

            out.append(
                dict(item, ref=ref, case=cases.get(ref), last=run and {"id": run["id"], "verdict": run["verdict"]})
            )

        for item in self.s.chain_list(game):
            ref = "chain:" + item["name"]
            run = last.get(ref)

            out.append(
                {
                    "ref": ref,
                    "path": "chains." + item["name"],
                    "kind": "Chain",
                    "title": item["title"],
                    "error": item.get("error"),
                    "protected": False,
                    "case": cases.get(ref),
                    "last": run and {"id": run["id"], "verdict": run["verdict"]},
                }
            )

        for name in self.s.mine():
            ref = "mine:" + name
            run = last.get(ref)

            out.append(
                {
                    "ref": ref,
                    "path": "scripts." + name.rsplit(".", 1)[0].replace(".", "_"),
                    "kind": "LocalScript",
                    "protected": False,
                    "case": cases.get(ref),
                    "last": run and {"id": run["id"], "verdict": run["verdict"]},
                }
            )

        return out

    def handle(self, method, path, query, body, author):
        parts = [unquote(p) for p in path.split("/") if p][2:]
        q = query.get

        if not parts:
            raise NotFound("not found")

        head = parts[0]

        if method == "GET":
            if parts == ["games"]:
                return {"games": self.s.games(), "running": self.s.alive_runs()}

            if parts == ["scripts"]:
                return {"scripts": self.scripts(q("game"))}

            if parts == ["tree"]:
                data = self.s.tree(self.game(q("game")))

                return {
                    "scripts": data["scripts"],
                    "remotes": data["remotes"],
                    "defaults": data["defaults"],
                    "added": self.s.project(q("game"))["add"],
                    "classes": self.s.CLASSES,
                }

            if parts == ["chains"]:
                return {"chains": self.s.chain_list(self.game(q("game")))}

            if parts == ["saved_files"]:
                return self.s.saved_files(self.game(q("game")))

            if parts == ["files"]:
                return {"files": self.s.game_files(self.game(q("game")))}

            if head == "chains" and len(parts) == 2:
                return self.s.chain_get(self.game(q("game")), parts[1])

            if parts == ["cases"]:
                return {"cases": self.ws.cases(self.game(q("game")))}

            if head == "cases" and len(parts) == 2:
                return self.case(int(parts[1]))

            if head == "experiments" and len(parts) == 2:
                return self.ws.experiment(int(parts[1]))

            if parts == ["runs"]:
                case = q("case")
                return {"runs": self.runs(q("game"), int(case) if case else None, q("script"), int(q("limit") or 50))}

            if head == "runs" and len(parts) == 2:
                data = dict(self.summary(parts[1]))
                data["pins"] = self.ws.pins(data["config"]["game"], parts[1])

                return data

            if head == "runs" and len(parts) == 3 and parts[2] == "events":
                return self.events(
                    parts[1], q("q") or "", int(q("after") or 0), int(q("limit") or 200), q("last") == "1"
                )

            if head == "runs" and len(parts) == 3 and parts[2] == "origin":
                return self.origin(parts[1], q("value") or "")

            if (
                head == "runs"
                and len(parts) == 3
                and parts[2] in ("story", "surface", "strings", "objects", "threads", "profile")
            ):
                return self.view(parts[1], parts[2])

            if head == "runs" and len(parts) == 3 and parts[2] == "density":
                return self.density(parts[1], q("q") or "", int(q("buckets") or 200))

            if head == "runs" and len(parts) == 3 and parts[2] == "log":
                return self.s.log_of(parts[1])

            if parts == ["compare"]:
                return self.compare(q("a") or "", q("b") or "", int(q("window") or 400))

            if parts == ["notes"]:
                return {"notes": self.ws.notes(self.game(q("game")), q("target"))}

            if parts == ["labels"]:
                return {"labels": self.ws.labels(self.game(q("game")))}

            if parts == ["pins"]:
                return {"pins": self.ws.pins(self.game(q("game")), q("run"))}

            if parts == ["activity"]:
                return {"activity": self.ws.activity(q("game"), int(q("after") or 0), int(q("limit") or 200))}

            if parts == ["messages"]:
                return {"messages": self.ws.messages(q("game"), q("all") != "1")}

            if parts == ["ui"]:
                return self.ui
        elif method == "POST":
            if parts == ["runs"]:
                return {"id": self.start_run(body, author)}

            if parts == ["scripts", "add"]:
                return {"ref": "mine:" + self.s.mine_add(body.get("name"), body.get("source"), body.get("base64"))}

            if parts == ["runs", "clean"]:
                return self.clean_runs(body, author)

            if head == "runs" and len(parts) == 3 and parts[2] == "remove":
                game = self.run_game(parts[1])
                removed = self.forget_run(parts[1])
                self.ws.log(game, author, "remove", "removed run %s" % parts[1])

                return {"removed": removed}

            if head == "cases" and len(parts) == 3 and parts[2] == "remove":
                return {"removed": self.ws.remove_case(int(parts[1]), author)}

            if parts == ["saved_files", "clear"]:
                game = self.game(body.get("game"))
                result = self.s.saved_clear(game)
                self.ws.log(game, author, "remove", "cleared the saved executor files")

                return result

            if head == "clear" and len(parts) == 2:
                return {"removed": self.ws.clear(parts[1], self.game(body.get("game")), author)}

            if head == "chains" and len(parts) == 2:
                game = self.game(body.get("game"))
                saved = self.s.chain_save(game, parts[1], body.get("chain"))
                self.ws.log(game, author, "chain", "saved chain %s" % parts[1], "chain:" + parts[1])

                return saved

            if head == "chains" and len(parts) == 3 and parts[2] == "remove":
                game = self.game(body.get("game"))
                removed = self.s.chain_remove(game, parts[1])
                self.ws.log(game, author, "chain", "removed chain %s" % parts[1], "chain:" + parts[1])

                return {"removed": removed}

            if head == "runs" and len(parts) == 3 and parts[2] == "inspect":
                return self.inspect(parts[1], body.get("seq"), author)

            if head == "runs" and len(parts) == 3 and parts[2] == "stop":
                self.config(parts[1])
                return {"stopped": self.s.stop(parts[1])}

            if parts == ["cases"]:
                return self.new_case(body, author)

            if head == "cases" and len(parts) == 2:
                self.ws.change_case(
                    int(parts[1]),
                    author,
                    body.get("title"),
                    body.get("goal"),
                    body.get("state"),
                    body.get("baseline") and self.config(body["baseline"]) and body["baseline"],
                )

                return self.case(int(parts[1]))

            if head == "cases" and len(parts) == 3 and parts[2] == "questions":
                return {"id": self.ws.ask(int(parts[1]), body.get("text"), author)}

            if head == "cases" and len(parts) == 3 and parts[2] == "findings":
                return {"id": self.ws.find(int(parts[1]), body.get("text"), body.get("evidence"), author)}

            if head == "cases" and len(parts) == 3 and parts[2] == "unblock":
                return self.unblock(int(parts[1]), author, int(body.get("rounds") or 8))

            if head == "cases" and len(parts) == 3 and parts[2] == "experiments":
                return self.new_experiment(int(parts[1]), body, author)

            if head == "questions" and len(parts) == 2:
                return self.ws.change_question(
                    int(parts[1]), author, body.get("state"), body.get("finding"), body.get("text")
                )

            if (
                len(parts) == 3
                and parts[2] == "remove"
                and head in ("findings", "questions", "notes", "pins", "experiments")
            ):
                return {"removed": self.ws.remove(head, int(parts[1]), author)}

            if parts == ["notes"]:
                return {
                    "id": self.ws.note(
                        self.game(body.get("game")), check_target(body.get("target")), body.get("text"), author
                    )
                }

            if parts == ["labels"]:
                return {
                    "name": self.ws.label(
                        self.game(body.get("game")), check_target(body.get("target")), body.get("name"), author
                    )
                }

            if parts == ["pins"]:
                self.config(body.get("run"))

                return {
                    "id": self.ws.pin(
                        self.game(body.get("game")), body["run"], int(body.get("seq")), body.get("text"), author
                    )
                }

            if parts == ["messages"]:
                return {
                    "id": self.ws.message(
                        self.game(body.get("game")),
                        body.get("text"),
                        body.get("ref") and check_target(body["ref"]),
                        author,
                    )
                }

            if head == "messages" and len(parts) == 3 and parts[2] == "done":
                return {"done": self.ws.done_message(int(parts[1]), author)}

            if parts == ["ui", "selection"]:
                selection = body.get("selection")

                if selection is not None:
                    if not isinstance(selection, dict):
                        raise ValueError("selection is {target, …} or null")

                    check_target(selection.get("target"))

                self.ui["selection"] = selection
                return self.ui

            if parts == ["ui", "follow"]:
                self.ui["follow"] = body.get("follow") is True
                return self.ui

            if parts == ["ui", "focus"]:
                target = check_target(body.get("target"))
                self.ws.log(self.game(body.get("game")), author, "focus", "points to " + target, target)

                return {"ok": True}

        raise NotFound("not found")


def finished(folder):

    if (folder / "stopped").is_file():
        return True

    path = folder / "events.jsonl"

    if not path.is_file():
        runner = folder / "runner.txt"
        return runner.is_file() and runner.stat().st_size > 0

    with open(path, "rb") as handle:
        handle.seek(max(0, path.stat().st_size - 400))
        return b'"k": "exit"' in handle.read()


def script_ref(config):
    if config.get("chain"):
        return "chain:" + config["chain"]

    return ("mine:" + config["mine"]) if config.get("mine") else ("dump:" + str(config.get("number")))


def parse_script(ref):
    kind, _, name = str(ref or "").partition(":")

    if kind == "dump" and re.fullmatch(r"\d{1,6}", name):
        return {"number": name, "mine": None}

    if kind == "mine" and name:
        return {"mine": name}

    if kind == "chain" and name:
        return {"chain": name, "mine": None}

    raise ValueError("a script is dump:<number>, mine:<file name> or chain:<name>")


def clean_settings(settings):
    out = {}

    if not isinstance(settings or {}, dict):
        raise ValueError("settings is an object")

    for key, value in (settings or {}).items():
        if key not in SETTINGS:
            raise ValueError("unknown setting %s (%s)" % (key, ", ".join(SETTINGS)))

        if not isinstance(value, SETTINGS[key]) or (SETTINGS[key] in (int, (int, float)) and isinstance(value, bool)):
            raise ValueError("bad value for " + key)

        out[key] = value

    chains.check_settings({k: v for k, v in out.items() if k in chains.ENV_SETTINGS})

    return out


def clean_change(change):
    if not isinstance(change, dict):
        raise ValueError("change is an object")

    out = {}
    force = change.get("force") or {}

    if not isinstance(force, dict) or not all(isinstance(v, bool) for v in force.values()):
        raise ValueError("force is {site: true|false}")

    if force:
        out["force"] = force

    watch = change.get("watch") or []

    if not isinstance(watch, list):
        raise ValueError("watch is a list of values")

    if watch:
        out["watch"] = [str(v)[:100] for v in watch[:20]]

    add = change.get("add") or []

    if not isinstance(add, list) or not all(isinstance(a, dict) for a in add):
        raise ValueError("add is a list of {class, path}")

    if add:
        out["add"] = [{"class": a.get("class"), "path": a.get("path")} for a in add[:50]]

    if change.get("settings"):
        out["settings"] = clean_settings(change["settings"])

    scenario = change.get("scenario") or []

    if not isinstance(scenario, list):
        raise ValueError("scenario is a list of {fire, at, args} or {reply, values}")

    if scenario:
        out["scenario"] = scenario[:100]

    return out


def check_target(target):
    if not isinstance(target, str) or not TARGET.match(target):
        raise ValueError("a target looks like run:<id>, event:<run>:<seq>, site:<chunk|proto|pc>, case:<id>, …")

    return target


def describe_settings(config):
    parts = ["seconds=%s" % config.get("seconds")]

    for key in ("invent", "deferred", "trace", "checks"):
        if config.get(key):
            parts.append(key)

    for key in ("executor", "network"):
        if (config.get("env") or {}).get(key):
            parts.append(key)

    if config.get("force"):
        parts.append(describe_change({"force": config["force"]}))

    return " ".join(parts)


def setup_difference(a, b):
    out = []

    for key in list(SETTINGS) + ["force", "watch", "add", "scenario"]:
        left, right = ((c.get("env") or {}) if key in chains.ENV_SETTINGS else c for c in (a, b))

        if left.get(key) != right.get(key):
            out.append({"setting": key, "a": left.get(key), "b": right.get(key)})

    return out