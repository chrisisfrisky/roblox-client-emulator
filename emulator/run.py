import json
import argparse
import os
import re
import secrets
import subprocess
import sys
import threading
import time
from pathlib import Path
from xml.etree import ElementTree

import bridge
import bytecode
import executor
import chain as chains
from rbx import unicode_data

HERE = Path(__file__).resolve().parent
RBX = HERE / "rbx"
HOST = HERE / "host" / "build" / "emuhost.exe"
COMPILER = HERE / "host" / "build" / "luau-compile.exe"
DECODE = pow(227, -1, 256)


ENTRY = re.compile(r"^(\d+)(?:_\S+)?\s+\S+\s+(LocalScript|ModuleScript|Script)\s+(.+?)\s+\d+$")
RESERVED = re.compile(r"^(con|prn|aux|nul|com\d|lpt\d)(\.|$)", re.I)
SETTING_ARGS = {"gameid": "game", "network": "live_network", "mock_network": "mocks"}


def file_stem(name):
    stem = re.sub(r'[<>:"/\\|?*\x00-\x1f]', "_", name).rstrip(". ")[:80] or "script"
    return "_" + stem if RESERVED.match(stem) else stem


def write_shared(path, text):
    spare = path.with_name("%s.%d.tmp" % (path.name, os.getpid()))
    spare.write_text(text, encoding="utf-8")

    for _ in range(20):
        try:
            os.replace(spare, path)
            return
        except PermissionError:
            time.sleep(0.05)

    spare.unlink(missing_ok=True)

    if not path.exists():
        raise PermissionError("could not write %s" % path)


def tree(folder, player, work):
    folder = Path(folder)
    entries = []

    for line in (folder / "_index.txt").read_text(encoding="utf-8", errors="replace").splitlines():
        found = ENTRY.match(line)

        if not found:
            continue

        number, kind, full = found.groups()
        files = sorted(folder.glob(number + "_*.bin")) or sorted((folder / "bc").glob(number + "_*.bin"))

        if files:
            entries.append((kind, full, files[0]))

    dumped = {full.split(".")[1] for _, full, _ in entries if full.startswith("Players.") and full.count(".") > 1}
    (work / "tree").mkdir(exist_ok=True)
    out = []

    for index, (kind, full, path) in enumerate(entries):
        parts = full.split(".")

        if len(parts) > 1 and parts[0] in ("Players", "Workspace") and parts[1] in dumped:
            parts[1] = player

        code = work / "tree" / ("%d.luauc" % index)
        code.write_bytes(unscramble(path.read_bytes()))
        out.append((kind, ".".join(parts), path, code))

    return out


def compiled(path):
    path = Path(path)

    if path.suffix in (".lua", ".luau"):
        done = subprocess.run([str(COMPILER), "--binary", "-O1", str(path)], capture_output=True)

        if done.returncode:
            sys.exit((done.stderr or done.stdout).decode("utf-8", "replace").strip() or "luau-compile failed")

        return done.stdout

    return unscramble(path.read_bytes())


def unscramble(data):
    out = bytearray(data)
    r = bytecode.Reader(data)
    r.u8()
    types = r.u8()

    for _ in range(r.var()):
        r.take(r.var())

    if types == 3:
        while r.u8() != 0:
            r.var()

    for _ in range(r.var()):
        size = r.var()
        end = r.p + size
        r.take(5)
        r.take(r.var())
        count = r.var()
        start = r.p
        i = 0

        while i < count:
            op = (data[start + 4 * i] * DECODE) & 255
            out[start + 4 * i] = op
            i += 2 if op in bytecode.HAS_AUX else 1

        r.p = end

    return bytes(out)


def quote(text):
    return (
        '"'
        + "".join(chr(b) if 32 <= b < 127 and b not in (34, 92) else "\\%03d" % b for b in text.encode("utf-8"))
        + '"'
    )


def watched_values(args):
    values = [str(v) for v in (args.game, args.place) if v >= 1000]
    values += [quote(args.player), "111111111", quote("3f1c8b2e-64d1-4a97-bc3e-7d21a9f05e48")]

    for text in args.watch:
        values.append(text if re.fullmatch(r"-?\d+(\.\d+)?", text) else quote(text))

    return values


def forces(args):
    for item in args.force:
        site, _, result = item.rpartition("=")

        if not site or result not in ("true", "false"):
            sys.exit("--force takes SITE=true or SITE=false, got " + item)

        yield site, result


