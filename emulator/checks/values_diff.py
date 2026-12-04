import re
import sys
from collections import defaultdict

from conformance import load


def nums(text):
    return re.findall(r"-?(?:\d+\.?\d*(?:e[+-]?\d+)?|inf|nan)", text)


def main():
    real, fake = load(sys.argv[1]), load(sys.argv[2])
    stats = defaultdict(lambda: [0, 0, 0, None])

    for key, a in real.items():
        b = fake.get(key, "<missing>")
        group = key.split(" ", 1)[-1]
        s = stats[group]
        s[0] += 1

        if a == b:
            continue

        s[1] += 1
        x, y = nums(a), nums(b)
        worst = float("inf")

        if len(x) == len(y) and x:
            worst = max(abs(float(p) - float(q)) / max(1.0, abs(float(p))) for p, q in zip(x, y))

        if worst > s[2]:
            s[2], s[3] = worst, (key, a, b)

    total = sum(s[0] for s in stats.values())
    bad = sum(s[1] for s in stats.values())
    print("%d checks, %d not bit identical" % (total, bad))
    limit = float(sys.argv[3]) if len(sys.argv) > 3 else 0

    for group, (n, b, worst, sample) in sorted(stats.items(), key=lambda kv: -kv[1][2]):
        if b:
            print("%-20s %d/%d  worst rel %.2g" % (group, b, n, worst))

            if worst > limit and sample:
                print("     %s\n     S %s\n     E %s" % (sample[0], sample[1][:200], sample[2][:200]))


if __name__ == "__main__":
    main()