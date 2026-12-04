import collections
import math
import re
import struct
import sys
from pathlib import Path

INVERSE = pow(227, -1, 256)

HAS_AUX = {
    7,
    8,
    12,
    15,
    16,
    20,
    27,
    28,
    29,
    30,
    31,
    32,
    53,
    55,
    58,
    60,
    66,
    74,
    75,
    77,
    78,
    79,
    80,
    83,
    84,
    85,
    86,
    87,
    88,
    90,
    91,
    93,
    94,
}

ARITH = {33: "+", 34: "-", 35: "*", 36: "/", 37: "%", 38: "^", 81: "//"}
ARITHK = {39: "+", 40: "-", 41: "*", 42: "/", 43: "%", 44: "^", 82: "//"}
COMPARE = {27: ("==", False), 28: ("<=", False), 29: ("<", False), 30: ("~=", False), 31: ("<=", True), 32: ("<", True)}
SKIPPED = {0, 1, 11111, 60, 62, 65, 68, 69, 73, 74, 75, 89}


class Reader:
    def __init__(self, data):
        self.d = data
        self.p = 0

    def u8(self):
        value = self.d[self.p]
        self.p += 1

        return value

    def var(self):
        result = shift = 0

        while True:
            byte = self.u8()
            result |= (byte & 127) << shift
            shift += 7

            if byte < 128:
                return result

    def take(self, count):
        chunk = self.d[self.p : self.p + count]

        if len(chunk) != count:
            raise ValueError("truncated")

        self.p += count
        return chunk


def parse(data):
    r = Reader(data)
    version = r.u8()
    types = r.u8()
    strings = [r.take(r.var()) for _ in range(r.var())]

    if types == 3:
        while r.u8() != 0:
            r.var()

    protos = []

    for index in range(r.var()):
        size = r.var()
        end = r.p + size
        p = {"maxstack": r.u8(), "nparams": r.u8(), "nups": r.u8(), "vararg": r.u8(), "flags": r.u8()}
        r.take(r.var())
        count = r.var()
        p["code"] = struct.unpack("<%dI" % count, r.take(4 * count))
        constants = []

        for _ in range(r.var()):
            kind = r.u8()

            if kind == 0:
                constants.append(("nil",))
            elif kind == 1:
                constants.append(("bool", r.u8()))
            elif kind == 2:
                constants.append(("num", struct.unpack("<d", r.take(8))[0]))
            elif kind == 3:
                constants.append(("str", strings[r.var() - 1]))
            elif kind == 4:
                constants.append(("import", struct.unpack("<I", r.take(4))[0]))
            elif kind == 5:
                constants.append(("table", [(r.var(), -1) for _ in range(r.var())]))
            elif kind == 6:
                constants.append(("closure", r.var()))
            elif kind == 7:
                constants.append(("vector", struct.unpack("<4f", r.take(16))))
            elif kind == 8:
                constants.append(("table", [(r.var(), struct.unpack("<i", r.take(4))[0]) for _ in range(r.var())]))
            elif kind == 9:
                negative = r.u8()
                magnitude = r.var()
                constants.append(("num", float(-magnitude if negative else magnitude)))
            else:
                raise ValueError("constant type %d in proto %d" % (kind, index))

        p["k"] = constants
        p["children"] = [r.var() for _ in range(r.var())]
        protos.append(p)
        r.p = end

    return protos, r.var()


def signed(value, bits):
    return value - (1 << bits) if value >= 1 << (bits - 1) else value


def quote(raw):
    out = []

    for byte in raw:
        if 32 <= byte < 127 and byte not in (34, 92):
            out.append(chr(byte))
        else:
            out.append("\\%03d" % byte)

    return '"' + "".join(out) + '"'


def number(value):
    if math.isinf(value):
        return "(1/0)" if value > 0 else "(-1/0)"

    if math.isnan(value):
        return "(0/0)"

    if value == 0 and math.copysign(1, value) < 0:
        text = "-0.0"
    elif value == int(value) and abs(value) < 2**53:
        text = str(int(value))
    else:
        text = "%.17g" % value

    return "(%s)" % text if value < 0 else text


def literal(constants, index):
    kind = constants[index]

    if kind[0] == "nil":
        return "nil"

    if kind[0] == "bool":
        return "true" if kind[1] else "false"

    if kind[0] == "num":
        return number(kind[1])

    if kind[0] == "str":
        return quote(kind[1])

    if kind[0] == "vector":
        return "vector.create(%s, %s, %s)" % tuple(number(v) for v in kind[1][:3])

    return "nil"