def readable(raw, seen):
    try:
        row = json.loads(raw.decode("utf-8", "replace"))
    except ValueError:
        return None

    if row.get("k") == "check":
        answer = {True: "true", False: "false", None: "?"}[row.get("r")]
        mark = {2: "* ", 1: "  ", 0: ". "}[row.get("level", 0)]

        return "check %sline %s: %s %s %s -> %s%s   [%s]" % (
            mark,
            row.get("line"),
            row["a"],
            row["op"],
            row["b"],
            answer,
            " (forced)" if row.get("forced") else "",
            row["site"],
        )

    if row.get("k") == "caught":
        return "caught " + row.get("text", "")

    return None


def api_table():
    classes, enums = {}, {}
    current = None
    types, names, services = {}, {}, {}

    for line in (RBX / "data" / "types.tsv").read_text(encoding="utf-8").splitlines():
        f = line.split(chr(9)) + [""] * 6
        types.setdefault(f[0], []).append((f[1], f[2], f[3], f[5] != "-"))

    for line in (RBX / "data" / "names.tsv").read_text(encoding="utf-8").splitlines():
        f = line.split(chr(9))

        if f[0] == "name":
            names[f[1]] = f[2]
        elif f[0] == "service":
            services[f[1]] = f[2]

    for line in (RBX / "data" / "api.tsv").read_text(encoding="utf-8").splitlines() + (
        RBX / "data" / "api_extra.tsv"
    ).read_text(encoding="utf-8").splitlines():
        f = line.split("\t")

        if f[0] == "C":
            current = classes[f[1]] = {"super": f[2], "creatable": f[3], "props": {}, "methods": [], "events": []}
        elif f[0] == "P":
            f += [""] * (5 - len(f))
            current["props"][f[1]] = (f[3], f[4])
        elif f[0] == "M":
            current["methods"].append(f[1])
        elif f[0] == "E":
            current["events"].append(f[1])
        elif f[0] == "N":
            enums[f[1]] = enums.get(f[1], "") + (f[2] if len(f) > 2 else "")

    enums = {}

    for line in (RBX / "data" / "enums_full.tsv").read_text(encoding="utf-8").splitlines():
        _, name, items = line.split(chr(9))
        enums[name] = items

    signatures = {}

    for line in (RBX / "data" / "signatures.tsv").read_text(encoding="utf-8").splitlines():
        owner, method, returns, params, capability, yields = line.split(chr(9))

        listed = ",".join(
            "{kind=%s,optional=%s}" % (quote(x.rstrip("?")), "true" if x.endswith("?") else "false")
            for x in params.split(";")
            if x
        )

        signatures.setdefault(owner, []).append(
            "[%s]={returns=%s,capability=%s,yields=%s,params={%s}}"
            % (quote(method), quote(returns), quote(capability), "true" if yields else "false", listed)
        )

    parents = dict(
        line.split(chr(9)) for line in (RBX / "data" / "classes.tsv").read_text(encoding="utf-8").splitlines()
    )

    for name, parent in parents.items():
        if name not in classes:
            classes[name] = {
                "super": "" if parent == "<<<ROOT>>>" else parent,
                "creatable": "-",
                "props": {},
                "methods": [],
                "events": [],
            }

    for owner, methods in ((c, [m.split("]=")[0][1:] for m in v]) for c, v in signatures.items()):
        if owner in classes:
            classes[owner]["methods"] = list(
                dict.fromkeys(
                    list(classes[owner]["methods"])
                    + [m.encode().decode("unicode_escape").strip(chr(34)) for m in methods]
                )
            )

    out = ["local api = { classes = {}, enums = {}, services = {}, signatures = {}, security = {}, locks = {} }"]

    stats = [
        line.split(chr(9))
        for line in (RBX / "data" / "stats_tree.txt").read_text(encoding="utf-8").splitlines()
        if line
    ]

    out.append("api.stats = {%s}" % ",".join("{%s}" % ",".join(quote(f) for f in row) for row in stats))

    for key, file in (
        ("starting", "starting_services.txt"),
        ("known", "known_names.txt"),
        ("gettable", "services.txt"),
    ):
        out.append(
            "api.%s = {%s}"
            % (key, ",".join(quote(n) for n in (RBX / "data" / file).read_text(encoding="utf-8").split()))
        )

    out += [
        "table.insert(api.known, %s)" % quote(n)
        for n in (RBX / "data" / "known_extra.txt").read_text(encoding="utf-8").splitlines()
        if n
    ]

    out.append("api.access = {}")

    for line in (RBX / "data" / "service_access.tsv").read_text(encoding="utf-8").splitlines():
        name, start, got, index = line.split(chr(9))

        out.append(
            "api.access[%s] = {start=%s,got=%s,index=%s}"
            % (
                quote(name),
                "true" if start == "start" else "false",
                "false" if got == "-" else quote(got),
                quote(index),
            )
        )

    secured = {}

    for line in (RBX / "data" / "property_security.tsv").read_text(encoding="utf-8").splitlines():
        owner, prop, read, write = line.split(chr(9))
        secured.setdefault(owner, []).append("[%s]={read=%s,write=%s}" % (quote(prop), quote(read), quote(write)))

    out += ["api.security[%s] = {%s}" % (quote(k), ",".join(v)) for k, v in secured.items()]

    out += [
        "api.locks[%s] = %s" % tuple(quote(f) for f in line.split(chr(9)))
        for line in (RBX / "data" / "parent_locks.tsv").read_text(encoding="utf-8").splitlines()
    ]

    out += [
        "api.signatures[%s] = (function() return {%s} end)()" % (quote(k), ",".join(v)) for k, v in signatures.items()
    ]

    out += ["api.services[%s] = %s" % (quote(k), quote(v)) for k, v in services.items()]

    for name, info in classes.items():
        props = ",".join(
            "[%s]={kind=%s,default=%s}" % (quote(k), quote(v[0]), quote(v[1])) for k, v in info["props"].items()
        )

        methods = ",".join("[%s]=true" % quote(m) for m in info["methods"])
        events = ",".join("[%s]=true" % quote(e) for e in info["events"])

        typed = ",".join(
            "[%s]={type=%s,enum=%s,write=%s}" % (quote(n), quote(t), quote(e), "true" if w else "false")
            for n, t, e, w in types.get(name, [])
        )

        out.append(
            "api.classes[%s] = (function() return {super=%s,creatable=%s,defaultName=%s,props={%s},types={%s},methods={%s},events={%s}} end)()"
            % (
                quote(name),
                quote(info["super"]),
                quote(info["creatable"]),
                quote(names.get(name, name)),
                props,
                typed,
                methods,
                events,
            )
        )

    for name, items in enums.items():
        out.append("api.enums[%s] = %s" % (quote(name), quote(items)))

    out.append("return api")
    return "\n".join(out)


