import re
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
SOURCE = HERE.parent / "tools" / "ree-ref" / "tools" / "parity" / "expected" / "service_access.txt"
rows = []

for line in SOURCE.read_text(encoding="utf-8").splitlines():
    if line.startswith("#") or " | " not in line:
        continue

    name, find, get, _, _, index = [x.strip() for x in line.split(" | ")]

    def instance(text):
        found = re.fullmatch(r"inst \w+/(.*)", text)
        return found.group(1) if found else None

    if get.startswith("err "):
        got = "!" + get[4:]
    else:
        got = instance(get) or "-"

    reached = "inst" if instance(index) else ("nil" if index == "nil" else "err")
    rows.append("\t".join((name, "start" if instance(find) else "-", got, reached)))

known = []
have = {row.split("\t")[0] for row in rows}

for line in (SOURCE.parent / "service_names.txt").read_text(encoding="utf-8").splitlines():
    found = re.fullmatch(r"[\w-]+ '(.*)' find nil get (nil|error .*)", line.rstrip())

    if not found or found.group(1) in have:
        continue

    name, got = found.groups()

    if got == "nil":
        known.append(name)
    else:
        rows.append("\t".join((name, "-", "!" + got[6:], "err")))

    have.add(name)

(HERE / "rbx" / "data" / "known_extra.txt").write_text("\n".join(known) + "\n", encoding="utf-8", newline="\n")
(HERE / "rbx" / "data" / "service_access.tsv").write_text("\n".join(rows) + "\n", encoding="utf-8", newline="\n")
print(len(rows), "services")