def decode(code):
    instructions = []
    i = 0

    while i < len(code):
        word = code[i]
        op = ((word & 255) * INVERSE) & 255
        aux = code[i + 1] if op in HAS_AUX and i + 1 < len(code) else None

        instructions.append(
            (i + 1, op, (word >> 8) & 255, (word >> 16) & 255, (word >> 24) & 255, word >> 16, word >> 8, aux)
        )

        i += 2 if aux is not None else 1

    return instructions


def leaders(instructions):
    starts = {1}

    for pc, op, a, b, c, d, e, aux in instructions:
        if op in (23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 56, 57, 58, 59, 61, 76, 77, 78, 79, 80):
            starts.add(pc + 1 + signed(d, 16))
        elif op == 67:
            starts.add(pc + 1 + signed(e, 24))
        elif op == 3 and c:
            starts.add(pc + 1 + c)

    return starts


def reg(index):
    return "R[%d]" % (index + 1)


def emit_instruction(protos, p, ins, following, state):
    pc, op, a, b, c, d, e, aux = ins
    k = p["k"]
    offset = signed(d, 16)
    nxt = pc + (2 if aux is not None else 1)

    jump = (
        lambda target: (
            "S += 1 if S > MARK then TICK(%d, %d, R, U) end " % (state["proto"], target) if target <= pc else ""
        )
        + "do return %d end" % target
    )

    if op == 2:
        return ["%s = nil" % reg(a)]

    if op == 3:
        lines = ["%s = %s" % (reg(a), "true" if b else "false")]

        if c:
            lines.append(jump(pc + 1 + c))

        return lines

    if op == 4:
        return ["%s = %d" % (reg(a), offset)]

    if op == 5:
        return ["%s = %s" % (reg(a), literal(k, d))]

    if op == 66:
        return ["%s = %s" % (reg(a), literal(k, aux & 0xFFFFFF))]

    if op == 6:
        return ["%s = %s" % (reg(a), reg(b))]

    if op == 7:
        return ["%s = E[%s]" % (reg(a), literal(k, aux))]

    if op == 8:
        return ["E[%s] = %s" % (literal(k, aux), reg(a))]

    if op == 9:
        return ["do local u = U[%d] if u.R then %s = u.R[u.i] else %s = u.v end end" % (b + 1, reg(a), reg(a))]

    if op == 10:
        return ["do local u = U[%d] if u.R then u.R[u.i] = %s else u.v = %s end end" % (b + 1, reg(a), reg(a))]

    if op == 11:
        return ["CLOSE(O, %d)" % (a + 1)]

    if op == 12:
        count = aux >> 30
        ids = [(aux >> (20 - 10 * j)) & 1023 for j in range(count)]

        return ["%s = E[%s]%s" % (reg(a), literal(k, ids[0]), "".join("[%s]" % literal(k, i) for i in ids[1:]))]

    if op == 13:
        return ["%s = %s[%s]" % (reg(a), reg(b), reg(c))]

    if op == 14:
        return ["%s[%s] = %s" % (reg(b), reg(c), reg(a))]

    if op == 15:
        return ["%s = %s[%s]" % (reg(a), reg(b), literal(k, aux))]

    if op == 16:
        return ["%s[%s] = %s" % (reg(b), literal(k, aux), reg(a))]

    if op == 17:
        return ["%s = %s[%d]" % (reg(a), reg(b), c + 1)]

    if op == 18:
        return ["%s[%d] = %s" % (reg(b), c + 1, reg(a))]

    if op in (19, 64):
        child = p["children"][d] if op == 19 else k[d][1]
        cells = []
        late = []

        for slot, capture in enumerate(following[: protos[child]["nups"]]):
            kind, source = capture[2], capture[3]

            if kind == 0 and source == a:
                cells.append("false")
                late.append("c[%d] = {v = %s}" % (slot + 1, reg(a)))
            elif kind == 0:
                cells.append("{v = %s}" % reg(source))
            elif kind == 1:
                cells.append("OPEN(O, R, %d)" % (source + 1))
            else:
                cells.append("U[%d]" % (source + 1))

        if late:
            return ["do local c = {%s} %s = F[%d](c) %s end" % (", ".join(cells), reg(a), child, " ".join(late))]

        return ["%s = F[%d]({%s})" % (reg(a), child, ", ".join(cells))]

    if op == 70:
        return []

    if op == 20:
        return ["do local o = %s %s = o %s = o[%s] end" % (reg(b), reg(a + 1), reg(a), literal(k, aux))]

    if op in (21, 87):
        if b == 0:
            args = "unpack(R, %d, top)" % (a + 2)
        else:
            args = ", ".join(reg(a + 1 + i) for i in range(b - 1))

        call = "(SH[%s] or %s)(%s)" % (reg(a), reg(a), args)

        if state.get("trace"):
            call = "TR(%s%s)" % (reg(a), ", " + args if args else "")

        if c == 0:
            return ["top = STORE(R, %d, %s)" % (a, call)]

        if c == 1:
            return [";" + call]

        return ["%s = %s" % (", ".join(reg(a + i) for i in range(c - 1)), call)]

    if op == 22:
        close = "if next(O) then CLOSE(O, 0) end "

        if b == 0:
            return [close + "do return -1, %d, top end" % (a + 1)]

        return [close + "do return -1, %d, %d end" % (a + 1, a + b - 1)]

    if op in (23, 24):
        return [jump(pc + 1 + offset)]

    if op == 67:
        return [jump(pc + 1 + signed(e, 24))]

    if op == 25:
        return ["if %s then %s end" % (reg(a), jump(pc + 1 + offset))]

    if op == 26:
        return ["if not %s then %s end" % (reg(a), jump(pc + 1 + offset))]

    if op in COMPARE:
        symbol, negate = COMPARE[op]
        condition = "%s %s %s" % (reg(a), symbol, reg(aux & 255))

        if negate:
            condition = "not (%s)" % condition

        return ["if %s then %s end" % (condition, jump(pc + 1 + offset))]

    if op in (77, 78, 79, 80):
        flipped = (aux >> 31) != 0

        if op == 77:
            condition = "%s == nil" % reg(a)
        elif op == 78:
            condition = "%s == %s" % (reg(a), "true" if aux & 1 else "false")
        else:
            condition = "%s == %s" % (reg(a), literal(k, aux & 0xFFFFFF))

        if flipped:
            condition = "not (%s)" % condition

        return ["if %s then %s end" % (condition, jump(pc + 1 + offset))]

    if op in ARITH:
        return ["%s = %s %s %s" % (reg(a), reg(b), ARITH[op], reg(c))]

    if op in ARITHK:
        return ["%s = %s %s %s" % (reg(a), reg(b), ARITHK[op], literal(k, c))]

    if op == 71:
        return ["%s = %s - %s" % (reg(a), literal(k, b), reg(c))]

    if op == 72:
        return ["%s = %s / %s" % (reg(a), literal(k, b), reg(c))]

    if op == 45:
        return ["%s = %s and %s" % (reg(a), reg(b), reg(c))]

    if op == 46:
        return ["%s = %s or %s" % (reg(a), reg(b), reg(c))]

    if op == 47:
        return ["%s = %s and %s" % (reg(a), reg(b), literal(k, c))]

    if op == 48:
        return ["%s = %s or %s" % (reg(a), reg(b), literal(k, c))]

    if op == 49:
        return ["%s = %s" % (reg(a), " .. ".join(reg(i) for i in range(b, c + 1)))]

    if op == 50:
        return ["%s = not %s" % (reg(a), reg(b))]

    if op == 51:
        return ["%s = -%s" % (reg(a), reg(b))]

    if op == 52:
        return ["%s = #%s" % (reg(a), reg(b))]

    if op == 53:
        return ["%s = table.create(%d)" % (reg(a), aux) if aux else "%s = {}" % reg(a)]

    if op == 54:
        template = k[d]
        lines = ["%s = {}" % reg(a)]

        if template[0] == "table":
            for key, value in template[1]:
                if value >= 0:
                    lines.append("%s[%s] = %s" % (reg(a), literal(k, key), literal(k, value)))

        return lines

    if op == 55:
        count = "top - %d" % b if c == 0 else str(c - 1)
        return ["do local t = %s for i = 0, (%s) - 1 do t[%d + i] = R[%d + i] end end" % (reg(a), count, aux, b + 1)]

    if op == 56:
        return [
            "if not ((%s > 0 and %s <= %s) or (%s <= 0 and %s <= %s)) then %s end"
            % (reg(a + 1), reg(a + 2), reg(a), reg(a + 1), reg(a), reg(a + 2), jump(pc + 1 + offset))
        ]

    if op == 57:
        return [
            "%s += %s" % (reg(a + 2), reg(a + 1)),
            "if (%s > 0 and %s <= %s) or (%s <= 0 and %s <= %s) then %s end"
            % (reg(a + 1), reg(a + 2), reg(a), reg(a + 1), reg(a), reg(a + 2), jump(pc + 1 + offset)),
        ]

    if op in (59, 61, 76):
        return ['if type(%s) ~= "function" then ITER(R, %d) end' % (reg(a), a + 1), jump(pc + 1 + offset)]

    if op == 58:
        count = aux & 255
        targets = ", ".join(reg(a + 3 + i) for i in range(count))

        return [
            "%s = %s(%s, %s)" % (targets, reg(a), reg(a + 1), reg(a + 2)),
            "if %s ~= nil then %s = %s %s end" % (reg(a + 3), reg(a + 2), reg(a + 3), jump(pc + 1 + offset)),
        ]

    if op == 63:
        if b == 0:
            return ["for i = 1, V.n do R[%d + i] = V[i] end" % a, "top = %d + V.n" % a]

        return ["%s = V[%d]" % (reg(a + i), i + 1) for i in range(b - 1)]

    if op in SKIPPED:
        return []

    state["unknown"].add(op)
    return ['error("unknown op %d")' % op]


