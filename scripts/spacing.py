import ast
import re
import sys
from pathlib import Path

EXITS = {"return", "break", "continue", "raise", "throw", "goto"}


def separate(a, b, run):

    if a[2] == "block" or b[2] == "block":
        return True

    if (a[2] == "guard") != (b[2] == "guard"):
        return True

    if a[2] == "import" and b[2] != "import":
        return True

    return b[2] == "exit" and run >= 2


def plan(groups, lines):
    after = set()

    for siblings in groups:
        run = 0

        for a, b in zip(siblings, siblings[1:]):
            run += 1

            if a[1] >= b[0]:
                continue

            if any(not lines[i].strip() for i in range(a[1] + 1, b[0])):
                run = 0
                continue

            if separate(a, b, run):
                after.add(a[1])
                run = 0

    return after


def indent_of(line):
    if not line.strip():
        return None

    lead = line[: len(line) - len(line.lstrip(" \t"))]
    return len(lead.replace("\t", "    "))


def python_groups(text, lines):
    tree = ast.parse(text)
    groups = []

    for node in ast.walk(tree):
        for field in ("body", "orelse", "finalbody"):
            body = getattr(node, field, None)

            if not isinstance(body, list) or not body or not isinstance(body[0], ast.stmt):
                continue

            siblings = []

            for stmt in body:
                start = min([stmt.lineno] + [d.lineno for d in getattr(stmt, "decorator_list", [])]) - 1
                end = stmt.end_lineno - 1

                while (
                    end + 1 < len(lines)
                    and lines[end + 1].lstrip().startswith("#")
                    and indent_of(lines[end + 1]) > stmt.col_offset
                ):
                    end += 1

                compound = isinstance(
                    stmt,
                    (
                        ast.If,
                        ast.For,
                        ast.AsyncFor,
                        ast.While,
                        ast.With,
                        ast.AsyncWith,
                        ast.Try,
                        ast.FunctionDef,
                        ast.AsyncFunctionDef,
                        ast.ClassDef,
                        ast.Match,
                    ),
                ) or (hasattr(ast, "TryStar") and isinstance(stmt, ast.TryStar))

                if compound or end > start:
                    kind = "block"
                elif isinstance(stmt, (ast.Import, ast.ImportFrom, ast.Global, ast.Nonlocal)):
                    kind = "import"
                elif isinstance(stmt, (ast.Return, ast.Raise, ast.Continue, ast.Break)):
                    kind = "exit"
                else:
                    kind = "simple"

                siblings.append((start, end, kind))

            groups.append(siblings)

    return groups


def python_same(before, after):
    return ast.dump(ast.parse(before)) == ast.dump(ast.parse(after))


class Token:
    __slots__ = ("kind", "text", "line", "last")

    def __init__(self, kind, text, line, last):
        self.kind, self.text, self.line, self.last = kind, text, line, last


LUA_SYMBOLS = sorted(
    "... .. :: == ~= <= >= += -= *= /= //= %= ^= ..= -> // ( ) [ ] { } , ; : . = + - * / % ^ # < > ? | & @".split(),
    key=len,
    reverse=True,
)

C_SYMBOLS = sorted(
    (
        ">>>= ... === !== **= <<= >>= >>> => == != <= >= && || ?? ?. ++ -- += -= *= /= %= &= |= ^= << >> -> :: ** "
        "( ) [ ] { } , ; : . = + - * / % ^ ! ~ < > ? & | @ #"
    ).split(),
    key=len,
    reverse=True,
)

NAME = re.compile(r"[A-Za-z_$][A-Za-z0-9_$]*")
NUMBER = re.compile(r"0[xXbB][0-9A-Fa-f_']+|(?:\d[\d_']*\.?\d*|\.\d+)(?:[eEpP][+-]?\d+)?[A-Za-z]*")


