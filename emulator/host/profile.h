#pragma once

struct ProtoProfile
{
    long long total = 0;
    std::vector<long long> pcs;
};

static std::unordered_map<const Proto*, ProtoProfile> profileProtos;
static std::unordered_map<const Closure*, std::string> libraryNames;
static std::unordered_map<std::string, long long> profileCalls;
static std::unordered_map<int, long long> profileFast;
static std::unordered_map<double, long long> bufferSizes;
static std::string profileMark;

static void profileStep(lua_State* L, Proto* p, Instruction* at, int code, StkId base)
{
    if (!isScriptProto(p))
        return;

    ProtoProfile& entry = profileProtos[p];

    if (entry.pcs.empty())
        entry.pcs.assign(p->sizecode, 0);

    entry.total++;
    int pc = int(at - p->code);
    entry.pcs[pc]++;
    Instruction insn = *at;

    if (code == LOP_CALL)
    {
        const TValue* fn = base + LUAU_INSN_A(insn);

        if (ttisfunction(fn) && clvalue(fn)->isC)
        {
            auto found = libraryNames.find(clvalue(fn));

            const std::string& name = found != libraryNames.end() ? found->second
                                      : clvalue(fn)->c.debugname  ? std::string(getstr(clvalue(fn)->c.debugname))
                                                                  : std::string("?");

            profileCalls[name]++;

            if (name == "buffer.create" && LUAU_INSN_B(insn) != 1)
            {
                const TValue* size = fn + 1;

                if (ttisnumber(size) && (bufferSizes.size() < 200 || bufferSizes.count(nvalue(size))))
                    bufferSizes[nvalue(size)]++;
            }
        }
    }
    else if (code == LOP_FASTCALL || code == LOP_FASTCALL1 || code == LOP_FASTCALL2 || code == LOP_FASTCALL2K ||
             code == LOP_FASTCALL3)
    {
        profileFast[LUAU_INSN_A(insn)]++;
    }
}

static void nameLibraries(lua_State* L)
{
    static const char* libraries[] = {"buffer", "string",    "table", "math",  "bit32",
                                      "utf8",   "coroutine", "os",    "debug", "vector"};

    for (const char* library : libraries)
    {
        lua_getglobal(L, library);

        if (lua_istable(L, -1))
        {
            lua_pushnil(L);

            while (lua_next(L, -2))
            {
                if (lua_type(L, -2) == LUA_TSTRING && lua_isfunction(L, -1))
                    libraryNames[clvalue(luaA_toobject(L, -1))] = std::string(library) + "." + lua_tostring(L, -2);

                lua_pop(L, 1);
            }
        }

        lua_pop(L, 1);
    }

    static const char* globals[] = {"pcall",        "xpcall",       "error",    "select", "tostring", "tonumber",
                                    "type",         "typeof",       "rawget",   "rawset", "rawequal", "rawlen",
                                    "setmetatable", "getmetatable", "next",     "pairs",  "ipairs",   "unpack",
                                    "getfenv",      "setfenv",      "newproxy", "assert"};

    for (const char* name : globals)
    {
        lua_getglobal(L, name);

        if (lua_isfunction(L, -1))
            libraryNames[clvalue(luaA_toobject(L, -1))] = name;

        lua_pop(L, 1);
    }
}

static int host_profile(lua_State* L)
{
    size_t n = 0;
    const char* mark = luaL_checklstring(L, 1, &n);
    profileMark.assign(mark, n);
    nameLibraries(L);
    profiling = true;
    lua_callbacks(L)->debugstep = step;
    lua_callbacks(L)->userthread = singleStepNewThreads;

    return 0;
}

static int host_profilereport(lua_State* L)
{
    if (!profiling)
        return 0;

    std::vector<std::pair<const Proto*, const ProtoProfile*>> protos;

    for (auto& item : profileProtos)
        protos.push_back({item.first, &item.second});

    std::sort(protos.begin(), protos.end(), [](auto& a, auto& b) { return a.second->total > b.second->total; });
    std::string json = "{\"k\":\"profile\",\"protos\":[";

    for (size_t i = 0; i < protos.size() && i < 40; i++)
    {
        const Proto* p = protos[i].first;
        const ProtoProfile* entry = protos[i].second;
        std::vector<std::pair<int, long long>> hot;

        for (int pc = 0; pc < (int)entry->pcs.size(); pc++)
            if (entry->pcs[pc])
                hot.push_back({pc, entry->pcs[pc]});

        std::sort(hot.begin(), hot.end(), [](auto& a, auto& b) { return a.second > b.second; });
        std::string site = siteOf(p, 0);
        site = site.substr(0, site.rfind('|'));

        if (i)
            json += ",";

        json +=
            "{\"proto\":" + jsonText(site.data(), site.size(), 300) +
            ",\"name\":" + (p->debugname ? jsonText(getstr(p->debugname), p->debugname->len) : std::string("null")) +
            ",\"line\":" + std::to_string(p->linedefined) + ",\"steps\":" + std::to_string(entry->total) +
            ",\"size\":" + std::to_string(p->sizecode) + ",\"pcs_run\":" + std::to_string(hot.size()) + ",\"hot\":[";

        for (size_t h = 0; h < hot.size() && h < 16; h++)
        {
            int pc = hot[h].first;

            json += (h ? ",[" : "[") + std::to_string(pc) + "," + std::to_string(hot[h].second) + "," +
                    std::to_string(LUAU_INSN_OP(p->code[pc])) + "," +
                    std::to_string(luaG_getline(const_cast<Proto*>(p), pc)) + "]";
        }

        json += "]}";
    }

    json += "],\"calls\":{";
    bool first = true;

    for (auto& item : profileCalls)
    {
        json += (first ? "" : ",") + jsonText(item.first.data(), item.first.size(), 100) + ":" +
                std::to_string(item.second);

        first = false;
    }

    json += "},\"fast\":{";
    first = true;

    for (auto& item : profileFast)
    {
        json += (first ? "\"" : ",\"") + std::to_string(item.first) + "\":" + std::to_string(item.second);
        first = false;
    }

    json += "},\"buffer_sizes\":[";
    first = true;

    for (auto& item : bufferSizes)
    {
        json += (first ? "[" : ",[") + showNumber(item.first) + "," + std::to_string(item.second) + "]";
        first = false;
    }

    json += "]}";
    fwrite(profileMark.data(), 1, profileMark.size(), stdout);
    fwrite(json.data(), 1, json.size(), stdout);
    fputc('\n', stdout);
    fflush(stdout);

    return 0;
}