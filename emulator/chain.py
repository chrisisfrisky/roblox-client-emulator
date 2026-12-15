import json
import re
from pathlib import Path

OBJECT_PATH = re.compile(r"^[A-Za-z]{1,40}(\.[^.\x00-\x1f]{1,100}){1,12}$")
NAME = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9_ .-]{0,60}$")
KINDS = ("LocalScript", "ModuleScript", "Script")
SOURCES = (".bin", ".lua", ".luau")

SETTINGS = {
    "seconds": (int, float),
    "timeout": (int, float),
    "steps": (int, float),
    "rig": str,
    "invent": bool,
    "deferred": bool,
    "trace": bool,
    "checks": bool,
    "player": str,
    "place": int,
    "gameid": int,
    "no_physics": bool,
    "executor": bool,
    "network": bool,
    "hwid": str,
    "executor_name": str,
    "persist_files": bool,
    "files": dict,
    "mock_network": dict, "headers": dict,
}

ENV_SETTINGS = ("executor", "network", "hwid", "executor_name", "persist_files", "files", "mock_network", "headers")

KEYS = {"title", "about", "entry", "then", "tree", "mount", "add", "script_for", "scenario", "lua", "settings"}


class ChainError(ValueError):
    pass


def lua_string(text):
    return (
        '"'
        + "".join(chr(b) if 32 <= b < 127 and b not in (34, 92) else "\\%03d" % b for b in text.encode("utf-8"))
        + '"'
    )


def lua_buffer(data):
    if isinstance(data, str):
        if not re.fullmatch(r"(?:[0-9a-fA-F]{2}){0,65536}", data.replace(" ", "")):
            raise ValueError("$buffer is a hex string or a list of bytes")

        data = list(bytes.fromhex(data.replace(" ", "")))

    if (
        not isinstance(data, list)
        or len(data) > 65536
        or any(not isinstance(b, int) or isinstance(b, bool) or not 0 <= b <= 255 for b in data)
    ):
        raise ValueError("$buffer is a hex string or a list of bytes")

    return 'buffer.fromstring("%s")' % "".join(
        chr(b) if 32 <= b < 127 and b not in (34, 92) else "\\%03d" % b for b in data
    )


def lua_value(value, depth=0):
    if depth > 6:
        raise ValueError("scenario values nest too deep")

    if value is None:
        return "nil"

    if isinstance(value, bool):
        return "true" if value else "false"

    if isinstance(value, (int, float)):
        if value != value or value in (float("inf"), float("-inf")):
            raise ValueError("scenario numbers must be finite")

        return repr(value)

    if isinstance(value, str):
        return lua_string(value)

    if isinstance(value, list):
        return "{" + ", ".join(lua_value(v, depth + 1) for v in value[:200]) + "}"

    if isinstance(value, dict):
        if list(value) == ["$buffer"]:
            return lua_buffer(value["$buffer"])

        return (
            "{"
            + ", ".join(
                "[%s] = %s" % (lua_string(str(k)), lua_value(v, depth + 1)) for k, v in list(value.items())[:200]
            )
            + "}"
        )

    raise ValueError("unsupported scenario value")


def clean_scenario(steps):
    if not isinstance(steps, list):
        raise ValueError("a scenario is a list of steps")

    out = []

    for step in steps[:100]:
        if not isinstance(step, dict):
            raise ValueError("a scenario step is {fire, at, args}, {invoke, at, args} or {reply, values}")

        if "fire" in step or "invoke" in step:
            key = "fire" if "fire" in step else "invoke"
            path, at, args = step[key], step.get("at", 0), step.get("args", [])

            if (
                not OBJECT_PATH.match(str(path))
                or not isinstance(at, (int, float))
                or isinstance(at, bool)
                or not 0 <= at <= 3600
            ):
                raise ValueError("%s needs a full remote path and a time from 0 to 3600 s" % key)

            if not isinstance(args, list):
                raise ValueError("%s args are a list" % key)

            lua_value(args)
            out.append({key: path, "at": at, "args": args})
        elif "reply" in step:
            path, values = step["reply"], step.get("values", [])

            if not OBJECT_PATH.match(str(path)) or not isinstance(values, list):
                raise ValueError("reply needs a full remote path and a list of values")

            lua_value(values)
            out.append({"reply": path, "values": values})
        else:
            raise ValueError("a scenario step is {fire, at, args}, {invoke, at, args} or {reply, values}")

    return out


