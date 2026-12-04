import argparse
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
TOOLS = HERE.parent / "tools"
sys.path.insert(0, str(TOOLS / "bytecode"))
import lbc4

sys.path[:0] = [str(Path(__file__).resolve().parent.parent / name) for name in (".",)]
import transpile

LUAU = TOOLS / "luau" / "luau.exe"


def lua_bytes(data):
    parts = []

    for i in range(0, len(data), 4000):
        parts.append('"' + "".join("\\%d" % b for b in data[i : i + 4000]) + '"')

    return "table.concat({\n" + ",\n".join(parts) + "\n})"


def source_parts(path, name):
    source = path.read_text(encoding="utf-8", errors="replace")

    return [
        "local env = Mock.env(%r)" % name,
        "local chunk = function(...)\n" + source + "\nend",
        "setfenv(chunk, env)",
        "local function main() chunk() Mock.emit('MAIN RETURNED') end",
    ]


def native_parts(path, name, args):
    data = path.read_bytes()

    if path.suffix == ".luau":
        data = subprocess.run(
            [str(LUAU.with_name("luau-compile.exe")), "--binary", "-O1", str(path)], capture_output=True, check=True
        ).stdout

        transpile.INVERSE = 1

    code, count, unknown = transpile.transpile(data, args.limit, args.trace)

    if unknown:
        print("unknown ops", sorted(unknown))

    return [
        " ".join(["local build = (function()", code, "return build", "end)()"]),
        "local env = Mock.env(%r)" % name,
        "local function main() build(env, Mock.internal)() Mock.emit('MAIN RETURNED') end",
    ]


def bytecode_parts(path, name, args):
    data, strs, protos, entry, fails, pos = lbc4.parse(str(path))

    meta = "\n".join(
        ["%d %d" % (len(protos), entry)]
        + ["%d %d %d %d" % (p["start"], p["end"], p.get("Nb", 6), p.get("K", 2)) for p in protos]
    )

    return [
        "local LVM = (function()\n" + (HERE / "legacy" / "lvm.lua").read_text(encoding="utf-8") + "\nend)()",
        "local blobs = { bin = " + lua_bytes(data) + ", meta = " + lua_bytes(meta.encode()) + " }",
        "LVM.readfile = function(k) return blobs[k] end",
        "LVM.yieldEvery = math.huge",
        "LVM.chunk = %r" % name,
        "LVM.limit = %d" % args.limit,
        "if %s then LVM.ring = { i = 0 } end" % ("true" if args.ring else "false"),
        "local vm = LVM.load('bin', 'meta')",
        "local env = Mock.env(%r)" % name,
        "local function main() LVM.closureOf(vm, vm.main, env)() Mock.emit('MAIN RETURNED') end",
    ]


def main():
    parser = argparse.ArgumentParser()

    parser.add_argument(
        "script",
        help="raw .bin bytecode (translated to native luau) or .lua source, or a .luau source compiled so the shims apply",
    )

    parser.add_argument("--seconds", type=float, default=60)
    parser.add_argument("--name", default=None)
    parser.add_argument("--remotes", default=None)
    parser.add_argument("--setup", default=None, help="lua file run before the script, sees Mock")
    parser.add_argument("--out", default=None)
    parser.add_argument("--timeout", type=float, default=100)
    parser.add_argument("--ring", action="store_true")
    parser.add_argument("--limit", type=int, default=50000000, help="backward jump budget")

    parser.add_argument(
        "--trace", action="store_true", help="log builtin calls the script makes, without replacing the builtins"
    )

    parser.add_argument("--interp", action="store_true", help="slow interpreter, for checking the translator")
    args = parser.parse_args()

    path = Path(args.script).resolve()
    name = args.name or path.stem.split("_", 1)[-1]

    setup = []

    if args.remotes:
        for line in Path(args.remotes).read_text(encoding="utf-8").splitlines():
            kind, _, full = line.partition(" ")

            if full.startswith("ReplicatedStorage."):
                setup.append('Mock.add("%s", "%s")' % (kind, full))

    if args.setup:
        setup.append("do\n" + Path(args.setup).read_text(encoding="utf-8") + "\nend")

    if path.suffix == ".lua":
        body = source_parts(path, name)
    elif args.interp:
        body = bytecode_parts(path, name, args)
    else:
        body = native_parts(path, name, args)

    head = []

    if body[0].startswith("local build = "):
        head = [body.pop(0)]

    script = "\n".join(
        [
            *head,
            "local Mock = (function()\n" + (HERE / "legacy" / "mock.lua").read_text(encoding="utf-8") + "\nend)()",
            *(["Mock.live = true"] if args.trace else []),
            *setup,
            *body,
            "main()",
            "local ok, err = true",
            "if not ok then print(err) end",
            "local ran, problem = pcall(Mock.run, %f)" % args.seconds,
            "if not ran then print('RUN ERROR', problem) end",
            "Mock.report()",
        ]
    )

    work = HERE / "_work"
    work.mkdir(exist_ok=True)
    combined = work / ("Players.LocalName.PlayerScripts." + name + ".luau")
    combined.write_text(script, encoding="utf-8")
    out = Path(args.out) if args.out else work / (name + ".txt")
    started = time.time()

    with open(out, "wb") as sink:
        try:
            subprocess.run(
                [str(LUAU), "-O2", "--codegen", combined.name],
                stdout=sink,
                stderr=subprocess.STDOUT,
                timeout=args.timeout,
                cwd=str(work),
            )

            status = "finished"
        except subprocess.TimeoutExpired:
            status = "TIMEOUT"

    lines = out.read_text(encoding="utf-8", errors="replace").splitlines()
    print(status, "%.1fs" % (time.time() - started), out, len(lines), "lines")
    print("\n".join(lines[:60]))


if __name__ == "__main__":
    main()