def lex(text, language):
    tokens = []
    i, line, n = 0, 0, len(text)
    symbols = LUA_SYMBOLS if language == "lua" else C_SYMBOLS
    regex_ok = True
    templates = []

    def add(kind, start, end):
        nonlocal line

        piece = text[start:end]
        tokens.append(Token(kind, piece, line, line + piece.count("\n")))
        line += piece.count("\n")

    def quoted(start, quote):
        j = start + 1

        while j < n and text[j] != quote:
            if text[j] == "\\":
                j += 1
            elif text[j] == "\n" and quote != "`":
                raise ValueError("line %d: string runs past the line" % (line + 1))

            j += 1

        if j >= n:
            raise ValueError("line %d: string never ends" % (line + 1))

        return j + 1

    while i < n:
        c = text[i]

        if c == "\n":
            line += 1
            i += 1

            continue

        if c in " \t\r\f":
            i += 1
            continue

        if language == "lua":
            if text.startswith("--", i):
                long = re.match(r"--\[(=*)\[", text[i:])

                if long:
                    close = text.find("]" + long.group(1) + "]", i)

                    if close < 0:
                        raise ValueError("line %d: comment never ends" % (line + 1))

                    add("comment", i, close + len(long.group(1)) + 2)
                    i = close + len(long.group(1)) + 2
                else:
                    end = text.find("\n", i)
                    end = n if end < 0 else end
                    add("comment", i, end)
                    i = end

                continue

            long = re.match(r"\[(=*)\[", text[i:])

            if long:
                close = text.find("]" + long.group(1) + "]", i)

                if close < 0:
                    raise ValueError("line %d: string never ends" % (line + 1))

                add("string", i, close + len(long.group(1)) + 2)
                i = close + len(long.group(1)) + 2

                continue

            if c in "\"'`":
                end = quoted(i, c)
                add("string", i, end)
                i = end

                continue
        else:
            if text.startswith("//", i):
                end = text.find("\n", i)
                end = n if end < 0 else end
                add("comment", i, end)
                i = end

                continue

            if text.startswith("/*", i):
                close = text.find("*/", i + 2)

                if close < 0:
                    raise ValueError("line %d: comment never ends" % (line + 1))

                add("comment", i, close + 2)
                i = close + 2

                continue

            if language == "cpp" and c == "#" and (not tokens or tokens[-1].last < line):
                end = i

                while True:
                    end = text.find("\n", end)

                    if end < 0:
                        end = n
                        break

                    if text[end - 1] == "\\" or text[end - 2 : end] == "\\\r":
                        end += 1
                        continue

                    break

                add("pre", i, end)
                i = end

                continue

            if language == "cpp" and re.match(r'(?:u8|u|U|L)?R"', text[i:]):
                raise ValueError("line %d: raw strings are not handled" % (line + 1))

            if c in "\"'" or (c == "`" and language == "js"):
                if c == "`":
                    end = template(text, i)
                else:
                    end = quoted(i, c)

                add("string", i, end)
                i = end
                regex_ok = False

                continue

            if language == "js" and c == "/" and regex_ok:
                j, in_class = i + 1, False

                while j < n and (text[j] != "/" or in_class):
                    if text[j] == "\\":
                        j += 1
                    elif text[j] == "[":
                        in_class = True
                    elif text[j] == "]":
                        in_class = False
                    elif text[j] == "\n":
                        raise ValueError("line %d: regex runs past the line" % (line + 1))

                    j += 1

                j += 1

                while j < n and text[j].isalpha():
                    j += 1

                add("regex", i, j)
                i = j
                regex_ok = False

                continue

        name = NAME.match(text, i)

        if name and not c.isdigit():
            add("name", i, name.end())
            i = name.end()
            regex_ok = name.group() in ("return", "typeof", "case", "do", "else", "in", "of", "new", "delete", "void")

            continue

        number = NUMBER.match(text, i)

        if number and number.end() > i:
            add("number", i, number.end())
            i = number.end()
            regex_ok = False

            continue

        symbol = next((s for s in symbols if text.startswith(s, i)), None)

        if symbol is None:
            raise ValueError("line %d: unexpected %r" % (line + 1, c))

        add("symbol", i, i + len(symbol))
        i += len(symbol)
        regex_ok = symbol not in (")", "]", "}")

    return tokens


