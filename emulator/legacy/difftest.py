import re
import subprocess
import sys
from pathlib import Path

sys.path[:0] = [str(Path(__file__).resolve().parent.parent / name) for name in (".",)]
import transpile

HERE = Path(__file__).resolve().parent.parent
LUAU = HERE.parent / "tools" / "luau"


def run(path):
    return subprocess.run(
        [str(LUAU / "luau.exe"), path.name], capture_output=True, text=True, cwd=str(path.parent), timeout=60
    ).stdout.splitlines()


def check(source, level):
    work = HERE / "_work"
    work.mkdir(exist_ok=True)

    data = subprocess.run(
        [str(LUAU / "luau-compile.exe"), "--binary", "-O%d" % level, str(source)], capture_output=True
    ).stdout

    transpile.INVERSE = 1
    code, count, unknown = transpile.transpile(data)
    translated = work / ("diff_" + source.stem + ".luau")

    translated.write_text(
        "local build = (function() " + code + " return build end)() build(getfenv())()", encoding="utf-8"
    )

    plain = work / ("plain_" + source.stem + ".luau")
    plain.write_text(source.read_text(encoding="utf-8"), encoding="utf-8")
    want, got = [[re.sub("(table|function|thread): [0-9a-fx]+", r"", l) for l in run(f)] for f in (plain, translated)]
    bad = [(i, a, b) for i, (a, b) in enumerate(zip(want, got)) if a != b]
    same = want == got

    print(
        "-O%d %s: %s (%d protos, unknown %s)"
        % (level, source.name, "OK" if same else "DIFF %d vs %d lines" % (len(want), len(got)), count, sorted(unknown))
    )

    for i, a, b in bad[:8]:
        print("  line", i + 1, "luau:", a, "| translated:", b)

    if not same and len(want) != len(got):
        print("  luau tail", want[len(got) :][:3], "translated tail", got[-3:])

    return same


if __name__ == "__main__":
    files = [Path(a).resolve() for a in sys.argv[1:]] or sorted((HERE / "tests" / "fidelity").glob("*.luau"))
    sys.exit(0 if all([check(f, level) for f in files for level in (0, 1, 2)]) else 1)