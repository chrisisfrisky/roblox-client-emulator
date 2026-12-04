import argparse
import re
import subprocess
import sys
from pathlib import Path

sys.path[:0] = [str(Path(__file__).resolve().parent.parent / name) for name in (".",)]
import transpile

HERE = Path(__file__).resolve().parent.parent


def main():
    parser = argparse.ArgumentParser(
        description="log the virtual machine pc and opcode inside an obfuscator's dispatch block"
    )

    parser.add_argument("script")
    parser.add_argument("proto", type=int)
    parser.add_argument("block", type=int)
    parser.add_argument("--after", type=int, default=2000000, help="dispatches to skip before recording")
    parser.add_argument("--count", type=int, default=4000)
    parser.add_argument("--watch", type=int, default=0)
    args, rest = parser.parse_known_args()
    data = Path(args.script).read_bytes()
    code, count, unknown = transpile.transpile(data, 10**12)
    protos, main_index = transpile.parse(data)
    body = "\n".join(transpile.emit_proto(protos, args.proto, {"unknown": set(), "trace": False, "proto": args.proto}))
    start = body.index("T[%d] = function" % args.block)
    fetch = re.search(r"R\[(\d+)\] = R\[(\d+)\]\[R\[(\d+)\]\]", body[start:])
    op, table, pc = fetch.group(1), fetch.group(2), fetch.group(3)
    old = " ".join(l.strip() for l in body[start : start + fetch.end() + 1].splitlines() if l.strip())
    assert old.rstrip() in code, "fetch not found"
    code = code.replace(old.rstrip(), old.rstrip() + " VMSTEP(R[%s], R[%s], R)" % (pc, op), 1)
    watch = ""

    if args.watch:
        watch = (
            "if pc == %d then hits.n = (hits.n or 0) + 1 if hits.n <= 6 or hits.n %% 2000 == 0 then local t = {} for i = 1, 120 do local v = R[i] if type(v) == 'number' then t[#t + 1] = i .. '=' .. string.format('%%.17g', v) elseif v ~= nil then t[#t + 1] = i .. '=' .. type(v) .. (type(v) == 'buffer' and buffer.len(v) or type(v) == 'table' and ('#' .. #v) or '') end end __emit('W ' .. hits.n .. ' ' .. table.concat(t, ' ')) local u = {} local vr = R[19] for i = 0, 60 do local v = vr[i] if v ~= nil then local d = type(v) if d == 'number' then d = string.format('%%.17g', v) elseif d == 'string' then d = string.format('%%q', v:sub(1, 30)) elseif d == 'function' then d = 'fn:' .. tostring(debug.info(v, 'n')) .. ':' .. debug.info(v, 's'):sub(-12) elseif d == 'buffer' then d = 'buf' .. buffer.len(v) elseif d == 'table' then d = 'table#' .. #v else d = d .. ':' .. tostring(v) end u[#u + 1] = i .. '=' .. d end end __emit('V ' .. hits.n .. ' ' .. table.concat(u, ' ')) end if hits.n > 100000000 then error('VMTRACE done', 0) end end do return end "
            % args.watch
        )

    source = (
        "local seen, first = 0, {} local hits, order = {}, {} "
        "local function VMSTEP(pc, op, R) seen += 1 "
        "if seen %% 1000000 == 0 then __emit('dispatch ' .. seen .. ' pc ' .. tostring(pc)) end "
        "if seen < %d then return end @@WATCH@@"
        "local key = tostring(pc) .. ':' .. tostring(op) "
        "if not hits[key] then hits[key] = 0 order[#order + 1] = key end hits[key] += 1 "
        "if seen == %d then table.sort(order, function(a, b) return tonumber(a:match('^%%d+')) < tonumber(b:match('^%%d+')) end) "
        "__emit('distinct vm instructions ' .. #order) for i = 1, math.min(#order, 400) do __emit('vm ' .. order[i] .. ' x' .. hits[order[i]]) end error('VMTRACE done', 0) end end "
        % (args.after, args.after + args.count)
    ).replace("@@WATCH@@", watch)

    out = HERE / "_work" / "vmtrace.luau"
    out.write_text(source + code + " build(getfenv(), {})()", encoding="utf-8")
    subprocess.run([sys.executable, str(HERE / "run.py"), str(out), "--name", "vmtrace", *rest])


if __name__ == "__main__":
    main()