def tables():
    rows = {}

    for line in (RBX / "data" / "studio_tables.tsv").read_text(encoding="utf-8").splitlines():
        head, *fields = line.split(chr(9))
        rows.setdefault(head, []).append(fields)

    out = ["return {"]

    for head in ("brick", "material", "font"):
        out.append("%s = {%s}," % (head, ",".join("{%s}" % ",".join(quote(f) for f in row) for row in rows[head])))

    out.append("palette = {%s}," % ",".join(rows["palette"][0][0].split()))
    out.append("}")

    return chr(10).join(out)


def fonts():
    out = ["return {"]

    for line in (RBX / "data" / "text_advances.tsv").read_text(encoding="utf-8").splitlines():
        name, height, a, c = line.split(chr(9))
        out.append("[%s] = {height = %s, a = {%s}, c = {%s}}," % (quote(name), height, a, c))

    sized = json.loads((RBX / "data" / "fredoka-sizes.json").read_text(encoding="utf-8"))
    ligatures = sized["ligatures"]

    def cluster(text):
        return ord(text) if len(text) == 1 else 0x110000 + ligatures.index(text)

    kerns = []

    for pairs, joined in zip(sized["kerns"], sized["ligature_kerns"]):
        every = [(a, b, k) for a, b, k in pairs] + [(cluster(a), cluster(b), k) for a, b, k in joined]
        kerns.append(quote(";".join("%d,%d,%d" % entry for entry in every)))

    out.append(
        "fredoka = {first = %d, heights = {%s}, ligatures = {%s}, advances = {%s}, kerns = {%s}},"
        % (
            sized["first"],
            ",".join("%g" % h for h in sized["heights"]),
            ",".join(quote(p) for p in ligatures),
            ",".join("{%s}" % ",".join("%g" % v for v in row) for row in sized["advances"]),
            ",".join(kerns),
        )
    )

    faces = json.loads((RBX / "data" / "text-faces.json").read_text(encoding="utf-8"))

    for kind in ("same", "near"):
        out.append(
            "%s = {%s},"
            % (
                kind,
                ",".join(
                    "[%s] = {%s}" % (quote(family), ",".join("[%s] = %s" % (quote(k), quote(v)) for k, v in by.items()))
                    for family, by in faces[kind].items()
                ),
            )
        )

    out.append("}")
    return chr(10).join(out)