def scenario_lua(steps, player):
    lines = []

    for step in steps:
        if "fire" in step or "invoke" in step:
            key = "fire" if "fire" in step else "invoke"
            args = ", ".join(lua_value(a) for a in step["args"])

            lines.append(
                "R.after(%r, function() R.server%s(%s%s) end)\n"
                % (
                    float(step["at"]),
                    "Fire" if key == "fire" else "Invoke",
                    lua_string(step[key].replace("LocalName", player)),
                    ", " + args if args else "",
                )
            )
        else:
            values = ", ".join(lua_value(v) for v in step["values"])

            lines.append(
                "R.serverReply(%s, function() return %s end)\n"
                % (lua_string(step["reply"].replace("LocalName", player)), values or "nil")
            )

    return "".join(lines)


def folder_of(game):
    return Path(game) / "chains"


def names(game):
    folder = folder_of(game)
    return sorted(p.stem for p in folder.glob("*.json")) if folder.is_dir() else []


def path_of(game, name):
    if not NAME.match(str(name or "")):
        raise ChainError("a chain name is letters, digits, _ . - and spaces")

    return folder_of(game) / (name + ".json")


def inside(game, rel):
    game = Path(game).resolve()
    rel = str(rel or "")

    if not rel or "\x00" in rel or Path(rel).is_absolute():
        raise ChainError("files are paths inside the game folder, got %r" % rel)

    parts = Path(rel).parts

    if ".." in parts or Path(rel).drive or ":" in rel:
        raise ChainError("%s is outside the game folder" % rel)

    return game / Path(*parts)


def script_file(game, ref, mine):
    kind, _, name = str(ref or "").partition(":")

    if kind == "file":
        path = inside(game, name)
    elif kind == "mine":
        path = (Path(mine) / name).resolve()

        if path.parent != Path(mine).resolve():
            raise ChainError("mine:%s is not a file in scripts" % name)
    elif kind == "dump" and re.fullmatch(r"\d{1,6}", name):
        dump = Path(game) / "dump"
        found = sorted(dump.glob("%03d_*.bin" % int(name))) or sorted(dump.glob(name + "_*.bin"))

        if not found:
            raise ChainError("no dumped script %s" % name)

        path = found[0]
    else:
        raise ChainError("a script is dump:<n>, mine:<file> or file:<path in the game folder>, got %r" % ref)

    if path.suffix not in SOURCES or not path.is_file():
        raise ChainError("%s is not a .bin/.lua/.luau file" % ref)

    return path


def need(cond, message):
    if not cond:
        raise ChainError(message)


def validate(data):
    need(isinstance(data, dict), "a chain is a json object")
    unknown = set(data) - KEYS
    need(not unknown, "unknown chain keys: %s" % ", ".join(sorted(unknown)))
    entry = data.get("entry")
    need(isinstance(entry, dict) and entry.get("script"), "a chain needs entry: {script, path}")

    for key in ("then", "mount", "add"):
        need(isinstance(data.get(key) or [], list), "%s is a list" % key)

    for item in [entry] + list(data.get("then") or []):
        need(isinstance(item, dict) and item.get("script"), "each script to start needs script")
        need(item.get("path") is None or OBJECT_PATH.match(str(item["path"])), "bad script path %r" % item.get("path"))
        need(item.get("class", "LocalScript") in KINDS, "class is LocalScript, ModuleScript or Script")
        need(item.get("env", "script") in ("script", "executor"), "env is script or executor")
        after = item.get("after", 0)

        need(
            isinstance(after, (int, float)) and not isinstance(after, bool) and 0 <= after <= 3600, "after is 0..3600 s"
        )

    need(isinstance(data.get("tree", True), bool), "tree is true or false")

    for item in data.get("mount") or []:
        need(isinstance(item, dict) and item.get("class") in KINDS, "a mount needs class (%s)" % ", ".join(KINDS))

        if "glob" in item:
            need(OBJECT_PATH.match(str(item.get("under"))), "a glob mount needs under: <full path>")
            numbers = item.get("numbers")

            need(
                numbers is None
                or isinstance(numbers, list)
                and len(numbers) == 2
                and all(isinstance(n, int) and not isinstance(n, bool) for n in numbers),
                "numbers is [low, high]",
            )
        else:
            need(
                OBJECT_PATH.match(str(item.get("path"))) and isinstance(item.get("file"), str) and item["file"],
                "a mount needs path and file (or glob)",
            )

    for item in data.get("add") or []:
        need(isinstance(item, dict) and OBJECT_PATH.match(str(item.get("path"))), "an added object needs a path")
        need(re.fullmatch(r"[A-Za-z]{1,60}", str(item.get("class", "Folder"))), "bad class %r" % item.get("class"))

    script_for = data.get("script_for") or {}
    need(isinstance(script_for, dict), "script_for is {module path: script path}")

    for module, script in script_for.items():
        need(
            OBJECT_PATH.match(module) and isinstance(script, str) and OBJECT_PATH.match(script),
            "script_for takes full paths",
        )

    if "scenario" in data:
        data["scenario"] = clean_scenario(data["scenario"] or [])

    need(isinstance(data.get("lua", ""), str), "lua is a string")
    check_settings(data.get("settings") or {})

    return data


