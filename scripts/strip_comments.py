import io
import re
import sys
import tokenize

MARK = "\x00"


def strip_with_spans(text, spans):
    out = []
    last = 0

    for start, end in sorted(spans):
        out.append(text[last:start])
        out.append(MARK)
        last = end

    out.append(text[last:])
    result = []

    for line in "".join(out).split("\n"):
        if MARK in line:
            line = line.replace(MARK, "")

            if not line.strip():
                continue

            line = line.rstrip()

        result.append(line)

    return "\n".join(result)


def lua_spans(text):
    spans = []
    i, n = 0, len(text)

    while i < n:
        c = text[i]

        if c == "-" and text.startswith("--", i):
            if text.startswith("--!", i) and (i == 0 or text[i - 1] == "\n"):
                end = text.find("\n", i)
                i = n if end < 0 else end

                continue

            m = re.match(r"--\[(=*)\[", text[i : i + 40])

            if m:
                close = "]" + m.group(1) + "]"
                end = text.find(close, i + len(m.group(0)))
                end = n if end < 0 else end + len(close)
            else:
                end = text.find("\n", i)
                end = n if end < 0 else end

            spans.append((i, end))
            i = end
        elif c in "\"'":
            j = i + 1

            while j < n and text[j] != c:
                if text[j] == "\\":
                    j += 1
                elif text[j] == "\n":
                    break

                j += 1

            i = j + 1
        elif c == "`":
            j = i + 1

            while j < n and text[j] != "`":
                if text[j] == "\\":
                    j += 1

                j += 1

            i = j + 1
        elif c == "[":
            m = re.match(r"\[(=*)\[", text[i : i + 40])

            if m:
                close = "]" + m.group(1) + "]"
                end = text.find(close, i + len(m.group(0)))
                i = n if end < 0 else end + len(close)
            else:
                i += 1
        else:
            i += 1

    return spans


def py_spans(text):
    spans = []
    offsets = [0]

    for line in text.split("\n"):
        offsets.append(offsets[-1] + len(line) + 1)

    for token in tokenize.generate_tokens(io.StringIO(text).readline):
        if token.type == tokenize.COMMENT:
            row, col = token.start

            if row <= 2 and (token.string.startswith("#!") or "coding" in token.string):
                continue

            start = offsets[row - 1] + col
            spans.append((start, start + len(token.string)))

    return spans


def cpp_spans(text):
    spans = []
    i, n = 0, len(text)

    while i < n:
        c = text[i]

        if c == "/" and text.startswith("//", i):
            end = text.find("\n", i)
            end = n if end < 0 else end
            spans.append((i, end))
            i = end
        elif c == "/" and text.startswith("/*", i):
            end = text.find("*/", i + 2)
            end = n if end < 0 else end + 2
            spans.append((i, end))
            i = end
        elif c == "R" and text.startswith('R"', i) and (i == 0 or not (text[i - 1].isalnum() or text[i - 1] == "_")):
            m = re.match(r'R"([^(\s]*)\(', text[i : i + 40])

            if m:
                close = ")" + m.group(1) + '"'
                end = text.find(close, i)
                i = n if end < 0 else end + len(close)
            else:
                i += 2
        elif c in "\"'":
            j = i + 1

            while j < n and text[j] != c:
                if text[j] == "\\":
                    j += 1

                j += 1

            i = j + 1
        else:
            i += 1

    return spans


REGEX_AFTER = ("", "(", ",", "=", ":", "[", "!", "&", "|", "?", "{", "}", ";", "+", "-", "*", "%", "<", ">", "~", "^")


def js_spans(text):
    spans = []
    i, n = 0, len(text)
    previous = ""

    while i < n:
        c = text[i]

        if c == "/" and text.startswith("//", i):
            end = text.find("\n", i)
            end = n if end < 0 else end
            spans.append((i, end))
            i = end
        elif c == "/" and text.startswith("/*", i):
            end = text.find("*/", i + 2)
            end = n if end < 0 else end + 2
            spans.append((i, end))
            i = end
        elif c in "\"'":
            j = i + 1

            while j < n and text[j] != c:
                if text[j] == "\\":
                    j += 1

                j += 1

            i = j + 1
            previous = "x"
        elif c == "`":
            depth = 0
            j = i + 1

            while j < n:
                if text[j] == "\\":
                    j += 2
                    continue

                if text[j] == "`" and depth == 0:
                    break

                if text.startswith("${", j):
                    depth += 1
                    j += 2

                    continue

                if text[j] == "}" and depth:
                    depth -= 1

                j += 1

            i = j + 1
            previous = "x"
        elif c == "/" and previous in REGEX_AFTER:
            j = i + 1
            in_class = False

            while j < n and text[j] != "\n":
                if text[j] == "\\":
                    j += 1
                elif text[j] == "[":
                    in_class = True
                elif text[j] == "]":
                    in_class = False
                elif text[j] == "/" and not in_class:
                    break

                j += 1

            i = j + 1
            previous = "x"
        else:
            if not c.isspace():
                previous = c

            i += 1

    return spans


def css_spans(text):
    return [(m.start(), m.end()) for m in re.finditer(r"/\*.*?\*/", text, re.S)]


def html_spans(text):
    return [(m.start(), m.end()) for m in re.finditer(r"<!--.*?-->", text, re.S)]


SPANS = {"lua": lua_spans, "py": py_spans, "cpp": cpp_spans, "js": js_spans, "css": css_spans, "html": html_spans}


def process(language, path):
    with open(path, encoding="utf-8", newline="") as handle:
        text = handle.read()

    crlf = "\r\n" in text
    text = text.replace("\r\n", "\n")
    spans = SPANS[language](text)

    if not spans:
        return 0

    cleaned = strip_with_spans(text, spans)

    if crlf:
        cleaned = cleaned.replace("\n", "\r\n")

    with open(path, "w", encoding="utf-8", newline="") as handle:
        handle.write(cleaned)

    return len(spans)


if __name__ == "__main__":
    language = sys.argv[1]
    total = 0

    for path in sys.argv[2:]:
        count = process(language, path)
        total += count
        print("%4d  %s" % (count, path))

    print("removed", total)