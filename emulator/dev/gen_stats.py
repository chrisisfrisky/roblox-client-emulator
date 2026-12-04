import re
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
SOURCE = HERE.parent / "tools" / "ree-ref" / "tools" / "parity" / "expected" / "starting_tree.txt"
TARGET = HERE / "rbx" / "data" / "stats_tree.txt"
CLASSES = {"i:": "RunningAverageItemInt", "d:": "RunningAverageItemDouble", "t:": "TotalCountTimeIntervalItem"}


def expand(items):
    if "..." not in items:
        return items

    at = items.index("...")
    first, count = items[0], int(items[-1])
    stem = re.match(r"^(.*?)(\d+)$", first)

    return [stem.group(1) + str(n) for n in range(count)] if stem else items[:at]


def main():
    rows = []

    for line in SOURCE.read_text(encoding="utf-8").splitlines():
        found = re.match(r"^(Stats(?:/[^{]*?)?) \{(.*)\}$", line)

        if not found:
            continue

        path, listed = found.group(1), found.group(2)

        for item in expand([x for x in listed.split(", ") if x]):
            kind = "StatsItem"

            if item[:2] in CLASSES:
                kind, item = CLASSES[item[:2]], item[2:]

            rows.append("\t".join((path, kind, item)))

    TARGET.write_text("\n".join(rows) + "\n", encoding="utf-8", newline="\n")
    print(len(rows), "items")


if __name__ == "__main__":
    main()