import os
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
TOOLS = HERE.parent.parent / "tools"
LUAU = Path(os.environ.get("LUAU_SRC", TOOLS / "luau-src" / "luau-0.748"))
ZIG = Path(os.environ.get("ZIG", TOOLS / "zig" / "zig-x86_64-windows-0.17.1" / "zig.exe"))

if "ZIG" not in os.environ and not ZIG.exists() and shutil.which("zig"):
    ZIG = Path(shutil.which("zig"))

EXE = HERE / "build" / "emuhost.exe"
COMPILER = HERE / "build" / "luau-compile.exe"
OBJ = HERE / "build" / "obj"


def includes():
    out = []

    for part in ("VM/include", "VM/src", "Compiler/include", "Ast/include", "Common/include", "Bytecode/include"):
        out += ["-I", str(LUAU / part)]

    return out


def compile_one(source):
    target = OBJ / (source.parent.parent.name + "_" + source.stem + ".o")

    if target.exists() and target.stat().st_mtime >= source.stat().st_mtime:
        return target, 0

    forced = (
        ["-include", str(HERE / "ucrtmath.h")]
        if source.stem in ("lmathlib", "lbuiltins", "lvmexecute", "lvmutils", "lnumutils", "BuiltinFolding")
        else []
    )

    done = subprocess.run(
        [
            str(ZIG),
            "c++",
            "-std=c++17",
            "-O2",
            "-fno-sanitize=undefined",
            "-ffp-contract=off",
            *includes(),
            "-include",
            str(HERE / "maxcalls.h"),
            *forced,
            "-c",
            str(source),
            "-o",
            str(target),
        ],
        cwd=str(HERE / "build"),
    )

    return target, done.returncode


def build():
    OBJ.mkdir(parents=True, exist_ok=True)
    sources = []

    for part in ("VM", "Compiler", "Ast", "Common", "Bytecode"):
        sources += sorted((LUAU / part / "src").glob("*.cpp"))

    with ThreadPoolExecutor(8) as pool:
        results = list(pool.map(compile_one, sources))

    if any(code for _, code in results):
        return 1

    objects = [str(target) for target, _ in results]

    command = [
        str(ZIG),
        "c++",
        "-std=c++17",
        "-O2",
        "-fno-sanitize=undefined",
        "-ffp-contract=off",
        *includes(),
        str(HERE / "host.cpp"),
        str(HERE / "ucrtmath.cpp"),
        *objects,
        "-o",
        str(EXE),
    ]

    if subprocess.run(command, cwd=str(HERE / "build")).returncode:
        return 1

    compiler = [target for target in objects if not Path(target).name.startswith("VM_")]

    command = [
        str(ZIG),
        "c++",
        "-std=c++17",
        "-O2",
        "-fno-sanitize=undefined",
        "-ffp-contract=off",
        *includes(),
        str(HERE / "compile.cpp"),
        str(HERE / "ucrtmath.cpp"),
        *compiler,
        "-o",
        str(COMPILER),
    ]

    return subprocess.run(command, cwd=str(HERE / "build")).returncode


if __name__ == "__main__":
    sys.exit(build())