import argparse
from pathlib import Path
from xml.sax.saxutils import escape

import sys

sys.path[:0] = [str(Path(__file__).resolve().parent.parent / name) for name in (".",)]
import transpile


def main():
    parser = argparse.ArgumentParser(
        description="throwaway place that runs the traced, translated script as a real LocalScript in play mode"
    )

    parser.add_argument("script")
    parser.add_argument("out")
    parser.add_argument("--limit", type=int, default=4000000)
    parser.add_argument("--name", default=None)
    args = parser.parse_args()
    script = Path(args.script)
    name = args.name or script.stem.split("_", 1)[-1]
    code, count, unknown = transpile.transpile(script.read_bytes(), args.limit, True)

    head = (
        "local __p = print local print = function(...) local t = {...} for i = 1, select('#', ...) do t[i] = tostring(t[i]) end "
        "__p('@@T ' .. table.concat(t, ' ')) end task.wait(15) __p('@@BEGIN trace') task.delay(5, function() __p('@@END trace') end) "
    )

    source = head + code + " build(getfenv(), { __shims = {}, __names = {} })() __p('@@T MAIN RETURNED')"
    source.encode("ascii")

    local = (
        '<Item class="LocalScript"><Properties><string name="Name">%s</string><ProtectedString name="Source">%s</ProtectedString></Properties></Item>'
        % (escape(name), escape(source))
    )

    player = (
        '<Item class="StarterPlayer"><Properties><string name="Name">StarterPlayer</string></Properties><Item class="StarterPlayerScripts"><Properties><string name="Name">StarterPlayerScripts</string></Properties>%s</Item></Item>'
        % local
    )

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text('<roblox version="4">%s</roblox>' % player, encoding="ascii", newline=chr(10))
    print(out, len(source), "chars", count, "protos", sorted(unknown))


if __name__ == "__main__":
    main()