#include "lobject.h"
#include "lstate.h"
#include "ltm.h"
#include "ltable.h"
#include "ldebug.h"
#include "Luau/Bytecode.h"
#include <unordered_map>
#include <math.h>

static std::string eventMark;
static bool watching = false;
static std::unordered_set<std::string> watched;
static std::unordered_map<std::string, bool> forced;

struct Seen
{
    int id;
    long long hits;
};

static std::unordered_map<std::string, Seen> seen;
static std::unordered_map<std::string, int> perSite;
static int perLevel[3] = {0, 0, 0};
static const int LEVEL_LIMIT[3] = {600, 2500, 2000};
static std::unordered_map<std::string, long long> caughtErrors;

static void countEvent(lua_State* L, bool fromHook);
static bool profiling = false;
static void profileStep(lua_State* L, Proto* p, Instruction* at, int code, StkId base);
static lua_State* watchL = nullptr;

static void emitEvent(const std::string& json)
{
    fwrite(eventMark.data(), 1, eventMark.size(), stdout);
    fwrite(json.data(), 1, json.size(), stdout);
    fputc('\n', stdout);
    fflush(stdout);
    countEvent(watchL, true);
}

static bool isScriptProto(const Proto* p);
#include "calllog.h"

static std::string jsonText(const char* s, size_t n, size_t limit = 160)
{
    std::string out = "\"";

    for (size_t i = 0; i < n && i < limit; i++)
    {
        unsigned char c = s[i];

        if (c == '"' || c == '\\')
        {
            out += '\\';
            out += (char)c;
        }
        else if (c < 32 || c == 127)
        {
            char escape[8];
            snprintf(escape, sizeof escape, "\\u%04x", c);
            out += escape;
        }
        else
            out += (char)c;
    }

    if (n > limit)
        out += "...";

    return out + "\"";
}

static std::string showNumber(double v)
{
    char text[40];

    if (v == (double)(long long)v && fabs(v) < 1e15)
        snprintf(text, sizeof text, "%lld", (long long)v);
    else
        snprintf(text, sizeof text, "%.17g", v);

    return text;
}

static std::string showValue(lua_State* L, const TValue* v)
{
    switch (ttype(v))
    {

    case LUA_TNIL:
        return "nil";

    case LUA_TBOOLEAN:
        return bvalue(v) ? "true" : "false";

    case LUA_TNUMBER:
        return showNumber(nvalue(v));

    case LUA_TSTRING:
    {
        TString* s = tsvalue(v);
        size_t n = s->len;

        return "\"" + std::string(getstr(s), n < 120 ? n : 120) + (n < 120 ? "\"" : "...\"");
    }

    case LUA_TVECTOR:
    {
        const float* f = vvalue(v);
        return "vector(" + showNumber(f[0]) + ", " + showNumber(f[1]) + ", " + showNumber(f[2]) + ")";
    }

    default:
        return luaT_objtypename(L, v);
    }
}

static bool isScriptProto(const Proto* p)
{
    static std::unordered_map<const Proto*, bool> known;
    auto found = known.find(p);

    if (found != known.end())
        return found->second;

    const char* source = p->source ? getstr(p->source) : "";

    if (*source == '=' || *source == '@')
        source++;

    bool script = !internalSource(source);
    known[p] = script;

    return script;
}

static std::string siteOf(const Proto* p, int pc)
{
    const char* source = p->source ? getstr(p->source) : "?";

    if (*source == '=' || *source == '@')
        source++;

    return std::string(source) + "|" + std::to_string(p->bytecodeid) + "|" + std::to_string(pc);
}

static int compare(const TValue* a, const TValue* b, int op)
{
    if (op == 0)
        return luaO_rawequalObj(a, b) ? 1 : 0;

    if (ttisnumber(a) && ttisnumber(b))
        return op == 1 ? nvalue(a) < nvalue(b) : nvalue(a) <= nvalue(b);

    if (ttisstring(a) && ttisstring(b))
    {
        TString *x = tsvalue(a), *y = tsvalue(b);
        int c = memcmp(getstr(x), getstr(y), x->len < y->len ? x->len : y->len);

        if (c == 0)
            c = x->len < y->len ? -1 : x->len > y->len ? 1 : 0;

        return op == 1 ? c < 0 : c <= 0;
    }

    return -1;
}

