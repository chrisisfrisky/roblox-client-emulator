import unicodedata


def table():
    decomposed, classes, composed = [], [], []

    for cp in range(0x110000):
        if 0xAC00 <= cp <= 0xD7A3 or 0xD800 <= cp <= 0xDFFF:
            continue

        if any(
            low <= cp <= high
            for low, high in (
                (0x105C0, 0x105FF),
                (0x11380, 0x113FF),
                (0x11900, 0x1195F),
                (0x16100, 0x1613F),
                (0x16D40, 0x16D7F),
            )
        ):
            continue

        ch = chr(cp)
        ccc = unicodedata.combining(ch)

        if ccc:
            classes.append("[%d]=%d" % (cp, ccc))

        mapping = unicodedata.decomposition(ch)

        if mapping and not mapping.startswith("<"):
            parts = [int(p, 16) for p in mapping.split()]
            decomposed.append("[%d]={%s}" % (cp, ",".join(map(str, parts))))

            if len(parts) == 2 and unicodedata.normalize("NFC", chr(parts[0]) + chr(parts[1])) == ch:
                composed.append("[%d]=%d" % (parts[0] * 0x200000 + parts[1], cp))

    def chunked(items):
        return "\n".join(
            "do local t = {%s} for k, v in pairs(t) do out[k] = v end end" % ",".join(items[i : i + 400])
            for i in range(0, len(items), 400)
        )

    body = ["local data = {}"]

    for name, items in (("decomposed", decomposed), ("classes", classes), ("composed", composed)):
        body.append("do local out = {}\n%s\ndata.%s = out end" % (chunked(items), name))

    body.append("return data")
    return "\n".join(body)