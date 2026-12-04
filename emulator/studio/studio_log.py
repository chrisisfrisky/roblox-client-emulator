import re
import sys
from pathlib import Path

LOGS = Path.home() / "AppData" / "Local" / "Roblox" / "logs"


def block(name):
    for log in sorted(LOGS.glob("*Studio*.log"), key=lambda p: p.stat().st_mtime, reverse=True)[:8]:
        text = log.read_text(encoding="utf-8", errors="replace")
        end = text.rfind("@@END " + name)
        start = text.rfind("@@BEGIN " + name, 0, end) if end >= 0 else -1

        if start < 0:
            continue

        lines = []

        for line in text[start:end].splitlines():
            found = re.search(r"@@T (.*)", line)

            if found:
                lines.append(found.group(1))

        return lines

    raise SystemExit("no studio log holds a %r block" % name)


if __name__ == "__main__":
    lines = block(sys.argv[1])
    out = Path(sys.argv[2])
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    print(len(lines), "lines ->", out)