static int levelOf(const TValue* a, const TValue* b, const std::string& left, const std::string& right)
{
    if (watched.count(left) || watched.count(right))
        return 2;

    if (ttisnil(a) || ttisnil(b))
        return 0;

    if ((ttisstring(a) && tsvalue(a)->len > 0) || (ttisstring(b) && tsvalue(b)->len > 0))
        return 1;

    if ((ttisnumber(a) && fabs(nvalue(a)) >= 1000) || (ttisnumber(b) && fabs(nvalue(b)) >= 1000))
        return 1;

    return 0;
}

static void record(const Proto* p, int pc, const std::string& site, const char* op, const std::string& left,
                   const std::string& right, int result, int level, bool was_forced)
{
    std::string key = site + '\1' + op + '\1' + left + '\1' + right;
    auto found = seen.find(key);

    if (found != seen.end())
    {
        found->second.hits++;
        return;
    }

    if (perLevel[level] >= LEVEL_LIMIT[level] || (level < 2 && perSite[site] >= 8))
        return;

    perLevel[level]++;
    perSite[site]++;
    int id = (int)seen.size() + 1;
    seen[key] = {id, 1};

    std::string json = "{\"k\":\"check\",\"id\":" + std::to_string(id) +
                       ",\"site\":" + jsonText(site.data(), site.size(), 300) +
                       ",\"line\":" + std::to_string(luaG_getline(const_cast<Proto*>(p), pc)) + ",\"op\":\"" + op +
                       "\",\"a\":" + jsonText(left.data(), left.size()) +
                       ",\"b\":" + jsonText(right.data(), right.size()) + ",\"r\":" +
                       (result < 0 ? "null"
                        : result   ? "true"
                                   : "false") +
                       ",\"level\":" + std::to_string(level) + (was_forced ? ",\"forced\":true" : "") + "}";

    emitEvent(json);
}

static void step(lua_State* L, lua_Debug* ar)
{
    watchL = L;
    CallInfo* ci = L->ci;

    if (!ttisfunction(ci->func) || clvalue(ci->func)->isC)
        return;

    Proto* p = clvalue(ci->func)->l.p;
    Instruction* at = const_cast<Instruction*>(ci->savedpc) - 1;

    if (at < p->code || at >= p->code + p->sizecode)
        return;

    Instruction insn = *at;
    int code = LUAU_INSN_OP(insn);
    StkId base = L->base;

    if (profiling)
        profileStep(L, p, at, code, base);

    if (callLog && isScriptProto(p))
        callStep(L, p, at, insn, base);

    if (!watching)
        return;

    switch (code)
    {

    case LOP_JUMPIFEQ:
    case LOP_JUMPIFNOTEQ:
    case LOP_JUMPIFLT:
    case LOP_JUMPIFNOTLT:
    case LOP_JUMPIFLE:
    case LOP_JUMPIFNOTLE:
    case LOP_JUMPXEQKNIL:
    case LOP_JUMPXEQKB:
    case LOP_JUMPXEQKN:

    case LOP_JUMPXEQKS:
    {
        if (!isScriptProto(p))
            return;

        uint32_t aux = at[1];
        const TValue* a = base + LUAU_INSN_A(insn);
        const TValue* b;
        TValue constant;
        int kind = 0;
        bool jumpsWhenTrue = true;

        if (code == LOP_JUMPXEQKNIL)
        {
            setnilvalue(&constant);
            b = &constant;
            jumpsWhenTrue = !(aux >> 31);
        }
        else if (code == LOP_JUMPXEQKB)
        {
            setbvalue(&constant, aux & 1);
            b = &constant;
            jumpsWhenTrue = !(aux >> 31);
        }
        else if (code == LOP_JUMPXEQKN || code == LOP_JUMPXEQKS)
        {
            b = &p->k[aux & 0xffffff];
            jumpsWhenTrue = !(aux >> 31);
        }
        else
        {
            b = base + (aux & 0xff);

            kind = (code == LOP_JUMPIFLT || code == LOP_JUMPIFNOTLT)   ? 1
                   : (code == LOP_JUMPIFLE || code == LOP_JUMPIFNOTLE) ? 2
                                                                       : 0;

            jumpsWhenTrue = code == LOP_JUMPIFEQ || code == LOP_JUMPIFLT || code == LOP_JUMPIFLE;
        }

        int pc = int(at - p->code);
        std::string site = siteOf(p, pc);
        std::string left = showValue(L, a), right = showValue(L, b);
        int result = compare(a, b, kind);
        auto force = forced.find(site);

        if (force != forced.end())
            result = force->second ? 1 : 0;

        record(p, pc, site,
               kind == 0   ? "=="
               : kind == 1 ? "<"
                           : "<=",
               left, right, result, levelOf(a, b, left, right), force != forced.end());

        if (force != forced.end())
        {
            int offset = (force->second == jumpsWhenTrue) ? LUAU_INSN_D(insn) : 1;
            *at = uint32_t(LOP_JUMP) | (uint32_t(uint16_t(offset)) << 16);
        }

        return;
    }

    case LOP_GETTABLE:

    case LOP_GETTABLEKS:
    {
        if (watched.empty() || !isScriptProto(p))
            return;

        const TValue* t = base + LUAU_INSN_B(insn);
        const TValue* key = code == LOP_GETTABLE ? base + LUAU_INSN_C(insn) : &p->k[at[1] & 0xffffff];

        if (!ttistable(t) || (!ttisstring(key) && !ttisnumber(key)))
            return;

        std::string shown = showValue(L, key);

        if (!watched.count(shown))
            return;

        const TValue* found = luaH_get(hvalue(t), key);
        int pc = int(at - p->code);
        record(p, pc, siteOf(p, pc), "lookup", shown, showValue(L, found), ttisnil(found) ? 0 : 1, 2, false);

        return;
    }

    case LOP_CALL:
    {
        int args = LUAU_INSN_B(insn) - 1;

        if (watched.empty() || args < 1 || !isScriptProto(p))
            return;

        const TValue* f = base + LUAU_INSN_A(insn);

        if (!ttisfunction(f) || !clvalue(f)->isC || !clvalue(f)->c.debugname)
            return;

        const char* name = getstr(clvalue(f)->c.debugname);

        if (strcmp(name, "find") && strcmp(name, "match") && strcmp(name, "rawequal"))
            return;

        for (int i = 1; i <= args && i <= 4; i++)
        {
            std::string shown = showValue(L, f + i);

            if (watched.count(shown))
            {
                int pc = int(at - p->code);
                record(p, pc, siteOf(p, pc), "passed to", shown, name, -1, 2, false);

                return;
            }
        }

        return;
    }

    default:
        return;
    }
}