def pose_table(item, out):
    for pose in item.findall("Item[@class='Pose']"):
        props = pose.find("Properties")
        frame = props.find("CoordinateFrame[@name='CFrame']")
        keys = ("X", "Y", "Z", "R00", "R01", "R02", "R10", "R11", "R12", "R20", "R21", "R22")
        cf = ", ".join(repr(float(frame.findtext(k))) for k in keys)

        out.append(
            "[%s] = { cf = { %s }, weight = %r, style = %d }"
            % (
                quote(props.findtext("string[@name='Name']")),
                cf,
                float(props.findtext("float[@name='Weight']", "1")),
                int(props.findtext("token[@name='EasingStyle']", "0")),
            )
        )

        pose_table(pose, out)


def clips(folder):
    lines = ["R.clips = R.clips or {}"]

    for path in sorted(folder.glob("*.rbxmx")):
        sequence = ElementTree.parse(path).getroot().find("Item[@class='KeyframeSequence']")

        if sequence is None or not path.stem.isdigit():
            continue

        frames = []

        for keyframe in sequence.findall("Item[@class='Keyframe']"):
            props = keyframe.find("Properties")
            poses = []
            pose_table(keyframe, poses)
            at = float(props.findtext("float[@name='Time']"))
            name = quote(props.findtext("string[@name='Name']"))
            frames.append((at, "{ time = %r, name = %s, poses = { %s } }" % (at, name, ", ".join(poses))))

        props = sequence.find("Properties")

        lines.append(
            "R.clips[%s] = { loop = %s, priority = %d, keyframes = { %s } }"
            % (
                quote(path.stem),
                props.findtext("bool[@name='Loop']", "false"),
                int(props.findtext("token[@name='Priority']", "2")),
                ", ".join(text for _, text in sorted(frames)),
            )
        )

    return lines


def modules():
    cache = HERE / "_work" / "api.lua"

    newest = max(
        (RBX / "data" / n).stat().st_mtime
        for n in (
            "api.tsv",
            "api_extra.tsv",
            "types.tsv",
            "names.tsv",
            "enums_full.tsv",
            "signatures.tsv",
            "classes.tsv",
            "property_security.tsv",
            "parent_locks.tsv",
            "services.txt",
            "starting_services.txt",
            "known_names.txt",
            "api_extra.tsv",
            "stats_tree.txt",
            "service_access.tsv",
            "known_extra.txt",
        )
    )

    cache.parent.mkdir(exist_ok=True)

    if not cache.exists() or cache.stat().st_mtime < max(newest, Path(__file__).stat().st_mtime):
        write_shared(cache, api_table())

    uni = HERE / "_work" / "unicode_data.lua"

    if not uni.exists() or uni.stat().st_mtime < (RBX / "unicode_data.py").stat().st_mtime:
        write_shared(uni, unicode_data.table())

    studio = HERE / "_work" / "tables.lua"
    table_source = RBX / "data" / "studio_tables.tsv"

    if not studio.exists() or studio.stat().st_mtime < max(
        table_source.stat().st_mtime, Path(__file__).stat().st_mtime
    ):
        write_shared(studio, tables())

    measured = HERE / "_work" / "fonts.lua"

    if not measured.exists() or measured.stat().st_mtime < max(
        (RBX / "data" / "text_advances.tsv").stat().st_mtime,
        (RBX / "data" / "fredoka-sizes.json").stat().st_mtime,
        Path(__file__).stat().st_mtime,
    ):
        write_shared(measured, fonts())

    return {
        name: path
        for name, path in (
            ("fonts", measured),
            ("textsize", RBX / "text.lua"),
            ("tables", studio),
            ("moretypes", RBX / "moretypes.lua"),
            ("unidata", uni),
            ("unicode", RBX / "unicode.lua"),
            ("api", cache),
            ("datatypes", RBX / "datatypes.lua"),
            ("enums", RBX / "enums.lua"),
            ("path2d", RBX / "path2d.lua"),
            ("instances", RBX / "instances.lua"),
            ("behaviour", RBX / "behaviour.lua"),
            ("arguments", RBX / "arguments.lua"),
            ("camera", RBX / "camera.lua"),
            ("joints", RBX / "joints.lua"),
            ("humanoid", RBX / "humanoid.lua"),
            ("input", RBX / "input.lua"),
            ("layout", RBX / "layout.lua"),
            ("physics", RBX / "physics.lua"),
            ("localization", RBX / "localization.lua"),
            ("signatures", RBX / "signatures.lua"),
            ("oracle", RBX / "oracle.lua"),
            ("reflection", RBX / "reflection.lua"),
            ("reflectiondb", RBX / "data" / "reflection_db.lua"),
            ("collections", RBX / "collections.lua"),
            ("members", RBX / "members.lua"),
            ("editable", RBX / "editable.lua"),
            ("editablemesh", RBX / "editablemesh.lua"),
            ("runtime", RBX / "runtime.lua"),
        )
    }


