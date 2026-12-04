import io
import sys
import urllib.request
import zipfile
from pathlib import Path

VERSION = "0.748"
ROOT = Path(__file__).resolve().parents[2] / "tools" / "luau-src"

PATCHES = {
    "VM/src/lbitlib.cpp": [
        (
            "    return b_shift(L, luaL_checkunsigned(L, 1), luaL_checkinteger(L, 2));",
            "    int i = luaL_checkinteger(L, 2);\n    return b_shift(L, luaL_checkunsigned(L, 1), i);",
        ),
        (
            "    return b_shift(L, luaL_checkunsigned(L, 1), -luaL_checkinteger(L, 2));",
            "    int i = luaL_checkinteger(L, 2);\n    return b_shift(L, luaL_checkunsigned(L, 1), -i);",
        ),
    ],
    "VM/src/lmathlib.cpp": [
        (
            "    lua_pushnumber(L, ldexp(luaL_checknumber(L, 1), luaL_checkinteger(L, 2)));",
            "    int e = luaL_checkinteger(L, 2);\n    lua_pushnumber(L, ldexp(luaL_checknumber(L, 1), e));",
        ),
    ],
}


def main():
    target = ROOT / ("luau-" + VERSION)

    if not target.exists():
        url = "https://github.com/luau-lang/luau/archive/refs/tags/%s.zip" % VERSION
        print("downloading", url)

        with urllib.request.urlopen(url) as response:
            data = response.read()

        ROOT.mkdir(parents=True, exist_ok=True)
        zipfile.ZipFile(io.BytesIO(data)).extractall(ROOT)

    for name, edits in PATCHES.items():
        path = target / name
        text = path.read_bytes().decode("utf-8")
        crlf = "\r\n" in text
        text = text.replace("\r\n", "\n")

        for old, new in edits:
            if new in text:
                continue

            if old not in text:
                sys.exit("cannot patch %s: the source differs from Luau %s" % (name, VERSION))

            text = text.replace(old, new, 1)

        path.write_bytes((text.replace("\n", "\r\n") if crlf else text).encode("utf-8"))
        print("patched", name)


if __name__ == "__main__":
    main()