static void caught(lua_State* L)
{
    if (lua_type(L, -1) != LUA_TSTRING)
        return;

    size_t n = 0;
    const char* text = lua_tolstring(L, -1, &n);
    std::string key(text, n < 300 ? n : 300);

    if (caughtErrors[key]++ == 0 && caughtErrors.size() <= 500)
        emitEvent("{\"k\":\"caught\",\"text\":" + jsonText(text, n, 300) + "}");
}

static void singleStepNewThreads(lua_State* parent, lua_State* L)
{
    if (parent && (watching || profiling || callLog))
        lua_singlestep(L, 1);
}

static std::string renderWatched(lua_State* L, int index)
{
    if (lua_type(L, index) == LUA_TNUMBER)
        return showNumber(lua_tonumber(L, index));

    size_t n = 0;
    const char* s = luaL_checklstring(L, index, &n);

    return "\"" + std::string(s, n < 120 ? n : 120) + (n < 120 ? "\"" : "...\"");
}

static int host_watch(lua_State* L)
{
    size_t n = 0;
    const char* mark = luaL_checklstring(L, 1, &n);
    eventMark.assign(mark, n);
    luaL_checktype(L, 2, LUA_TTABLE);
    luaL_checktype(L, 3, LUA_TTABLE);

    for (int i = 1;; i++)
    {
        lua_rawgeti(L, 2, i);

        if (lua_isnil(L, -1))
        {
            lua_pop(L, 1);
            break;
        }

        watched.insert(renderWatched(L, -1));
        lua_pop(L, 1);
    }

    lua_pushnil(L);

    while (lua_next(L, 3))
    {
        forced[luaL_checkstring(L, -2)] = lua_toboolean(L, -1) != 0;
        lua_pop(L, 1);
    }

    watching = true;
    lua_callbacks(L)->debugstep = step;
    lua_callbacks(L)->userthread = singleStepNewThreads;

    return 0;
}

static int host_watchreport(lua_State* L)
{
    std::string json = "{\"k\":\"checkhits\",\"hits\":{";
    bool first = true;

    for (auto& item : seen)
        if (item.second.hits > 1)
        {
            json += (first ? "\"" : ",\"") + std::to_string(item.second.id) + "\":" + std::to_string(item.second.hits);
            first = false;
        }

    if (watching)
        emitEvent(json + "}}");

    return 0;
}