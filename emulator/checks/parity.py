import argparse
import re
import subprocess
import sys
from pathlib import Path

sys.path[:0] = [str(Path(__file__).resolve().parent.parent / name) for name in ("studio",)]
import probe_place
import studio_log

HERE = Path(__file__).resolve().parent.parent
TESTS = HERE / "tests" / "parity"
REF = HERE / "rbx" / "data" / "parity"
DEFERRED = HERE / "rbx" / "data" / "parity_deferred"
WORK = HERE / "_work" / "parity"


def suites(only):
    return [p for p in sorted(TESTS.glob("*.luau")) if not p.name.startswith("_") and (not only or p.stem in only)]


def source(path):
    return (TESTS / "_lib.luau").read_text(encoding="utf-8") + "\n" + path.read_text(encoding="utf-8")


def build(only, deferred=False):
    WORK.mkdir(parents=True, exist_ok=True)
    body = ["task.wait(3)", (TESTS / "_lib.luau").read_text(encoding="utf-8")]

    for path in suites(only):
        body.extend(
            [
                'print("@@BEGIN %s")' % path.stem,
                ";(function()",
                path.read_text(encoding="utf-8"),
                "end)()",
                "task.wait(0.5)",
                'print("@@END %s")' % path.stem,
            ]
        )

    text = chr(10).join(body)
    (WORK / "all.place.luau").write_text(text, encoding="utf-8")

    item = (
        '<Item class="LocalScript"><Properties><string name="Name">EmuProbe</string><ProtectedString name="Source">%s</ProtectedString></Properties></Item>'
        % probe_place.escape(text)
    )

    player = (
        '<Item class="StarterPlayer"><Properties><string name="Name">StarterPlayer</string></Properties><Item class="StarterPlayerScripts"><Properties><string name="Name">StarterPlayerScripts</string></Properties>%s</Item></Item>'
        % item
    )

    place = WORK / ("parity_deferred.rbxlx" if deferred else "parity.rbxlx")

    world = (
        '<Item class="Workspace"><Properties><string name="Name">Workspace</string><token name="SignalBehavior2">%d</token></Properties></Item>'
        % (2 if deferred else 1)
    )

    place.write_text('<roblox version="4">%s%s</roblox>' % (world, player), encoding="utf-8", newline=chr(10))
    print(place)


def capture(only):
    REF.mkdir(parents=True, exist_ok=True)

    for path in suites(only):
        lines = studio_log.block(path.stem)
        (REF / (path.stem + ".txt")).write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
        print(path.stem, len(lines), "cases captured")


def emulate(path):
    WORK.mkdir(parents=True, exist_ok=True)
    script = WORK / (path.stem + ".luau")
    script.write_text(source(path), encoding="utf-8")
    out = WORK / (path.stem + ".out.txt")
    extra = ["--live"] if emulate.live else []
    out.unlink(missing_ok=True)

    done = subprocess.run(
        [
            sys.executable,
            str(HERE / "run.py"),
            str(script),
            "--name",
            "EmuProbe",
            "--seconds",
            "30",
            "--head",
            "0",
            "--out",
            str(out),
        ]
        + extra,
        cwd=HERE,
        capture_output=True,
    )

    if not out.is_file():
        said = (done.stderr or done.stdout).decode("utf-8", "replace").strip().splitlines()
        print("%s did not run: %s" % (path.stem, said[-1][:300] if said else "no output"))
        return []

    text = out.read_text(encoding="utf-8", errors="replace")
    return [m.group(1) for m in re.finditer(r"^print: @@T (.*)$", text, re.M)]


def named(lines):
    return {line.split(" | ", 1)[0]: line.split(" | ", 1)[-1] for line in lines}


def compare(only, show):
    total = good = 0

    for path in suites(only):
        ref = REF / (path.stem + ".txt")

        if not ref.exists():
            print(path.stem, "has no studio capture")
            continue

        want = named(ref.read_text(encoding="utf-8").splitlines())
        got = named(emulate(path))
        bad = []

        for name, value in want.items():
            if got.get(name) != value:
                bad.append(name)

        total += len(want)
        good += len(want) - len(bad)
        print("%-10s %d/%d" % (path.stem, len(want) - len(bad), len(want)), " ".join(bad))

        if show:
            for name in bad:
                a, b = want[name].split(" ; "), got.get(name, "<missing>").split(" ; ")
                shown = 0

                for i in range(max(len(a), len(b))):
                    x = a[i] if i < len(a) else "<none>"
                    y = b[i] if i < len(b) else "<none>"

                    if x != y:
                        print("  %s #%d\n    studio: %s\n    emu:    %s" % (name, i, x[:show], y[:show]))
                        shown += 1

                        if shown == 6:
                            break

    print("total %d/%d cases identical" % (good, total))


emulate.live = False


def main():
    parser = argparse.ArgumentParser(description="behaviour parity between a real studio client and the emulator")
    parser.add_argument("command", choices=("place", "capture", "compare"))
    parser.add_argument("suites", nargs="*")
    parser.add_argument("--show", type=int, nargs="?", const=240, default=0)
    parser.add_argument("--live", action="store_true")
    parser.add_argument("--deferred", action="store_true", help="the SignalBehavior Deferred place and reference")
    args = parser.parse_args()
    global REF

    if args.deferred:
        REF = DEFERRED

    emulate.live = args.live

    if args.command == "place":
        build(args.suites, args.deferred)
    elif args.command == "capture":
        capture(args.suites)
    else:
        compare(args.suites, args.show)


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="ascii", errors="replace")
    main()