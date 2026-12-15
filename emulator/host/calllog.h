#pragma once

#include <stdlib.h>
#include <map>
#include <vector>
#include "lstring.h"

static FILE* callLog = nullptr;
static std::unordered_map<lua_CFunction, std::string> logLibraries;
static std::map<std::string, long long> callCounts;
static std::unordered_map<std::string, std::unordered_set<std::string>> callSeen;
static long long callIndex = 0;
static const size_t CALL_KEEP = 300;
static FILE* bufferLog = nullptr;
static long long traceFrom = 0;
static long long traceTo = -1;

struct Pending
{
    const Instruction* next;
    std::string name;
    std::string args;
    long long index;
    int reg;
    int results;
    std::vector<double> numbers;
    const void* buffer = nullptr;
};

static std::unordered_map<const CallInfo*, Pending> pendingCalls;

static std::string callValue(const TValue* v)
{
    switch (ttype(v))
    {
    case LUA_TNIL:
        return "[\"nil\"]";
    case LUA_TBOOLEAN:
        return bvalue(v) ? "[\"b\",true]" : "[\"b\",false]";
    case LUA_TNUMBER:
    {
        char text[48];
        snprintf(text, sizeof text, "[\"n\",\"%.17g\"]", nvalue(v));
        return text;
    }
    case LUA_TSTRING:
    {
        TString* s = tsvalue(v);
        static const char* digits = "0123456789abcdef";
        std::string hex;

        for (size_t i = 0; i < s->len && i < 200; i++)
        {
            unsigned char c = getstr(s)[i];
            hex += digits[c >> 4];
            hex += digits[c & 15];
        }

        return "[\"s\",\"" + hex + "\"," + std::to_string(s->len) + "]";
    }
    case LUA_TBUFFER:
        return "[\"buffer\"," + std::to_string(bufvalue(v)->len) + "]";
    case LUA_TVECTOR:
        return "[\"vector\"]";
    case LUA_TTABLE:
        return "[\"table\"]";
    case LUA_TFUNCTION:
    {
        Closure* cl = clvalue(v);
        std::string own = cl->isC ? (cl->c.debugname ? getstr(cl->c.debugname) : "?")
                                  : (cl->l.p->debugname ? getstr(cl->l.p->debugname) : "") + std::string("@") +
                                        std::to_string(cl->l.p->linedefined) + (isScriptProto(cl->l.p) ? "" : " emulator");

        for (char& c : own)
            if (c == '"' || c == '\\' || (unsigned char)c < 32)
                c = '_';

        char id[32];
        snprintf(id, sizeof id, " %p", (const void*)cl);
        return "[\"function\",\"" + own + (cl->isC ? " C" : " L") + id + "\"]";
    }
    case LUA_TTHREAD:
        return "[\"thread\"]";
    default:
        return "[\"userdata\"]";
    }
}

static void perturb(lua_State* L, const std::string& name, StkId first, int count)
{
    static const char* target = getenv("EMU_PERTURB");

    if (!target || name != target)
        return;

    for (int i = 0; i < count && i < 8; i++)
    {
        TValue* v = first + i;

        if (ttisnumber(v))
        {
            setnvalue(v, nvalue(v) + 1);
        }
        else if (ttisboolean(v))
        {
            setbvalue(v, !bvalue(v));
        }
        else if (ttisstring(v))
        {
            std::string changed(getstr(tsvalue(v)), tsvalue(v)->len);
            changed += 'x';
            setsvalue(L, v, luaS_newlstr(L, changed.data(), changed.size()));
        }
    }
}

struct Origin
{
    long long index;
    std::string name;
    double args[5];
    int count;
};

static std::unordered_map<double, Origin> origins;

static void printOrigin(double value, int depth, std::unordered_set<double>& done, int& budget)
{
    if (budget <= 0 || depth > 14)
        return;

    auto found = origins.find(value);
    fprintf(callLog, "{\"origin\":%d,\"v\":\"%.17g\"", depth, value);

    if (found == origins.end() || !done.insert(value).second)
    {
        fprintf(callLog, ",\"from\":\"%s\"}\n", found == origins.end() ? "not a call result" : "seen");
        return;
    }

    Origin o = found->second;
    budget--;
    fprintf(callLog, ",\"from\":\"%s\",\"i\":%lld,\"a\":[", o.name.c_str(), o.index);

    for (int k = 0; k < o.count; k++)
        fprintf(callLog, "%s\"%.17g\"", k ? "," : "", o.args[k]);

    fprintf(callLog, "]}\n");

    for (int k = 0; k < o.count; k++)
        if (fabs(o.args[k]) > 65535)
            printOrigin(o.args[k], depth + 1, done, budget);
}

