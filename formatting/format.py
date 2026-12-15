import shutil
import subprocess
import sys
import sysconfig
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SKIP = {"_work", "__pycache__", "build", "data"}
CODE = {".lua", ".luau", ".py", ".cpp", ".h"}


def files(folder, *patterns):
    found = []

    for pattern in patterns:
        for path in (ROOT / folder).rglob(pattern):
            if not SKIP.intersection(path.relative_to(ROOT).parts):
                found.append(str(path))

    return sorted(found)


def tool(name, local=None):
    found = shutil.which(name)

    if found:
        return found

    candidates = [ROOT / local] if local else []

    for scheme in ("nt_user", "nt"):
        try:
            candidates.append(Path(sysconfig.get_path("scripts", scheme)) / (name + ".exe"))
        except KeyError:
            pass

    return next((str(path) for path in candidates if path.exists()), None)


def run(label, command, paths):
    if not command[0]:
        print("skipped %s: not installed" % label)
        return

    if paths:
        subprocess.run(command + paths, cwd=ROOT, check=False)
        print("%-12s %d files" % (label, len(paths)))


def main():
    if "--strip-comments" in sys.argv:
        strip = [sys.executable, str(ROOT / "formatting" / "strip_comments.py")]
        subprocess.run(strip + ["lua"] + files("emulator", "*.lua", "*.luau"), cwd=ROOT, check=True)
        subprocess.run(strip + ["py"] + files("emulator", "*.py") + files("dashboard", "*.py"), cwd=ROOT, check=True)
        subprocess.run(strip + ["cpp"] + files("emulator/host", "*.cpp", "*.h"), cwd=ROOT, check=True)

    stylua = tool("stylua", "tools/format/stylua.exe")
    run("stylua", [stylua, "--config-path", str(ROOT / "stylua.toml")], files("emulator", "*.lua", "*.luau"))

    run(
        "black",
        [sys.executable, "-m", "black", "-q", "-l", "120"],
        files("emulator", "*.py") + files("dashboard", "*.py") + files("formatting", "*.py"),
    )

    run("clang-format", [tool("clang-format"), "-i"], files("emulator/host", "*.cpp", "*.h"))

    prettier = [tool("prettier")] if tool("prettier") else [tool("npx"), "--yes", "prettier"]

    run(
        "prettier",
        prettier + ["--tab-width", "4", "--print-width", "120", "--write"],
        files("dashboard/static", "*.js", "*.css", "*.html"),
    )

    spaced = files("emulator", "*.lua", "*.luau", "*.py") + files("dashboard", "*.py") + files("formatting", "*.py")
    spaced += files("emulator/host", "*.cpp", "*.h") + files("dashboard/static", "*.js")
    subprocess.run([sys.executable, str(ROOT / "formatting" / "spacing.py")] + spaced, cwd=ROOT, check=False)

    code = [path for path in (ROOT / "emulator").rglob("*") if path.suffix in CODE and "_work" not in path.parts]
    code += [Path(path) for path in files("dashboard", "*.py", "*.js", "*.css", "*.html") + files("formatting", "*.py")]
    trimmed = sum(trim(path) for path in code)
    print("ends       %d files changed" % trimmed)


def trim(path):
    file = Path(path)
    raw = file.read_bytes()
    text = raw.rstrip(b"\r\n")

    if text == raw:
        return 0

    file.write_bytes(text)
    return 1


if __name__ == "__main__":
    main()