def main():
    parser = argparse.ArgumentParser(description="run a client script in the native emulator")
    parser.add_argument("script", nargs="?", help="raw client .bin bytecode, or a .luau/.lua source")

    parser.add_argument(
        "--chain",
        default=None,
        help="chain json (games/<game>/chains/*.json): entry script, scripts started after it, mounted modules, "
        "server steps and settings; flags given here win over its settings",
    )

    parser.add_argument("--chain-game", default=None, help="game folder the chain's files are in, default the chain's")
    parser.add_argument("--name", default=None, help="script name")
    parser.add_argument("--full-name", default=None, help="chunk name, default Players.<player>.PlayerScripts.<name>")
    parser.add_argument("--player", default="LocalName")
    parser.add_argument("--place", type=int, default=0)
    parser.add_argument("--game", type=int, default=0)
    parser.add_argument("--remotes", default=None)

    parser.add_argument(
        "--tree", default=None, help="dump folder with _index.txt: mount its scripts so require() runs them"
    )

    parser.add_argument("--setup", default=None, help="lua file run before the script, sees R")
    parser.add_argument("--animations", default=None, help="folder of <asset id>.rbxmx clips animation ids load")
    parser.add_argument("--seconds", type=float, default=60, help="virtual seconds of frames after main")
    parser.add_argument("--steps", type=float, default=3e8, help="loop back edge and call budget")
    parser.add_argument("--no-physics", action="store_true", help="nothing falls or moves by itself")
    parser.add_argument("--ground", type=float, default=0.0, help="height of the ground plane physics rests things on")
    parser.add_argument("--timeout", type=float, default=120)
    parser.add_argument("--trace", action=argparse.BooleanOptionalAction, default=False, help="log builtin calls")
    parser.add_argument("--verbose", action="store_true", help="log every instance index")
    parser.add_argument("--quiet", action="store_true", help="no live output, report at the end")
    parser.add_argument("--errors", type=int, default=0, help="log the first N caught errors")

    parser.add_argument(
        "--deferred", action=argparse.BooleanOptionalAction, default=False, help="Workspace.SignalBehavior Deferred"
    )

    parser.add_argument("--rig", default="R15", choices=["R15", "R6"], help="the local character's rig type")

    parser.add_argument(
        "--input",
        default=None,
        help="input timeline (or a file with one): '1 key W; 2 keyup W; 3 click 960 540; 4 press Main.Play; 5 tap E'",
    )

    parser.add_argument(
        "--invent",
        action=argparse.BooleanOptionalAction,
        default=False,
        help="make up missing instances instead of waiting for them",
    )

    parser.add_argument(
        "--executor",
        action="store_true",
        help="run the script with executor globals: loadstring, request, getgenv and files",
    )

    parser.add_argument(
        "--live-network",
        action="store_true",
        help="enable real HTTP calls in executor mode; chain network:true applies this automatically",
    )

    parser.add_argument("--mocks", default=None, help="json file {url pattern: {status, body}} answering requests")
    parser.add_argument("--files", default=None, help="json file {path: content} the executor's files start with")
    parser.add_argument("--hwid", default=None, help="what gethwid() answers")
    parser.add_argument(
        "--headers",
        default=None,
        help="json file {all, HttpGet, request: {name: value}} added over the built in request headers, "
        "capture_headers.py records your executor's",
    )
    parser.add_argument("--executor-name", default=None, help="what identifyexecutor() answers")

    parser.add_argument(
        "--persist-files", action="store_true", help="writefile also saves to --files-dir, and runs start with it"
    )

    parser.add_argument("--files-dir", default=None, help="folder for --persist-files, default <work>/executor_files")

    parser.add_argument(
        "--env", default=None, help="json file of executor settings (chain settings keys), wins over the chain's"
    )

    parser.add_argument(
        "--no-oracle", action="store_true", help="do not take exact datatype results from the cache or studio"
    )

    parser.add_argument(
        "--live", action="store_true", help="serve cache misses to the studio bridge (studio/studio_bridge.luau)"
    )

    parser.add_argument("--out", default=None)

    parser.add_argument(
        "--events", default=None, help="write the run as one JSON object a line (what the dashboard reads)"
    )

    parser.add_argument("--work", default=None, help="folder for the files this run builds, default _work")

    parser.add_argument(
        "--checks",
        action=argparse.BooleanOptionalAction,
        default=False,
        help="log what the script compares (both sides), and the errors it catches itself",
    )

    parser.add_argument(
        "--watch",
        action="append",
        default=[],
        help="a value to point out in --checks, besides GameId, PlaceId and the player's",
    )

    parser.add_argument(
        "--force",
        action="append",
        default=[],
        metavar="SITE=true|false",
        help="make one comparison (a site from --checks) always answer that way",
    )

    parser.add_argument("--head", type=int, default=80)

    parser.add_argument(
        "--profile",
        action=argparse.BooleanOptionalAction,
        default=False,
        help="with --events: count instructions per script function and pc, library calls and buffer.create sizes "
        "(a profile event at the end; slower, like --checks)",
    )

    parser.add_argument(
        "--inspect",
        type=int,
        default=0,
        help="with --events: stop at event number N (as the dashboard numbers them) and write the script's registers, "
        "upvalues and constants there as an inspect event",
    )

    args = parser.parse_args()

    if not HOST.exists():
        raise SystemExit("build the host first: python host/build.py")

    plan = None

    given = {
        parser._option_string_actions[arg.split("=", 1)[0]].dest
        for arg in sys.argv[1:]
        if arg.split("=", 1)[0] in parser._option_string_actions
    }

    for key in ("files", "mocks", "headers"):
        path = getattr(args, key)
        setattr(args, key, json.loads(Path(path).read_text(encoding="utf-8")) if path else {})

    if args.env:
        env = json.loads(Path(args.env).read_text(encoding="utf-8"))

        try:
            chains.check_settings(env)
        except chains.ChainError as e:
            raise SystemExit("env: %s" % e)

        for key, value in env.items():
            key = SETTING_ARGS.get(key, key)

            if key not in given:
                setattr(args, key, value)
                given.add(key)

    if args.chain:
        try:
            plan = chains.load_file(args.chain)
            game = Path(args.chain_game) if args.chain_game else chains.game_of(args.chain)

            for key, value in (plan.get("settings") or {}).items():
                key = SETTING_ARGS.get(key, key)

                if key not in given:
                    setattr(args, key, value)

            entry = plan["entry"]

            if entry.get("env") == "executor":
                args.executor = True

            source = chains.script_file(game, entry["script"], HERE.parent / "scripts")
            args.script = args.script or str(source)
            args.name = args.name or entry.get("name") or chains.stem_name(source)

            if plan.get("tree", True) and not args.tree and (game / "dump" / "_index.txt").is_file():
                args.tree = str(game / "dump")

            if plan.get("tree", True) and not args.remotes and (game / "dump" / "_remotes.txt").is_file():
                args.remotes = str(game / "dump" / "_remotes.txt")

            later = [
                (item, chains.script_file(game, item["script"], HERE.parent / "scripts"))
                for item in plan.get("then") or []
            ]

            extra = chains.mounts(game, plan)
        except chains.ChainError as e:
            raise SystemExit("chain: %s" % e)

    if not args.script:
        parser.error("give a script or --chain")

    path = Path(args.script).resolve()
    name = args.name or path.stem.split("_", 1)[-1]
    full = args.full_name or "Players.%s.PlayerScripts.%s" % (args.player, name)
    work = Path(args.work).resolve() if args.work else HERE / "_work"
    work.mkdir(parents=True, exist_ok=True)
    stem = file_stem(name)
    code = work / (stem + ".luauc")
    code.write_bytes(compiled(path))

    setup = []

    if args.remotes:
        for line in Path(args.remotes).read_text(encoding="utf-8").splitlines():
            kind, _, target = line.partition(" ")

            if target.startswith("ReplicatedStorage."):
                setup.append("R.add(%s, %s)" % (quote(kind), quote(target)))

    location = None
    mounted = tree(args.tree, args.player, work) if args.tree else []
    own = next((e for e in mounted if e[2].resolve() == path), None)

    if mounted and not own:
        raw = path.read_bytes()
        own = next((e for e in mounted if e[2].read_bytes() == raw), None)

    for entry in mounted:
        kind, where, source, built = entry

        if entry is own:
            location = where
        else:
            setup.append("R.module(%s, %s, %s)" % (quote(kind), quote(where), quote(str(built))))

    starts = []

    if plan:
        where = plan["entry"].get("path")
        location = where.replace("LocalName", args.player) if where else location
        full = args.full_name or location or full
        (work / "chain").mkdir(exist_ok=True)
        setup.append(chains.add_lua(plan, args.player))

        for index, (kind, at, source) in enumerate(extra):
            target = work / "chain" / ("%d.luauc" % index)
            target.write_bytes(compiled(source))

            setup.append(
                "R.module(%s, %s, %s)" % (quote(kind), quote(at.replace("LocalName", args.player)), quote(str(target)))
            )

        setup.append(chains.setup_lua(plan, args.player))

        for index, (item, source) in enumerate(later):
            target = work / "chain" / ("then%d.luauc" % index)
            target.write_bytes(compiled(source))

            at = (item.get("path") or "Players.LocalName.PlayerScripts." + chains.stem_name(source)).replace(
                "LocalName", args.player
            )

            starts.append(
                "R.after(%r, function() local e = R.%s(%s, %s) local f, p = host.load(host.read(%s), %s, e) "
                "if not f then host.write('LOAD ERROR ' .. tostring(p)) R.event('main', { status = 'load error', text = tostring(p) }, true) return end "
                "host.write('STARTED ' .. %s) R.run(host.thread(e, f)) end)"
                % (
                    float(item.get("after", 0)),
                    "executorEnv" if item.get("env") == "executor" else "scriptEnv",
                    quote(item.get("class", "LocalScript")),
                    quote(at),
                    quote(str(target)),
                    quote("=" + at),
                    quote(at),
                )
            )

    if args.animations:
        setup.extend(clips(Path(args.animations)))

    if args.setup:
        setup.append("do\n" + Path(args.setup).read_text(encoding="utf-8") + "\nend")

    setup_file = work / (stem + ".setup.lua")
    setup_file.write_text("return function(R)\n" + "\n".join(setup) + "\nend", encoding="utf-8")

    parts = modules()

    runner = [
        "local function module(path, name) local code = host.compile(host.read(path), 1) local f, err = host.load(code, '=' .. name, getfenv()) assert(f, err) return f() end"
    ]

    for key, value in parts.items():
        chunk = (
            key
            if key
            in (
                "runtime",
                "instances",
                "behaviour",
                "camera",
                "arguments",
                "datatypes",
                "moretypes",
                "signatures",
                "enums",
                "oracle",
                "path2d",
                "unicode",
            )
            else "behaviour"
        )

        runner.append("local %s = module(%s, %s)" % (key, quote(str(value)), quote(chunk)))

    runner.append("local setup = module(%s, 'setup')" % quote(str(setup_file)))

    runner.append(
        "local config = { live = %s, trace = %s, verbose = %s, player = %s, placeId = %d, gameId = %d }"
        % (
            "false" if args.quiet else "true",
            "true" if args.trace else "false",
            "true" if args.verbose else "false",
            quote(args.player),
            args.place,
            args.game,
        )
    )

    if args.deferred:
        runner.append("config.deferred = true")

    if args.invent:
        runner.append("config.invent = true")

    runner.append("config.rig = %s" % quote(args.rig))

    if args.executor:
        runner.append("config.executor = true")

    if args.headers:
        tables = (
            "%s = {%s}" % (kind, ", ".join("[%s] = %s" % (quote(k), quote(v)) for k, v in fields.items()))
            for kind, fields in args.headers.items()
        )
        runner.append("config.headers = {%s}" % ", ".join(tables))

    control = secrets.token_hex(16)
    runner.append("config.control = %s" % quote(control))

    for key in ("hwid", "executor_name"):
        if getattr(args, key):
            runner.append("config.%s = %s" % (key, quote(getattr(args, key))))

    saved = None
    seeds = {}

    if args.persist_files:
        saved = executor.Folder(args.files_dir or work / "executor_files")
        seeds = {name: found.read_bytes() for name, found in saved.paths()}
        runner.append("config.persist = true")

    seeds.update({name.replace("\\", "/").lower(): text.encode("utf-8") for name, text in args.files.items()})

    if seeds:
        (work / "seed").mkdir(exist_ok=True)
        runner.append("config.files = {}")

        for index, (name, content) in enumerate(seeds.items()):
            target = work / "seed" / str(index)
            target.write_bytes(content)
            runner.append("config.files[%s] = %s" % (quote(name), quote(str(target))))

    network = executor.Network(args.mocks, args.live_network)
    request_mark = b"@@H %s " % control.encode()
    file_mark = b"@@F %s " % control.encode()

    if args.no_physics:
        runner.append("config.physics = false")

    runner.append("config.ground = %r" % args.ground)

    if not args.no_oracle:
        runner.append("config.oracle = true")

    watch = bool(args.checks or args.force)
    nonce = secrets.token_hex(16) if args.events or watch else None

    if nonce:
        runner.append("config.events = %s" % quote(nonce))

        if args.inspect > 0:
            runner.append("config.inspect = %d" % args.inspect)

    runner += [
        "local R = runtime(config, datatypes, instances, enums, path2d, api, signatures, unicode(unidata), oracle, function(D) moretypes(D, tables) end, behaviour, arguments, camera, joints, function(D, I, a, r) textsize(D, I, a, r, fonts) end, localization, humanoid, input, layout, physics, reflection, reflectiondb, collections, members, editable, editablemesh)",
        "setup(R)",
        "R.input.timeline(%s)"
        % quote(
            Path(args.input).read_text(encoding="utf-8")
            if args.input and Path(args.input).is_file()
            else (args.input or "")
        ),
        "local env = R.env(%s, %s)" % (quote(name), quote(location) if location else "nil"),
        "local main, problem = host.load(host.read(%s), %s, env)" % (quote(str(code)), quote("=" + full)),
        "if not main then host.write('LOAD ERROR ' .. tostring(problem)) R.event('main', { status = 'load error', text = tostring(problem) }, true) return end",
        "host.limit(%d, %f)" % (int(args.steps), args.timeout),
        "host.errors(%d)" % args.errors,
        (
            "host.watch(%s, {%s}, {%s}) host.catches()"
            % (
                quote("\x1e" + nonce),
                ", ".join(watched_values(args)),
                ", ".join("[%s] = %s" % (quote(site), result) for site, result in forces(args)),
            )
            if watch
            else ""
        ),
        ("host.profile(%s)" % quote("\x1e" + nonce)) if args.profile and nonce else "",
        "local co = host.thread(env, main)",
        "local ok, err, trace = host.resume(co)",
        "if not ok then host.write('MAIN ERROR ' .. tostring(err)) host.write(tostring(trace)) R.event('main', { status = 'error', text = tostring(err), trace = tostring(trace) }, true) else local status = coroutine.status(co) == 'dead' and 'returned' or 'yielded' host.write('MAIN ' .. status:upper() .. ' after ' .. host.steps() .. ' steps') R.event('main', { status = status, steps = host.steps() }, true) end",
        *starts,
        "R.frames(%f)" % args.seconds,
        "R.report()",
        "host.watchreport()" if watch else "",
        "host.profilereport()" if args.profile and nonce else "",
    ]

    runner_file = work / (stem + ".runner.luau")
    runner_file.write_text("\n".join(runner), encoding="utf-8")

    out = Path(args.out) if args.out else work / (stem + ".out.txt")
    started = time.time()
    oracle = bridge.Oracle()

    if args.live:
        oracle.serve()

    mark = b"\x1e" + nonce.encode() if nonce else None
    events = open(args.events, "wb") if args.events else None
    seen_checks = {}

    with open(out, "wb") as sink:
        child = subprocess.Popen(
            [str(HOST), str(runner_file)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT
        )

        watchdog = threading.Timer(args.timeout + 30 + (600 if args.live else 0), child.kill)
        watchdog.start()

        for line in iter(child.stdout.readline, b""):
            if line.startswith(b"@@Q "):
                answer = oracle.ask(line[4:].decode("utf-8", "replace").rstrip())

                try:
                    child.stdin.write(answer.encode() + bytes([10]))
                    child.stdin.flush()
                except OSError:
                    break
            elif line.startswith(request_mark):
                status, body, source, headers = network.answer(line[len(request_mark) :].decode("utf-8", "replace").rstrip())

                try:
                    listed = "".join("%s: %s\n" % pair for pair in headers.items()).encode("utf-8", "replace")
                    child.stdin.write(("%d %d %s %d\n" % (status, len(body), source, len(listed))).encode() + body + listed)
                    child.stdin.flush()
                except OSError:
                    break
            elif line.startswith(file_mark):
                name, _, content = line[len(file_mark) :].decode("ascii", "replace").strip().partition(" ")

                if saved:
                    saved.write(bytes.fromhex(name).decode("utf-8", "replace"), bytes.fromhex(content))
            elif mark and line.startswith(mark):
                if events:
                    events.write(line[len(mark) :])
                    events.flush()
                else:
                    text = readable(line[len(mark) :], seen_checks)

                    if text:
                        sink.write(text.encode("utf-8", "replace") + b"\n")
            else:
                sink.write(line)

        result = child.wait()
        watchdog.cancel()

    oracle.close()

    if events:
        events.write(
            (
                json.dumps(
                    {
                        "k": "exit",
                        "code": result,
                        "seconds": round(time.time() - started, 2),
                        "oracle": [oracle.answered, oracle.asked],
                    }
                )
                + "\n"
            ).encode()
        )

        events.close()

    status = {0: "finished", 3: "budget"}.get(result, "exit %d" % result)

    if oracle.asked:
        status += " oracle %d/%d exact" % (oracle.answered, oracle.asked)

    lines = out.read_text(encoding="utf-8", errors="replace").splitlines()
    print(status, "%.1fs" % (time.time() - started), out, len(lines), "lines")
    print("\n".join(lines[: args.head]).encode("ascii", "replace").decode())


if __name__ == "__main__":
    main()