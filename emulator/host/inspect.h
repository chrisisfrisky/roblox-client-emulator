#pragma once

#include "lapi.h"

static long long inspectAt = 0;
static long long eventsWritten = 0;
static std::string inspectMark;
static std::unordered_map<const void*, int> inspectIds;
static int describeRef = 0;
static bool canDescribe = false;

static int inspectId(const void* p)
{
    auto found = inspectIds.find(p);

    if (found != inspectIds.end())
        return found->second;

    int id = (int)inspectIds.size() + 1;
    inspectIds[p] = id;

    return id;
}

static std::string inspectValue(lua_State* L, const TValue* v)
{
    switch (ttype(v))
    {

    case LUA_TTABLE:
        return "table#" + std::to_string(inspectId(hvalue(v))) + " (" + std::to_string(luaH_getn(hvalue(v))) +
               " in array part)";

    case LUA_TFUNCTION:
    {
        Closure* cl = clvalue(v);

        if (cl->isC)
            return "function#" + std::to_string(inspectId(cl)) + " " +
                   (cl->c.debugname ? getstr(cl->c.debugname) : "builtin");

        const Proto* p = cl->l.p;

        return "function#" + std::to_string(inspectId(cl)) + " proto " + std::to_string(p->bytecodeid) +
               (p->debugname ? std::string(" ") + getstr(p->debugname) : "");
    }

    case LUA_TBUFFER:
    {
        Buffer* b = bufvalue(v);
        std::string hex;
        static const char* digits = "0123456789abcdef";

        for (unsigned i = 0; i < b->len && i < 32; i++)
        {
            unsigned char c = (unsigned char)b->data[i];
            hex += digits[c >> 4];
            hex += digits[c & 15];
        }

        return "buffer#" + std::to_string(inspectId(b)) + "[" + std::to_string(b->len) + "] " + hex;
    }

    case LUA_TUSERDATA:
    {
        std::string name = std::string(luaT_objtypename(L, v)) + "#" + std::to_string(inspectId(gcvalue(v)));

        if (canDescribe && describeRef && lua_checkstack(L, 3))
        {
            lua_getref(L, describeRef);
            luaA_pushvalue(L, v);

            if (lua_pcall(L, 1, 1, 0) == 0 && lua_isstring(L, -1))
                name += " " + std::string(lua_tostring(L, -1));

            lua_pop(L, 1);
        }

        return name;
    }

    case LUA_TTHREAD:
        return std::string(luaT_objtypename(L, v)) + "#" + std::to_string(inspectId(gcvalue(v)));

    default:
        return showValue(L, v);
    }
}

static void inspectList(std::string& out, lua_State* L, const TValue* from, int count, int limit)
{
    out += "[";

    for (int i = 0; i < count && i < limit; i++)
    {
        std::string text = inspectValue(L, from + i);

        if (i)
            out += ",";

        out += jsonText(text.data(), text.size(), 400);
    }

    out += "]";
}

static void inspectNow(lua_State* L)
{
    std::string json = "{\"k\":\"inspect\",\"at\":" + std::to_string(inspectAt) + ",\"frames\":[";
    int frames = 0;

    for (CallInfo* ci = L->ci; ci > L->base_ci && frames < 12; ci--)
    {
        if (!ttisfunction(ci->func) || clvalue(ci->func)->isC)
            continue;

        Closure* cl = clvalue(ci->func);
        Proto* p = cl->l.p;
        const char* source = p->source ? getstr(p->source) : "?";

        if (*source == '=' || *source == '@')
            source++;

        if (engineSource(source))
            continue;

        int pc = pcRel(ci->savedpc, p);
        std::string site = siteOf(p, pc);

        if (frames++)
            json += ",";

        json += "{\"site\":" + jsonText(site.data(), site.size(), 300) +
                ",\"line\":" + std::to_string(luaG_getline(p, pc)) + ",\"name\":" +
                (p->debugname ? jsonText(getstr(p->debugname), p->debugname->len) : std::string("null")) +
                ",\"params\":" + std::to_string(p->numparams) + ",\"registers\":";

        int registers = (int)(ci->top - ci->base);

        if (registers > p->maxstacksize)
            registers = p->maxstacksize;

        inspectList(json, L, ci->base, registers < 0 ? 0 : registers, 256);
        json += ",\"upvalues\":[";

        for (int i = 0; i < cl->nupvalues; i++)
        {
            const TValue* ref = &cl->l.uprefs[i];
            const TValue* value = ttisupval(ref) ? upvalue(ref)->v : ref;
            std::string text = inspectValue(L, value);

            if (i)
                json += ",";

            json += jsonText(text.data(), text.size(), 400);
        }

        json += "],\"constants\":";
        inspectList(json, L, p->k, p->sizek, 400);
        json += ",\"constant_count\":" + std::to_string(p->sizek) + "}";
    }

    json += "]}";
    fwrite(inspectMark.data(), 1, inspectMark.size(), stdout);
    fwrite(json.data(), 1, json.size(), stdout);
    fputc('\n', stdout);
    fflush(stdout);
    _Exit(0);
}

static void countEvent(lua_State* L, bool fromHook)
{
    if (!inspectAt || !L)
        return;

    if (++eventsWritten == inspectAt)
    {
        canDescribe = !fromHook;
        inspectNow(L);
    }
}

static bool isEventLine(const char* s, size_t n)
{
    return inspectAt && n >= inspectMark.size() && memcmp(s, inspectMark.data(), inspectMark.size()) == 0;
}

static int host_inspectat(lua_State* L)
{
    size_t n = 0;
    const char* mark = luaL_checklstring(L, 1, &n);
    inspectMark.assign(mark, n);
    inspectAt = (long long)luaL_checknumber(L, 2);

    if (lua_isfunction(L, 3))
        describeRef = lua_ref(L, 3);

    return 0;
}