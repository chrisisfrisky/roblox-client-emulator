import argparse
from pathlib import Path
from xml.sax.saxutils import escape

import sys

sys.path[:0] = [str(Path(__file__).resolve().parent.parent / name) for name in (".",)]
import transpile

HERE = Path(__file__).resolve().parent.parent


def item(cls, name, extra="", children=""):
    return '<Item class="%s"><Properties><string name="Name">%s</string>%s</Properties>%s</Item>' % (
        cls,
        name,
        extra,
        children,
    )


def folder(name, text):
    chunks = [text[i : i + 150000] for i in range(0, len(text), 150000)]

    values = "".join(
        item("StringValue", "%03d" % i, '<string name="Value">%s</string>' % escape(c)) for i, c in enumerate(chunks)
    )

    return item("Folder", name, children=values)


def main():
    parser = argparse.ArgumentParser(
        description="throwaway studio place that runs the translated script in the real environment"
    )

    parser.add_argument("script")
    parser.add_argument("out")
    parser.add_argument("--limit", type=int, default=1500000)
    parser.add_argument("--name", default=None)
    args = parser.parse_args()
    script = Path(args.script)
    name = args.name or script.stem.split("_", 1)[-1]
    code, count, unknown = transpile.transpile(script.read_bytes(), args.limit, True)
    code += " return build"
    code.encode("ascii")
    folders = folder("code", code) + folder("name", name)
    folders += folder("run", (HERE / "studio" / "studio_run.luau").read_text(encoding="ascii"))
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)

    out.write_text(
        '<roblox version="4">%s</roblox>'
        % item("ServerStorage", "ServerStorage", children=item("Folder", "emu", children=folders)),
        encoding="ascii",
        newline=chr(10),
    )

    print(out, len(code), "chars", count, "protos", "unknown", sorted(unknown))


if __name__ == "__main__":
    main()