GOTO = re.compile("do return ([0-9]+) end")


def inline(blocks, budget=1500):
    table = dict(blocks)
    refs = collections.Counter(int(t) for lines in table.values() for line in lines for t in GOTO.findall(line))
    result = {}
    queue = [1]

    def expand(start, room, depth):
        def swap(match):
            target = int(match.group(1))
            body = table.get(target)

            if body is None or target == 1 or refs[target] != 1 or depth > 60 or len(body) > room[0]:
                queue.append(target)
                return match.group(0)

            room[0] -= len(body)
            return "do " + " ".join(expand(target, room, depth + 1)) + " end"

        return [GOTO.sub(swap, line) for line in table[start]]

    while queue:
        start = queue.pop()

        if start in table and start not in result:
            result[start] = expand(start, [budget], 0)

    return sorted(result.items())


def emit_proto(protos, index, state):
    p = protos[index]
    instructions = decode(p["code"])
    starts = leaders(instructions)
    blocks = []
    current = None

    for position, ins in enumerate(instructions):
        pc, op, c = ins[0], ins[1], ins[4]

        if pc in starts:
            if current is not None:
                current[1].append("do return %d end" % pc)

            current = (pc, [])
            blocks.append(current)

        if current is None:
            continue

        current[1].extend(emit_instruction(protos, p, ins, instructions[position + 1 : position + 257], state))

        if op in (22, 23, 24, 67, 59, 61, 76) or (op == 3 and c):
            current = None

    if current is not None:
        current[1].append("do return -1, 1, 0 end")

    blocks = inline(blocks)
    out = ["do", "local T = table.create(%d)" % len(blocks)]

    for start, lines in blocks:
        out.append("T[%d] = function(R, U, O, V)" % start)
        out.append("local top")
        out.extend(lines)
        out.append("end")

    count = p["nparams"]
    out.append("F[%d] = function(U) return function(...)" % index)
    out.append("local R = table.create(%d)" % (p["maxstack"] + 1))

    if count:
        out.append("%s = ..." % ", ".join(reg(i) for i in range(count)))

    out.append("local V" + (" = table.pack(select(%d, ...))" % (count + 1) if p["vararg"] else ""))
    out.append("local O = {}")
    out.append("local pc, from, to = 1, 1, 0")
    out.append("while pc > 0 do pc, from, to = T[pc](R, U, O, V) end")
    out.append("return unpack(R, from, to)")
    out.append("end end")
    out.append("end")

    return out


