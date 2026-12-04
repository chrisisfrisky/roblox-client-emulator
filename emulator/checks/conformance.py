import re
import sys
from pathlib import Path


def load(path):
    out = {}

    for line in Path(path).read_text(encoding="utf-8", errors="replace").splitlines():
        line = line.split("@@T ", 1)[-1] if "@@T " in line else (line if " = " in line else "")

        if " = " in line:
            key, value = line.split(" = ", 1)
            out[key] = value.rstrip()

    return out


def main():
    real, fake = load(sys.argv[1]), load(sys.argv[2])
    bad = [(k, v, fake.get(k, "<missing>")) for k, v in real.items() if fake.get(k) != v]
    print("%d checks, %d differ" % (len(real), len(bad)))
    limit = int(sys.argv[3]) if len(sys.argv) > 3 else 80

    for k, a, b in bad[:limit]:
        print("%s | studio: %s | emu: %s" % (k, a[:90], b[:90]))

    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()