def template(text, start):
    j, n = start + 1, len(text)

    while j < n:
        if text[j] == "\\":
            j += 2
            continue

        if text[j] == "`":
            return j + 1

        if text.startswith("${", j):
            depth, j = 1, j + 2

            while j < n and depth:
                if text[j] in "\"'":
                    q = text[j]
                    j += 1

                    while j < n and text[j] != q:
                        j += 2 if text[j] == "\\" else 1

                elif text[j] == "`":
                    j = template(text, j) - 1
                elif text[j] == "{":
                    depth += 1
                elif text[j] == "}":
                    depth -= 1

                j += 1

            continue

        j += 1

    raise ValueError("template literal never ends")


CONTINUES = {
    "lua": {"end", "else", "elseif", "until", "then", "do", ")", "]", "}", "..", "and", "or", "+", "-", "*", "/", "//"},
    "js": {"}", ")", "]", "else", "catch", "finally", "?", ":", ".", "?.", "&&", "||", "??", "+", "-", "*", "/"},
    "cpp": {"{", "}", ")", "]", "else", "catch", "?", ":", ".", "->", "&&", "||", "<<", ">>", "+", "-", "*", "/"},
}

OPEN_ENDS = {
    "lua": set(", = .. and or not + - * / // % ^ == ~= < > <= >= += -= *= /= ..= ( [ { return local".split()),
    "js": set(", = + - * / % && || ?? ? => == === != !== < > <= >= ( [ return".split()),
    "cpp": set(", = + - * / % && || ? == != < > <= >= << >> ( [ return".split()),
}

LUA_BEFORE_EXPRESSION = set(
    "= ( , { [ return .. + - * / // % ^ == ~= < > <= >= and or not # += -= *= /= //= %= ^= ..= in until".split()
)

JS_BLOCK_AFTER = {")", "=>", "else", "try", "finally", "do", ";", "{", "}", "static"}


def structure(tokens, language, count):
    stack = []
    level = [None] * count
    first = [None] * count
    inside = [False] * count
    prev = None

    for k, t in enumerate(tokens):
        for line in range(t.line + 1, t.last + 1):
            inside[line] = True

        if first[t.line] is None and not inside[t.line]:
            first[t.line] = t
            level[t.line] = not stack or stack[-1] == "block"

        text = t.text

        if t.kind in ("comment", "pre"):
            continue

        if t.kind == "symbol" and text in "([{" and len(text) == 1:
            if text == "{" and language == "js":
                behind = [x.text for x in tokens[max(0, k - 5) : k] if x.kind not in ("comment",)]
                block = prev is None or prev.text in JS_BLOCK_AFTER or "class" in behind
                stack.append("block" if block else "{")
            elif text == "{" and language == "cpp":
                block = prev is None or prev.text in (")", ";", "{", "}", "else", "do", "try", "const", "override")
                block = block or first[t.line] is t or prev.kind == "pre"
                stack.append("block" if block else "{")
            else:
                stack.append(text)
        elif t.kind == "symbol" and text in ")]}" and len(text) == 1:
            want = {")": "(", "]": "[", "}": "{"}[text]

            if not stack:
                raise ValueError("line %d: %s closes nothing" % (t.line + 1, text))

            top = stack.pop()

            if top != want and not (text == "}" and top == "block" and language != "lua"):
                raise ValueError("line %d: %s closes %s" % (t.line + 1, text, top))
        elif language == "lua" and t.kind == "name":
            if text in ("function", "do", "repeat"):
                stack.append("block")
            elif text == "if" and (prev is None or prev.text not in LUA_BEFORE_EXPRESSION):
                stack.append("block")
            elif text in ("end", "until"):
                if not stack or stack.pop() != "block":
                    raise ValueError("line %d: %s closes nothing" % (t.line + 1, text))

        prev = t

    if stack:
        raise ValueError("%d blocks never close" % len(stack))

    return level, first, inside