def check_settings(settings):
    need(isinstance(settings, dict), "settings is an object")

    for key, value in settings.items():
        need(key in SETTINGS, "unknown setting %s (%s)" % (key, ", ".join(SETTINGS)))

        need(
            isinstance(value, SETTINGS[key]) and not (isinstance(value, bool) and SETTINGS[key] is not bool),
            "bad %s" % key,
        )

    for kind, fields in (settings.get("headers") or {}).items():
        need(kind in ("all", "HttpGet", "request"), "headers takes all, HttpGet and request")
        need(isinstance(fields, dict) and all(isinstance(v, str) for v in fields.values()), "headers.%s is {name: value}" % kind)

    for path, content in (settings.get("files") or {}).items():
        need(path.strip() and isinstance(content, str), "files is {path: text content}")

    for pattern, reply in (settings.get("mock_network") or {}).items():
        need(pattern.strip() and isinstance(reply, dict), "mock_network is {url pattern: {status, body}}")
        need(set(reply) <= {"status", "body"}, "a mock takes status and body (%s)" % pattern)
        status = reply.get("status", 200)
        need(type(status) is int and 100 <= status <= 599, "mock status is 100..599 (%s)" % pattern)


def load(game, name):
    path = path_of(game, name)

    if not path.is_file():
        raise ChainError("no chain %s" % name)

    return load_file(path)


def load_file(path):
    try:
        data = json.loads(Path(path).read_text(encoding="utf-8"))
    except ValueError as e:
        raise ChainError("%s is not valid json: %s" % (Path(path).name, e))

    return validate(data)


def save(game, name, data):
    data = validate(data)
    path = path_of(game, name)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")

    return data


def game_of(path):
    path = Path(path).resolve()
    return path.parent.parent if path.parent.name == "chains" else path.parent


def stem_name(path):
    name = re.sub(r"^\d+_", "", path.stem)
    return re.sub(r"^(LocalScript|ModuleScript|Script)_", "", name)


def mounts(game, data):
    out = []

    for item in data.get("mount") or []:
        if "glob" not in item:
            out.append((item["class"], item["path"], script_file(game, "file:" + item["file"], game)))
            continue

        pattern = str(item["glob"])
        need(".." not in Path(pattern).parts and not Path(pattern).is_absolute(), "glob stays inside the game folder")
        low, high = item.get("numbers") or (None, None)

        for path in sorted(Path(game).glob(pattern)):
            number = re.match(r"^(\d+)", path.stem)

            if low is not None and not (number and low <= int(number.group(1)) <= high):
                continue

            name = stem_name(path)

            if path.suffix in SOURCES and name:
                out.append((item["class"], item["under"] + "." + name, path))

    return out


def add_lua(data, player):
    return "\n".join(
        "R.add(%s, %s)"
        % (lua_string(item.get("class", "Folder")), lua_string(item["path"].replace("LocalName", player)))
        for item in data.get("add") or []
    )


def setup_lua(data, player):
    lines = []

    if data.get("script_for"):
        lines.append("R.scriptFor = R.scriptFor or {}")

        for module, script in data["script_for"].items():
            lines.append(
                "do local m, s = R.find(%s), R.find(%s) if m and s then R.scriptFor[m] = s end end"
                % (lua_string(module.replace("LocalName", player)), lua_string(script.replace("LocalName", player)))
            )

    lines.append(scenario_lua(data.get("scenario") or [], player))

    if data.get("lua", "").strip():
        lines.append("do\n" + data["lua"] + "\nend")

    return "\n".join(lines)