PRELUDE = """
local F = {}
local E
local N = {}
local SH = {}
local S, LIMIT, STEP, WINDOW = 0, %d, 5000000, 300000
local unpack = table.unpack
local MARK = math.min(STEP, math.max(LIMIT - WINDOW, 0))
local hist = {}
local PROBE
local function TICK(p, t, R, U)
    local step
    if PROBE then step = PROBE(S, p, t, R, U) end
    if S >= LIMIT then
        local list = {}
        for key, count in pairs(hist) do list[#list + 1] = {key, count} end
        table.sort(list, function(x, y) return x[2] > y[2] end)
        for i = 1, math.min(#list, 25) do print("hot", list[i][1], list[i][2]) end
        print("distinct hot blocks", #list)
        error("loop budget reached", 0)
    end
    if S >= LIMIT - WINDOW then
        local key = "proto " .. p .. " block " .. t
        hist[key] = (hist[key] or 0) + 1
        return
    end
    if not step or step > 1000 then print("tick", S, p, t, os.clock()) end
    MARK = math.min(S + (step or STEP), LIMIT - WINDOW)
end
local NAMES = {}
for _, name in ipairs({"pcall", "xpcall", "error", "setfenv", "getfenv", "getmetatable", "setmetatable", "rawset", "rawget", "rawequal", "type", "typeof", "tostring", "tonumber", "assert", "select", "newproxy"}) do
    if getfenv()[name] then NAMES[getfenv()[name]] = name end
end
for _, lib in ipairs({"debug", "string", "coroutine", "math", "table", "buffer", "bit32", "os", "vector", "utf8"}) do
    for name, f in pairs(getfenv()[lib]) do
        if type(f) == "function" then NAMES[f] = lib .. "." .. name end
    end
end
for _, name in ipairs({"ipairs", "pairs", "next", "unpack", "gcinfo", "loadstring", "require", "print"}) do
    if getfenv()[name] then NAMES[getfenv()[name]] = name end
end
local SEEN, ARMED, TRACED = {}, false, 0
local EARLY, TRACECAP = 3, 20000
local function SHOW(v)
    local t = type(v)
    if t == "string" then return string.format("%%q", v:sub(1, 80)) end
    if t == "number" then return string.format("%%.17g", v) end
    if t == "function" then local n = NAMES[v] or N[v] or (debug.info(v, "s") == "[C]" and tostring(debug.info(v, "n"))) return n and "fn " .. (n:match("[^.]+$") or n) or "luafunc" end
    if t == "table" then return "table#" .. #v end
    if t == "buffer" then return "buffer[" .. buffer.len(v) .. "]" end
    return (tostring(v):gsub("0x%%x+", ""))
end
local function TR(f, ...)
    local name = NAMES[f] or N[f]
    if f == nil then local a = {} for i = 1, select("#", ...) do a[i] = SHOW((select(i, ...))) end print("nilcall " .. table.concat(a, ", ")) end
    local real = SH[f] or f
    if not name and type(f) == "function" and debug.info(f, "l") ~= 1 and debug.info(f, "s") ~= "[C]" then name = "mock " .. tostring(debug.info(f, "n")) .. ":" .. tostring(debug.info(f, "l")) end
    f = real
    if not name and type(f) == "function" and debug.info(f, "s") == "[C]" then name = debug.info(f, "n") end
    if not name or name == "" then return f(...) end
    name = name:match("[^.]+$") or name
    local count = (SEEN[name] or 0) + 1
    SEEN[name] = count
    if select("#", ...) > 0 and (...) == "Path2D" then ARMED = true end
    if TRACED > TRACECAP or (count > EARLY and not ARMED) then return f(...) end
    if ARMED and count > 400 then return f(...) end
    TRACED += 1
    local args = {}
    for i = 1, math.min(select("#", ...), 6) do args[i] = SHOW((select(i, ...))) end
    local r = table.pack(f(...))
    local out = {}
    for i = 1, math.min(r.n, 3) do out[i] = SHOW(r[i]) end
    print((("call " .. name .. " " .. count .. " (" .. table.concat(args, ", ") .. ") -> " .. table.concat(out, ", ")):gsub("[
]", " ")))
    return table.unpack(r, 1, r.n)
end
local function OPEN(O, R, i)
    local c = O[i]
    if not c or c.R ~= R then
        c = {R = R, i = i}
        O[i] = c
    end
    return c
end
local function CLOSE(O, from)
    for i, c in pairs(O) do
        if i >= from then
            c.v = c.R[c.i]
            c.R = nil
            O[i] = nil
        end
    end
end
local function STORE(R, a, ...)
    local n = select("#", ...)
    local t = {...}
    for i = 1, n do
        R[a + i] = t[i]
    end
    return a + n
end
local function ITER(R, i)
    local value = R[i]
    local meta = getmetatable(value)
    if type(meta) == "table" and meta.__iter then
        R[i], R[i + 1], R[i + 2] = meta.__iter(value)
    else
        R[i], R[i + 1], R[i + 2] = next, value, nil
    end
end
"""


def transpile(data, limit=50000000, trace=False):
    protos, main = parse(data)
    state = {"unknown": set(), "trace": trace}
    out = [PRELUDE % limit]

    for index in range(len(protos)):
        state["proto"] = index
        out.extend(emit_proto(protos, index, state))

    out.append(
        "local function build(env, internal) internal = internal or {} E = env N = internal.__names or {} SH = internal.__shims or SH PROBE = internal.__probe return F[%d]({}) end"
        % main
    )

    pieces = [line.strip() for chunk in out for line in chunk.splitlines() if line.strip()]
    return " ".join(pieces), len(protos), state["unknown"]


if __name__ == "__main__":
    text, count, unknown = transpile(Path(sys.argv[1]).read_bytes())
    Path(sys.argv[2]).write_text(text, encoding="utf-8")
    print(count, "protos, unknown ops:", sorted(unknown))