import argparse
import json
import re
import subprocess
import sys
import time
from pathlib import Path
from xml.sax.saxutils import escape

EMULATOR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(EMULATOR))
import transpile

LOGS = Path.home() / "AppData" / "Local" / "Roblox" / "logs"
NOISE = "bxor band bor rshift lshift lrotate rrotate byte char concat readu8 readu16 readu32 writeu32 readstring"

PRINT = (
    "local __p = print local print = function(...) local t = {...} for i = 1, select('#', ...) do t[i] = tostring(t[i]) end "
    "__p('@@%s ' .. table.concat(t, ' ')) end "
)

NAME = re.compile(r"[^A-Za-z0-9_]")


def traced(raw, tag):
    code, _, unknown = transpile.transpile(raw, 400000000, True)

    if unknown:
        raise SystemExit("opcodes the translator does not know: %s" % sorted(unknown))

    code, changed = re.subn(r"local EARLY, TRACECAP = \d+, \d+", "local EARLY, TRACECAP = 1000000000, 30000", code)
    anchor = 'name = name:match("[^.]+$") or name'

    if changed != 1 or anchor not in code:
        raise SystemExit("the translator's trace prelude changed, compare.py needs updating")

    code = code.replace(anchor, anchor + " if NOISE[name] then return f(...) end")

    noise = "local NOISE = {} for _, n in ipairs({%s}) do NOISE[n] = true end " % ",".join(
        "'%s'" % n for n in NOISE.split()
    )

    return PRINT % tag + noise + code + " return build(getfenv(), {__shims = {}, __names = {}})()"


def item(kind, name, source=None):
    properties = '<string name="Name">%s</string>' % name

    if source is not None:
        properties += '<ProtectedString name="Source">%s</ProtectedString>' % escape(source)

    return '<Item class="%s"><Properties>%s</Properties>' % (kind, properties)


def driver(tag, name):
    return (
        "local m = game:GetService('ReplicatedStorage'):WaitForChild('%s') "
        "print('@@%s BEGIN') local ok, e = pcall(require, m) "
        "print('@@%s END ' .. tostring(ok) .. ' ' .. (ok and typeof(e) or tostring(e)))"
    ) % (name, tag, tag)


def build(script, folder, name):
    raw = Path(script).read_bytes()
    name = NAME.sub("_", name)[:40] or "Script"
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    tag = "C%x" % int(time.time() * 1000)
    source = traced(raw, tag)
    source.encode("ascii")
    run = "repeat task.wait(0.5) until game:GetService('ReplicatedStorage'):GetAttribute('Run') " + driver(tag, name)

    place = (
        '<roblox version="4">'
        + item("ReplicatedStorage", "ReplicatedStorage")
        + item("ModuleScript", name, source)
        + "</Item></Item>"
        + item("StarterPlayer", "StarterPlayer")
        + item("StarterPlayerScripts", "StarterPlayerScripts")
        + item("LocalScript", "CompareDriver", run)
        + "</Item></Item></Item></roblox>"
    )

    (folder / "compare.rbxlx").write_text(place, encoding="ascii", newline="\n")

    (folder / "module.luau").write_text(source, encoding="ascii")

    compiler = next((EMULATOR.parent / "tools").rglob("luau-compile.exe"), None) or next(
        EMULATOR.rglob("luau-compile.exe")
    )

    done = subprocess.run([str(compiler), "--binary", "-O1", str(folder / "module.luau")], capture_output=True)

    if done.returncode:
        raise SystemExit(done.stderr.decode("utf-8", "replace")[:2000])

    compiled = (folder / "module.luauc").resolve()
    compiled.write_bytes(done.stdout)
    setup = folder / "setup.lua"

    setup.write_text(
        'R.module("ModuleScript", "ReplicatedStorage.%s", "%s")\n' % (name, compiled.as_posix()), encoding="utf-8"
    )

    main = folder / "driver.luau"
    main.write_text(driver(tag, name), encoding="ascii")
    command = [sys.executable, str(EMULATOR / "run.py"), str(main.resolve()), "--setup", str(setup.resolve())]
    command += ["--seconds", "3", "--timeout", "400", "--work", str((folder / "work").resolve())]
    command += ["--out", str((folder / "emulator.txt").resolve())]
    subprocess.run(command, cwd=EMULATOR, capture_output=True, timeout=500)
    (folder / "build.json").write_text(json.dumps({"tag": tag, "name": name}), "utf-8")

    return folder / "compare.rbxlx"


def calls(text, tag):
    return re.findall(r"@@%s (call .*)" % tag, text)


def normal(line):
    line = re.sub(r"^(call \S+) \d+", r"\1", line.rstrip())
    line = re.sub(r"\((?:compare\.rbxlx|Place),", "(DataModel,", line)

    return re.sub(r'Players\.\w+\.[^"]*"?', "Players.<...>", line)


def compare(studio, ours, context=6):
    for at, (a, b) in enumerate(zip(studio, ours)):
        if normal(a) != normal(b):
            start = max(0, at - context)
            return {"at": at, "before": ours[start:at], "studio": studio[at : at + 5], "emulator": ours[at : at + 5]}

    at = min(len(studio), len(ours))

    if len(studio) != len(ours):
        start = max(0, at - context)
        return {"at": at, "before": ours[start:at], "studio": studio[at : at + 5], "emulator": ours[at : at + 5]}

    return {"at": None}


def diff(folder):
    folder = Path(folder)
    tag = json.loads((folder / "build.json").read_text("utf-8"))["tag"]
    ours = (folder / "emulator.txt").read_text("utf-8", "replace")
    studio = None

    for log in sorted(LOGS.glob("*Studio*.log"), key=lambda p: p.stat().st_mtime, reverse=True)[:8]:
        text = log.read_text("utf-8", "replace")

        if "@@%s BEGIN" % tag in text:
            studio = text
            break

    if studio is None:
        return {"waiting": True}

    def end(text):
        found = re.search(r"@@%s END (.*?)(?:\"\)?)?$" % tag, text, re.M)
        return found.group(1)[:300] if found else None

    left, right = calls(studio, tag), calls(ours, tag)
    result = compare(left, right)
    result.update(counts=[len(left), len(right)], ends=[end(studio), end(ours)])

    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("build", "diff"))
    parser.add_argument("paths", nargs="+")
    parser.add_argument("--name", default="Script")
    args = parser.parse_args()

    if args.action == "build":
        print(build(args.paths[0], args.paths[1], args.name))
    else:
        print(json.dumps(diff(args.paths[0]), indent=1))


if __name__ == "__main__":
    main()