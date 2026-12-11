import argparse
import collections
import re
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
WORK = HERE / "_work" / "corpus"
GAMES = HERE.parent / "games"


def one(item, extra=()):
    index, path = item
    name = "s%d" % index
    copy = WORK / ("%d_%s.bin" % (index, name))
    copy.write_bytes(path.read_bytes())
    out = WORK / (name + ".out.txt")

    if out.exists():
        out.unlink()

    try:
        done = subprocess.run(
            [
                sys.executable,
                str(HERE / "run.py"),
                str(copy),
                "--name",
                name,
                "--seconds",
                "3",
                "--timeout",
                "20",
                "--steps",
                "3e7",
                "--head",
                "0",
                "--out",
                str(out),
                "--work",
                str(WORK / name),
                *extra,
            ],
            cwd=HERE,
            capture_output=True,
            timeout=90,
        )
    except subprocess.TimeoutExpired:
        return "timeout", path.name

    if done.returncode:
        return "runner: " + done.stderr.decode("utf-8", "replace").strip()[-120:], path.name

    text = out.read_text(encoding="utf-8", errors="replace")
    found = re.search(r"^(?:MAIN ERROR|LOAD ERROR|\+ THREAD ERROR)\s+(.*)$", text, re.M)

    if found:
        return found.group(1), path.name

    if "=== STOPPED" in text:
        return "stopped: step budget", path.name

    if re.search(r"^MAIN YIELDED", text, re.M) and "WaitForChild" in text:
        return "waiting for a game object that is not there", path.name

    return "clean", path.name


def main():
    parser = argparse.ArgumentParser(description="run a spread of dumped client bytecode and group how each ends")
    parser.add_argument("folders", nargs="*", help="dump folders (default: every games/*/dump)")
    parser.add_argument("--count", type=int, default=80)
    parser.add_argument("--jobs", type=int, default=8)
    parser.add_argument("--tree", action="store_true", help="mount the dump folder so modules run")

    parser.add_argument(
        "--invent", action="store_true", help="make up missing instances, shows bugs hidden behind them"
    )

    args = parser.parse_args()
    folders = [Path(f) for f in args.folders] or sorted(GAMES.glob("*/dump"))
    files = sorted(path for folder in folders for path in folder.rglob("*.bin"))

    if not files:
        sys.exit("no dumped scripts found")

    picked = files[:: max(1, len(files) // args.count)]
    shutil.rmtree(WORK, ignore_errors=True)
    WORK.mkdir(parents=True)
    sys.path.insert(0, str(HERE))
    import run

    run.modules()

    with ThreadPoolExecutor(args.jobs) as pool:
        extra = ("--invent",) if args.invent else ()

        if args.tree:
            extra += ("--tree", str(folders[0]))

        results = list(pool.map(lambda item: one(item, extra), enumerate(picked)))

    kinds = collections.Counter(re.sub(r"\S*?:\d+: ", "", r) for r, _ in results)
    print(len(files), "files,", len(picked), "run")

    for index, (result, path) in enumerate(results):
        if result != "clean":
            print(
                "  s%d %s | %s"
                % (index, path[:40], re.sub(r"\S*?:\d+: ", "", result)[:90].encode("ascii", "replace").decode())
            )

    for kind, count in kinds.most_common(25):
        print(count, kind[:150].encode("ascii", "replace").decode())


if __name__ == "__main__":
    main()