static void traceCall(const Pending& call, const std::string& results, const TValue* first, int count)
{
    if (call.index >= traceFrom && call.index <= traceTo)
    {
        fprintf(callLog, "{\"t\":%lld,\"f\":\"%s\",\"n\":[", call.index, call.name.c_str());

        for (size_t k = 0; k < call.numbers.size(); k++)
            fprintf(callLog, "%s\"%.17g\"", k ? "," : "", call.numbers[k]);

        fprintf(callLog, "],\"r\":[%s],\"b\":\"%p\"}\n", results.c_str(), call.buffer);
    }

    if (!bufferLog || !call.buffer)
        return;

    fprintf(bufferLog, "%lld %s %p", call.index, call.name.c_str(), call.buffer);

    for (double n : call.numbers)
        fprintf(bufferLog, " %.17g", n);

    if (count >= 1 && ttisnumber(first))
        fprintf(bufferLog, " = %.17g", nvalue(first));

    fputc('\n', bufferLog);
}

static void writeCall(const Pending& call, const std::string& results, bool returned)
{
    std::string key = call.args + results;
    auto& seenKeys = callSeen[call.name];

    if (call.name.rfind("op.", 0) == 0 || seenKeys.size() >= (call.name.rfind("get.", 0) == 0 ? 20000 : CALL_KEEP) || !seenKeys.insert(key).second)
        return;

    fprintf(callLog, "{\"i\":%lld,\"f\":\"%s\",\"a\":[%s],\"r\":[%s],\"ok\":%s}\n", call.index, call.name.c_str(),
            call.args.c_str(), results.c_str(), returned ? "true" : "false");
    fflush(callLog);
}

static void callStep(lua_State* L, Proto* p, Instruction* at, Instruction insn, StkId base)
{
    auto pending = pendingCalls.find(L->ci);

    if (pending != pendingCalls.end())
    {
        Pending call = pending->second;
        pendingCalls.erase(pending);

        if (call.next == at)
        {
            StkId first = base + call.reg;
            int count = call.results >= 0 ? call.results : int(L->top - first);
            perturb(L, call.name, first, count);

            if (count >= 1 && ttisnumber(first) && nvalue(first) > 65535)
            {
                Origin o = {call.index, call.name, {0}, 0};

                for (int k = 0; k < call.numbers.size() && k < 5; k++)
                    o.args[o.count++] = call.numbers[k];

                bool same = false;

                for (int k = 0; k < o.count; k++)
                    same = same || o.args[k] == nvalue(first);

                if (!same)
                    origins[nvalue(first)] = o;
            }
            std::string results;

            for (int i = 0; i < count && i < 8; i++)
                results += (i ? "," : "") + callValue(first + i);

            traceCall(call, results, first, count);
            writeCall(call, results, true);
        }
        else
            writeCall(call, "", false);
    }

    {
        int code = LUAU_INSN_OP(insn);
        bool named = code == LOP_GETTABLEKS || code == LOP_GETUDATAKS;

        if (named || code == LOP_GETTABLE || code == LOP_LENGTH || code == LOP_GETTABLEN)
        {
            const TValue* t = base + LUAU_INSN_B(insn);

            if (ttisuserdata(t) || ttisvector(t))
            {
                std::string kind = "vector";

                if (ttisuserdata(t))
                {
                    kind = "userdata";

                    if (LuaTable* mt = uvalue(t)->metatable)
                    {
                        const TValue* type = luaH_getstr(mt, luaS_newliteral(L, "__type"));

                        if (ttisstring(type))
                            kind = getstr(tsvalue(type));
                    }
                }

                std::string key = "[\"nil\"]";

                if (named)
                    key = callValue(&p->k[at[1] & 0xffffff]);
                else if (code == LOP_GETTABLE)
                    key = callValue(base + LUAU_INSN_C(insn));
                else if (code == LOP_GETTABLEN)
                    key = "[\"n\",\"" + std::to_string(LUAU_INSN_C(insn) + 1) + "\"]";

                pendingCalls[L->ci] = {at + (named ? 2 : 1), (code == LOP_LENGTH ? "len." : "get.") + kind, key, ++callIndex, int(LUAU_INSN_A(insn)), 1, {}};
                return;
            }
        }

        if (code == LOP_JUMPIFEQ || code == LOP_JUMPIFNOTEQ)
        {
            const TValue* left = base + LUAU_INSN_A(insn);
            const TValue* right = base + (at[1] & 0xff);

            if (ttisuserdata(left) || ttisuserdata(right) || ttisvector(left) || ttisvector(right))
            {
                Pending compare = {nullptr, "cmp.eq", callValue(left) + "," + callValue(right), ++callIndex, 0, 0, {}};
                writeCall(compare, "", true);
                return;
            }
        }
    }

    {
        const char* op = nullptr;
        bool constant = false;
        int code = LUAU_INSN_OP(insn);

        switch (code)
        {
        case LOP_ADD: op = "op.add"; break;
        case LOP_SUB: op = "op.sub"; break;
        case LOP_MUL: op = "op.mul"; break;
        case LOP_DIV: op = "op.div"; break;
        case LOP_MOD: op = "op.mod"; break;
        case LOP_POW: op = "op.pow"; break;
        case LOP_IDIV: op = "op.idiv"; break;
        case LOP_ADDK: op = "op.add"; constant = true; break;
        case LOP_SUBK: op = "op.sub"; constant = true; break;
        case LOP_MULK: op = "op.mul"; constant = true; break;
        case LOP_DIVK: op = "op.div"; constant = true; break;
        case LOP_MODK: op = "op.mod"; constant = true; break;
        case LOP_POWK: op = "op.pow"; constant = true; break;
        case LOP_IDIVK: op = "op.idiv"; constant = true; break;
        default: break;
        }

        if (op)
        {
            const TValue* left = base + LUAU_INSN_B(insn);
            const TValue* right = constant ? &p->k[LUAU_INSN_C(insn)] : base + LUAU_INSN_C(insn);

            if (ttisnumber(left) && ttisnumber(right))
                pendingCalls[L->ci] = {at + 1, op, "", ++callIndex, int(LUAU_INSN_A(insn)), 1, {nvalue(left), nvalue(right)}};

            return;
        }
    }

    if (LUAU_INSN_OP(insn) != LOP_CALL && LUAU_INSN_OP(insn) != LOP_CALLFB)
        return;

    StkId function = base + LUAU_INSN_A(insn);

    if (!ttisfunction(function) || !clvalue(function)->isC)
        return;

    Closure* cl = clvalue(function);
    auto known = logLibraries.find(cl->c.f);
    std::string own = cl->c.debugname ? getstr(cl->c.debugname) : "?";
    std::string name = known != logLibraries.end() ? known->second : "env." + own;

    if (known != logLibraries.end() && name.substr(name.find('.') + 1) != own)
        name += "/" + own;

    for (char& c : name)
        if (c == '"' || c == '\\' || (unsigned char)c < 32)
            c = '_';

    callCounts[name]++;
    int args = LUAU_INSN_B(insn) ? LUAU_INSN_B(insn) - 1 : int(L->top - function - 1);
    std::string list;

    for (int i = 0; i < args && i < 8; i++)
        list += (i ? "," : "") + callValue(function + 1 + i);

    pendingCalls[L->ci] = {at + (LUAU_INSN_OP(insn) == LOP_CALLFB ? 2 : 1), name, list, ++callIndex, int(LUAU_INSN_A(insn)), int(LUAU_INSN_C(insn)) - 1};

    if (args >= 1 && ttisbuffer(function + 1))
        pendingCalls[L->ci].buffer = bufvalue(function + 1);

    for (int k = 0; k < args && k < 5; k++)
        if (ttisnumber(function + 1 + k))
            pendingCalls[L->ci].numbers.push_back(nvalue(function + 1 + k));

    if (name == "table.create" && args >= 1 && ttisnumber(function + 1) && nvalue(function + 1) > 1e5)
    {
        std::unordered_set<double> done;
        int budget = 200;
        printOrigin(nvalue(function + 1), 0, done, budget);
        fflush(callLog);
    }
}