def generic_groups(text, lines, language):
    tokens = lex(text, language)
    level, first, inside = structure(tokens, language, len(lines))
    continues = CONTINUES[language]

    def code(i):
        return first[i] is not None and first[i].kind not in ("comment", "pre") and not inside[i]

    ends = {}

    for t in tokens:
        if t.kind not in ("comment", "pre"):
            ends[t.last] = t

    open_ends = OPEN_ENDS[language]
    starts = []
    before = None

    for i in range(len(lines)):
        if code(i) and level[i] and first[i].text not in continues and (before is None or before.text not in open_ends):
            starts.append(i)

        if i in ends:
            before = ends[i]

    start_set = set(starts)
    statements = []

    for s in starts:
        own = indent_of(lines[s])
        end = s
        j = s + 1

        while j < len(lines):
            if not inside[j] and lines[j].strip():
                depth = indent_of(lines[j])

                if depth < own or (depth == own and j in start_set):
                    break

                if code(j) or depth > own:
                    end = j

            elif inside[j] and end == j - 1:
                end = j

            j += 1

        statements.append((s, end, own))

    groups = {}

    for s, end, own in statements:
        parent = next((p for p in range(s - 1, -1, -1) if code(p) and indent_of(lines[p]) < own), -1)
        word = first[s].text
        line = lines[s].strip()

        if end > s:
            kind = "block"
        elif word == "if":
            kind = "guard"
        elif word in EXITS:
            kind = "exit"
        elif word == "import" or re.match(r"local \w+ = require\(", line):
            kind = "import"
        else:
            kind = "simple"

        groups.setdefault((parent, own), []).append((s, end, kind))

    out = []

    for siblings in groups.values():
        run = [siblings[0]]

        for a, b in zip(siblings, siblings[1:]):
            own = indent_of(lines[a[0]])
            between = [i for i in range(a[1] + 1, b[0]) if code(i) and indent_of(lines[i]) < own]

            if between:
                out.append(run)
                run = []

            run.append(b)

        out.append(run)

    return out


def generic_same(before, after, language):
    return [(t.kind, t.text) for t in lex(before, language)] == [(t.kind, t.text) for t in lex(after, language)]


LANGUAGES = {".py": "python", ".lua": "lua", ".luau": "lua", ".js": "js", ".mjs": "js", ".cpp": "cpp", ".h": "cpp"}


def space(text, language):
    lines = text.split("\n")

    if language == "python":
        groups = python_groups(text, lines)
    else:
        groups = generic_groups(text, lines, language)

    after = plan(groups, lines)

    if not after:
        return text

    out = []

    for i, line in enumerate(lines):
        out.append(line)

        if i in after:
            out.append("")

    result = "\n".join(out)
    same = python_same(text, result) if language == "python" else generic_same(text, result, language)

    if not same:
        raise ValueError("the code would change, left alone")

    return result


def main():
    check = "--check" in sys.argv
    changed = 0

    for name in [a for a in sys.argv[1:] if a != "--check"]:
        path = Path(name)
        language = LANGUAGES.get(path.suffix)

        if not language:
            continue

        text = path.read_text(encoding="utf-8")

        try:
            result = space(text, language)
        except (ValueError, SyntaxError) as problem:
            print("skipped %s: %s" % (name, problem))
            continue

        if result != text:
            changed += 1

            if check:
                print("would space %s" % name)
            else:
                path.write_bytes(result.encode("utf-8"))

    print("spacing      %d files %s" % (changed, "to change" if check else "changed"))
    return 1 if check and changed else 0


if __name__ == "__main__":
    sys.exit(main())