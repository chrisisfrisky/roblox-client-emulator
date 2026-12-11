import argparse
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
WORK = HERE / "_work"
LOCAL = HERE / "_local"
GAMES = HERE.parent / "games"
sys.path.insert(0, str(LOCAL))

try:
    from progress import record
except ImportError:

    def record(**values):
        pass


def numbers(pattern, text, *keys):
    found = re.findall(pattern, text)

    if found:
        record(**{k: int(v) for k, v in zip(keys, found[-1]) if k})


def python(*args, timeout=900):
    done = subprocess.run([sys.executable, *args], cwd=HERE, capture_output=True, timeout=timeout)
    return done.stdout.decode("utf-8", "replace") + done.stderr.decode("utf-8", "replace")


def fresh(name):
    (WORK / name).unlink(missing_ok=True)
    return "_work/" + name


def read(name):
    path = WORK / name
    return path.read_text(encoding="utf-8", errors="replace") if path.is_file() else ""


def last(pattern, text, fallback="FAILED"):
    found = re.findall(pattern, text)
    return found[-1] if found else fallback + ": " + text.strip().splitlines()[-1][:160] if text.strip() else fallback


def tracing():

    base = [
        "run.py",
        "tests/unit/checks.luau",
        "--game",
        "999000111",
        "--place",
        "777000222",
        "--checks",
        "--seconds",
        "1",
        "--head",
        "0",
        "--out",
        "_work/checks.out",
    ]

    fresh("checks.out")
    python(*base)
    text = read("checks.out")

    wanted = [
        "999000111 == 182381238 -> false",
        "777000222 lookup nil -> false",
        "111111111 passed to find",
        '"LocalName" == "Builderman" -> false',
        "100000 < 777000222 -> true",
        "caught on purpose",
        "999000111 == 1 -> false",
        "999000111 == 42 -> false",
    ]

    found = sum(w in text for w in wanted)
    fresh("checks.out")
    python(*base, "--force", "Players.LocalName.PlayerScripts.checks|3|3=true")
    forced = "print: right game" in read("checks.out")
    print("tracing    %d/%d comparisons, forcing %s" % (found, len(wanted), "ok" if forced else "FAILED"))


def extras(scripts):

    for script in scripts:
        print(python(str(script)).rstrip())


def main():
    parser = argparse.ArgumentParser(description="every fidelity check in one go")
    parser.add_argument("--corpus", action="store_true")
    parser.add_argument("--protected", action="store_true", help="run games/*/bench/*_bench.py")
    parser.add_argument("--no-local", action="store_true", help="skip the checks in _local/")
    args = parser.parse_args()

    python("run.py", "tests/fidelity/errors.luau", "--out", fresh("errors.out"), "--head", "0")
    out = python("checks/conformance.py", "rbx/data/studio_errors_client.txt", "_work/errors.out")
    print("errors    ", last(r"\d+ checks, \d+ differ", out))
    found = re.findall(r"(\d+) checks, (\d+) differ", out)

    if found:
        record(errors=int(found[-1][0]) - int(found[-1][1]), errors_total=int(found[-1][0]))

    python("run.py", "tests/fidelity/values.luau", "--out", fresh("values.out"), "--head", "0")
    text = read("values.out")
    (WORK / "values.stripped").write_text(re.sub(r"(?m)^print: ", "", text), encoding="utf-8")
    out = python("checks/values_diff.py", "rbx/data/studio_values.txt", "_work/values.stripped")
    print("values    ", last(r"\d+ checks, \d+ not bit identical", out))
    found = re.findall(r"(\d+) checks, (\d+) not bit identical", out)

    if found:
        record(values=int(found[-1][0]) - int(found[-1][1]), values_total=int(found[-1][0]))

    out = python("checks/parity.py", "compare")
    print("behaviour ", last(r"total \d+/\d+ cases identical", out))
    numbers(r"total (\d+)/(\d+) cases identical", out, "behaviour", "behaviour_total")

    if not args.no_local:
        extras(sorted(LOCAL.glob("check_*.py")))

    tracing()

    if args.corpus:
        out = python("checks/corpus.py")
        clean = re.search(r"(\d+) clean", out)
        waiting = re.search(r"(\d+) waiting", out)

        print(
            "corpus     %s clean, %s waiting" % (clean.group(1) if clean else "?", waiting.group(1) if waiting else "0")
        )

        record(corpus=int(clean.group(1)) if clean else None)

    if args.protected:
        extras(sorted(GAMES.glob("*/bench/*_bench.py")))


if __name__ == "__main__":
    main()