static void callReport()
{
    if (!callLog)
        return;

    for (auto& item : pendingCalls)
        writeCall(item.second, "", false);

    for (auto& item : callCounts)
        fprintf(callLog, "{\"count\":\"%s\",\"n\":%lld}\n", item.first.c_str(), item.second);

    fclose(callLog);
    callLog = nullptr;

    if (bufferLog)
        fclose(bufferLog);
}

static void callLogStart(lua_State* L, const char* path)
{
    callLog = fopen(path, "wb");

    if (!callLog)
        return;

    static const char* libraries[] = {"_G", "string", "math", "table", "bit32", "buffer", "utf8", "coroutine", "os", "debug", "vector"};

    for (const char* library : libraries)
    {
        lua_getglobal(L, library);

        if (lua_istable(L, -1))
        {
            lua_pushnil(L);

            while (lua_next(L, -2))
            {
                if (lua_type(L, -2) == LUA_TSTRING && lua_iscfunction(L, -1))
                {
                    const TValue* v = L->top - 1;
                    std::string name = lua_tostring(L, -2);
                    logLibraries[clvalue(v)->c.f] = strcmp(library, "_G") ? std::string(library) + "." + name : name;
                }

                lua_pop(L, 1);
            }
        }

        lua_pop(L, 1);
    }

    if (const char* buffers = getenv("EMU_BUFLOG"))
        bufferLog = fopen(buffers, "wb");

    if (const char* window = getenv("EMU_TRACE"))
        sscanf(window, "%lld,%lld", &traceFrom, &traceTo);

    atexit(callReport);
}
