#include "lua.h"
#include "lualib.h"
#include "luacode.h"
#include "Luau/Common.h"
#include "Luau/ExperimentalFlags.h"

#include "lobject.h"
#include "lstate.h"
#include "lgc.h"
#include "ltable.h"
#include "lstring.h"
#include "ldo.h"

#include "grisu.h"
#include "hashes.h"

#include <chrono>
#include <xmmintrin.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <string>
#include <unordered_set>
#include <vector>
#include <algorithm>

#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#endif

static long long steps = 0;
static long long budget = 0;
static double deadline = 0;

static double now()
{
    return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

static void stop(lua_State* L, const char* why)
{
    fprintf(stdout, "\n=== STOPPED %s after %lld steps\n", why, steps);
    lua_Debug ar;

    for (int level = 0; level < 12 && lua_getinfo(L, level, "sln", &ar); level++)
        fprintf(stdout, "  %s:%d %s (defined %d)\n", ar.short_src, ar.currentline, ar.name ? ar.name : "",
                ar.linedefined);

    fflush(stdout);
    _Exit(3);
}

static long long snapEvery = 0;
static void heapSnap(lua_State* L);

static void interrupt(lua_State* L, int gc)
{
    if (gc >= 0)
        return;

    steps++;

    if (snapEvery && steps % snapEvery == 0)
        heapSnap(L);

    if (budget && steps > budget)
        stop(L, "step budget");

    if ((steps & 0xfffff) == 0 && deadline && now() > deadline)
        stop(L, "time limit");
}

static int errorsLeft = 0;

static void protectedError(lua_State* L)
{
    if (errorsLeft <= 0)
        return;

    errorsLeft--;
    const char* text = lua_type(L, -1) == LUA_TSTRING ? lua_tostring(L, -1) : lua_typename(L, lua_type(L, -1));
    size_t n = strlen(text);
    lua_Debug ar;
    int levels = 0;

    while (levels < 20000 && lua_getinfo(L, levels, "s", &ar))
        levels++;

    fprintf(stdout, "! error len %zu levels %d: %.200s\n", n, levels, n > 200 ? text + n - 200 : text);
    fflush(stdout);
}

static int host_errors(lua_State* L)
{
    errorsLeft = luaL_checkinteger(L, 1);
    lua_callbacks(L)->debugprotectederror = protectedError;

    return 0;
}

static const char* intern(const char* s)
{
    static std::unordered_set<std::string> names;
    return names.insert(s).first->c_str();
}

static const void* namecallPending = NULL;

static int standCall(lua_State* L);
static int standDone(lua_State* L, int status);

static const void* methodIdentity(lua_State* L, int index)
{
    index = lua_absindex(L, index);

    if (lua_tocfunction(L, index) != standCall)
        return lua_topointer(L, index);

    lua_getupvalue(L, index, 1);
    const void* inner = lua_topointer(L, -1);
    lua_pop(L, 1);

    return inner;
}

static int host_copy(lua_State* L)
{
    if (lua_tocfunction(L, 1) != standCall)
    {
        lua_settop(L, 1);
        return 1;
    }

    lua_Debug ar;
    lua_pushvalue(L, 1);
    const char* name = lua_getinfo(L, -1, "n", &ar) ? ar.name : NULL;
    lua_pop(L, 1);
    lua_getupvalue(L, 1, 1);
    lua_pushcclosurek(L, standCall, name, 1, standDone);

    return 1;
}

static int host_namecall(lua_State* L)
{
    const char* name = lua_namecallatom(L, NULL);

    if (!name)
        luaL_error(L, "attempt to call a nil value");

    int n = lua_gettop(L);
    lua_getfield(L, 1, name);
    lua_insert(L, 1);

    if (!lua_isfunction(L, 1) && luaL_getmetafield(L, 2, "__notmethod"))
    {
        lua_pushvalue(L, 2);
        lua_pushstring(L, name);
        lua_call(L, 2, 0);
    }

    namecallPending = methodIdentity(L, 1);
    lua_call(L, n, LUA_MULTRET);
    namecallPending = NULL;

    return lua_gettop(L);
}

static int host_died(lua_State* L)
{
    luaL_checktype(L, 1, LUA_TTHREAD);
    lua_State* co = lua_tothread(L, 1);
    lua_pushboolean(L, lua_status(co) != LUA_OK && lua_status(co) != LUA_YIELD && lua_status(co) != LUA_BREAK);

    return 1;
}

static int host_namecalled(lua_State* L)
{
    bool hit = namecallPending && methodIdentity(L, 1) == namecallPending;
    namecallPending = NULL;
    lua_pushboolean(L, hit);

    return 1;
}

static int callerLevel(lua_State* L)
{
    lua_Debug ar;

    if (!lua_getinfo(L, 1, "f", &ar))
        return 1;

    bool dispatcher = lua_tocfunction(L, -1) == host_namecall;
    lua_pop(L, 1);

    if (!dispatcher)
        return 1;

    for (int level = 2; level < 6; level++)
    {
        if (!lua_getinfo(L, level, "l", &ar))
            break;

        if (ar.currentline > 0)
            return level;
    }

    return 1;
}

static void dropHeadroom(lua_State* L)
{
    if (L->size_ci > 20000 && L->ci - L->base_ci < 20000)
        luaD_reallocCI(L, 20000);
}

static int headroomCall(lua_State* L, int nargs)
{
    int status = lua_pcallyieldable(L, nargs, LUA_MULTRET, 0);

    if (status == LUA_OK || status > LUA_YIELD)
        dropHeadroom(L);

    return status;
}

static int windowedCall(lua_State* L, int nargs)
{
    int func = -nargs - 1;

    if (lua_iscfunction(L, func) && lua_tocfunction(L, func) != standCall)
        return headroomCall(L, nargs);

    bool yieldable = lua_isyieldable(L);
    int levels = yieldable ? 2 : 3;
    int base = L->baseCcalls < levels ? L->baseCcalls : levels;

    if (yieldable ? L->baseCcalls < 3 : L->nCcalls >= LUAI_MAXCCALLS || L->nCcalls - L->baseCcalls <= levels - base)
        return headroomCall(L, nargs);

    L->nCcalls -= levels;
    L->baseCcalls -= base;
    int status = headroomCall(L, nargs);
    L->nCcalls += levels;
    L->baseCcalls += base;

    return status;
}

static int captureCall(lua_State* L);

int emuMaxCalls(lua_State* L)
{
    int seen = 0;

    for (CallInfo* c = L->ci; c > L->base_ci && seen < 512; c--, seen++)
    {
        if (!ttisfunction(c->func))
            continue;

        Closure* f = clvalue(c->func);

        if (f->isC && (f->c.f == standCall || f->c.f == captureCall))
            return 20256;
    }

    return 20000;
}

static int standCall(lua_State* L)
{
    int n = lua_gettop(L);

    if (n == 0 && lua_type(L, lua_upvalueindex(2)) == LUA_TSTRING)
    {
        luaL_where(L, callerLevel(L));
        lua_pushfstring(L, "missing argument #1 (%s expected)", lua_tostring(L, lua_upvalueindex(2)));
        lua_concat(L, 2);
        lua_error(L);
    }

    lua_pushvalue(L, lua_upvalueindex(1));
    lua_insert(L, 1);

    return windowedCall(L, n);
}

static int captureCall(lua_State* L)
{
    if (lua_gettop(L) == 0)
        lua_pushnil(L);

    return windowedCall(L, lua_gettop(L) - 1);
}

static int captureDone(lua_State* L, int status)
{
    if (status == LUA_OK)
    {
        lua_pushboolean(L, 1);
        lua_insert(L, 1);

        return lua_gettop(L);
    }

    lua_insert(L, 1);
    lua_settop(L, 1);
    lua_pushboolean(L, 0);
    lua_insert(L, 1);

    return 2;
}

static int standDone(lua_State* L, int status)
{
    dropHeadroom(L);

    if (status == LUA_OK)
        return lua_gettop(L);

    if (lua_type(L, -1) == LUA_TSTRING)
    {
        size_t size = 0;
        const char* text = lua_tolstring(L, -1, &size);

        static const char* internal[] = {
            "runtime:",   "instances:",  "behaviour:", "camera:", "arguments:", "datatypes:",
            "moretypes:", "signatures:", "enums:",     "oracle:", "path2d:",    "unicode:"};

        for (const char* prefix : internal)
        {
            size_t length = strlen(prefix);

            if (size > length && strncmp(text, prefix, length) == 0)
            {
                size_t at = length;

                while (at < size && text[at] >= '0' && text[at] <= '9')
                    at++;

                if (at > length && at + 1 < size && text[at] == ':' && text[at + 1] == ' ')
                {
                    std::string message(text + at + 2, size - at - 2);
                    lua_pushlstring(L, message.data(), message.size());
                    lua_error(L);
                }
            }
        }

        if (size > 0 && text[0] == 1)
        {
            std::string message(text + 1, size - 1);
            luaL_where(L, callerLevel(L));
            lua_pushlstring(L, message.data(), message.size());
            lua_concat(L, 2);
            lua_error(L);
        }
    }

    lua_error(L);
}

static int host_cfunction(lua_State* L)
{
    luaL_checktype(L, 1, LUA_TFUNCTION);
    const char* name = luaL_optstring(L, 2, "");
    bool need = lua_type(L, 3) == LUA_TSTRING;
    lua_pushvalue(L, 1);

    if (need)
        lua_pushvalue(L, 3);

    lua_pushcclosurek(L, standCall, *name ? intern(name) : NULL, need ? 2 : 1, standDone);

    return 1;
}

static int cclosureDone(lua_State* L, int status)
{
    return lua_gettop(L);
}

static int cclosureCall(lua_State* L)
{
    lua_pushvalue(L, lua_upvalueindex(1));
    lua_insert(L, 1);

    return lua_callyieldable(L, lua_gettop(L) - 1, LUA_MULTRET);
}

static int host_cclosure(lua_State* L)
{
    luaL_checktype(L, 1, LUA_TFUNCTION);
    lua_settop(L, 1);
    lua_pushcclosurek(L, cclosureCall, NULL, 1, cclosureDone);

    return 1;
}

static int host_userdata(lua_State* L)
{
    luaL_checktype(L, 1, LUA_TTABLE);
    lua_newuserdatatagged(L, 1, 0);
    lua_pushvalue(L, 1);
    lua_setmetatable(L, -2);

    return 1;
}

static int host_vectormeta(lua_State* L)
{
    luaL_checktype(L, 1, LUA_TTABLE);
    lua_pushvector(L, 0, 0, 0);
    lua_pushvalue(L, 1);
    lua_setmetatable(L, -2);

    return 0;
}

static int host_load(lua_State* L)
{
    size_t size = 0;
    const char* data = luaL_checklstring(L, 1, &size);
    const char* name = luaL_checkstring(L, 2);
    luaL_checktype(L, 3, LUA_TTABLE);
    lua_setsafeenv(L, 3, !getenv("EMU_CALLLOG"));

    if (luau_load(L, name, data, size, 3) == 0)
        return 1;

    lua_pushnil(L);
    lua_insert(L, -2);

    return 2;
}

static int host_compile(lua_State* L)
{
    size_t size = 0;
    const char* source = luaL_checklstring(L, 1, &size);
    lua_CompileOptions options = {};
    options.optimizationLevel = luaL_optinteger(L, 2, 1);
    options.debugLevel = 1;
    size_t out = 0;
    char* code = luau_compile(source, size, &options, &out);
    lua_pushlstring(L, code, out);
    free(code);

    return 1;
}

static int host_thread(lua_State* L)
{
    luaL_checktype(L, 1, LUA_TTABLE);
    luaL_checktype(L, 2, LUA_TFUNCTION);
    lua_State* T = lua_newthread(L);
    lua_pushvalue(L, 1);
    lua_xmove(L, T, 1);
    lua_replace(T, LUA_GLOBALSINDEX);
    lua_pushvalue(L, 2);
    lua_xmove(L, T, 1);

    return 1;
}

static lua_State* driver = NULL;
static lua_State* engineBase(lua_State* L);

static int host_resume(lua_State* L)
{
    lua_State* T = lua_tothread(L, 1);
    luaL_argcheck(L, T, 1, "thread expected");
    int n = lua_gettop(L) - 1;

    if (!lua_checkstack(T, n + 1))
        luaL_error(L, "too many arguments");

    if (!driver)
        driver = L;

    lua_xmove(L, T, n);
    int status = lua_resume(T, engineBase(L), n);

    if (status == LUA_OK || status == LUA_YIELD)
    {
        int results = lua_gettop(T);
        lua_pushboolean(L, 1);
        lua_checkstack(L, results + 1);
        lua_xmove(T, L, results);

        return results + 1;
    }

    lua_pushboolean(L, 0);
    lua_xmove(T, L, 1);
    lua_pushstring(L, lua_debugtrace(T));

    return 3;
}

static lua_State* engineBase(lua_State* L)
{
    static lua_State* base = NULL;

    if (!base)
    {
        base = lua_newthread(L);
        lua_ref(L, -1);
        lua_pop(L, 1);
        base->nCcalls = 0;
    }

    return base;
}

static int host_schedule(lua_State* L)
{
    lua_State* T = lua_tothread(L, 1);
    luaL_argcheck(L, T, 1, "thread expected");
    int n = lua_gettop(L) - 1;

    if (!lua_checkstack(T, n + 1))
        luaL_error(L, "too many arguments");

    lua_xmove(L, T, n);
    int status = lua_resume(T, engineBase(L), n);

    if (status == LUA_OK || status == LUA_YIELD)
    {
        if (status == LUA_YIELD)
            lua_settop(T, 0);

        lua_pushboolean(L, 1);
        return 1;
    }

    lua_pushboolean(L, 0);
    lua_xmove(T, L, 1);
    lua_pushstring(L, lua_debugtrace(T));

    return 3;
}

static bool internalSource(const char* source)
{
    static const char* internal[] = {"runtime",   "instances", "behaviour",  "camera", "arguments",
                                     "datatypes", "moretypes", "signatures", "enums",  "oracle",
                                     "path2d",    "unicode",   "setup",      "runner"};

    for (const char* name : internal)
        if (strcmp(source, name) == 0)
            return true;

    return false;
}

#include "watch.h"

static void caughtHook(lua_State* L)
{
    caught(L);
    protectedError(L);
}

static int host_catches(lua_State* L)
{
    lua_callbacks(L)->debugprotectederror = caughtHook;
    return 0;
}

static bool hiddenLevel(lua_State* L, int level)
{
    lua_Debug ar;

    if (!lua_getinfo(L, level, "s", &ar))
        return false;

    while (strcmp(ar.what, "C") == 0)
        if (!lua_getinfo(L, ++level, "s", &ar))
            return false;

    return internalSource(ar.short_src);
}

static int realLevel(lua_State* L, int wanted, bool own)
{
    lua_Debug ar;
    int seen = -1;

    for (int level = 0; lua_getinfo(L, level, "s", &ar); level++)
    {
        if (!(own && level == 0) && hiddenLevel(L, level))
            continue;

        if (++seen == wanted)
            return level;
    }

    return -1;
}

static int host_debuginfo(lua_State* L)
{
    int arg = lua_isthread(L, 1) ? 1 : 0;
    lua_State* L1 = arg ? lua_tothread(L, 1) : L;
    int top = 0;

    if (L != L1)
    {
        lua_rawcheckstack(L1, 1);
        top = lua_gettop(L1);
    }

    int level;

    if (lua_isnumber(L, arg + 1))
    {
        level = (int)lua_tointeger(L, arg + 1);
        luaL_argcheck(L, level >= 0, arg + 1, "level can't be negative");
        level = realLevel(L1, level, L == L1);

        if (level < 0)
        {
            luaL_checkstring(L, arg + 2);
            return 0;
        }
    }
    else if (arg == 0 && lua_isfunction(L, 1))
        level = -lua_gettop(L);
    else
        luaL_argerror(L, arg + 1, "function or level expected");

    const char* options = luaL_checkstring(L, arg + 2);
    lua_Debug ar;

    if (!lua_getinfo(L1, level, options, &ar))
        return 0;

    int results = 0;
    bool occurs[26] = {};

    for (const char* it = options; *it; ++it)
    {
        if (unsigned(*it - 'a') < 26)
        {
            if (occurs[*it - 'a'])
            {
                if (L != L1)
                    lua_settop(L1, top);

                luaL_argerror(L, arg + 2, "duplicate option");
            }

            occurs[*it - 'a'] = true;
        }

        switch (*it)
        {

        case 's':
            lua_pushstring(L, ar.short_src);
            results++;

            break;

        case 'l':
            lua_pushinteger(L, ar.currentline);
            results++;

            break;

        case 'n':
            lua_pushstring(L, ar.name ? ar.name : "");
            results++;

            break;

        case 'f':
            if (L1 == L)
                lua_pushvalue(L, -1 - results);
            else
                lua_xmove(L1, L, 1);

            results++;
            break;

        case 'a':
            lua_pushinteger(L, ar.nparams);
            lua_pushboolean(L, ar.isvararg);
            results += 2;

            break;

        default:
            if (L != L1)
                lua_settop(L1, top);

            luaL_argerror(L, arg + 2, "invalid option");
        }
    }

    return results;
}

static int host_traceback(lua_State* L)
{
    int arg = lua_isthread(L, 1) ? 1 : 0;
    lua_State* L1 = arg ? lua_tothread(L, 1) : L;
    const char* msg = luaL_optstring(L, arg + 1, NULL);
    int level = luaL_optinteger(L, arg + 2, (L == L1) ? 1 : 0);
    luaL_argcheck(L, level >= 0, arg + 2, "level can't be negative");
    std::string out;

    if (msg)
    {
        out += msg;
        out += '\n';
    }

    lua_Debug ar;
    int from = realLevel(L1, level, L == L1);

    for (int i = from; from >= 0 && lua_getinfo(L1, i, "sln", &ar); ++i)
    {
        if (strcmp(ar.what, "C") == 0 || internalSource(ar.short_src))
            continue;

        if (ar.source)
            out += ar.short_src;

        if (ar.currentline > 0)
            out += ":" + std::to_string(ar.currentline);

        if (ar.name)
        {
            out += " function ";
            out += ar.name;
        }

        out += '\n';
    }

    lua_pushlstring(L, out.data(), out.size());
    return 1;
}

static int host_debuglib(lua_State* L)
{
    lua_createtable(L, 0, 2);
    lua_pushcfunction(L, host_debuginfo, "info");
    lua_setfield(L, -2, "info");
    lua_pushcfunction(L, host_traceback, "traceback");
    lua_setfield(L, -2, "traceback");

    return 1;
}

static int host_digits(lua_State* L)
{
    double value = luaL_checknumber(L, 1);
    unsigned int mode = _MM_GET_FLUSH_ZERO_MODE();
    _MM_SET_FLUSH_ZERO_MODE(_MM_FLUSH_ZERO_OFF);
    char text[40];
    snprintf(text, sizeof text, "%.20g", value);
    _MM_SET_FLUSH_ZERO_MODE(mode);
    lua_pushstring(L, text);

    return 1;
}

static int host_shortest(lua_State* L)
{
    double value = luaL_checknumber(L, 1);
    char buffer[32];
    int exponent = 0;
    int length = grisu::digits(value, buffer, &exponent);
    lua_pushlstring(L, buffer, length);
    lua_pushinteger(L, exponent);

    return 2;
}

static int host_read(lua_State* L)
{
    const char* path = luaL_checkstring(L, 1);
    FILE* f = fopen(path, "rb");

    if (!f)
        return 0;

    std::string data;
    char buffer[65536];
    size_t n;

    while ((n = fread(buffer, 1, sizeof(buffer), f)) > 0)
        data.append(buffer, n);

    fclose(f);
    lua_pushlstring(L, data.data(), data.size());

    return 1;
}

static bool isEventLine(const char* s, size_t n);

static int host_write(lua_State* L)
{
    size_t size = 0;
    const char* s = luaL_checklstring(L, 1, &size);
    fwrite(s, 1, size, stdout);
    fputc('\n', stdout);
    fflush(stdout);

    if (isEventLine(s, size))
        countEvent(L, false);

    return 0;
}

static int host_query(lua_State* L)
{
    const char* request = luaL_checkstring(L, 1);
    fprintf(stdout, "@@Q %s\n", request);
    fflush(stdout);
    std::string line;
    int ch;

    while ((ch = fgetc(stdin)) != EOF && ch != '\n')
        if (ch != '\r')
            line.push_back(char(ch));

    lua_pushlstring(L, line.data(), line.size());
    return 1;
}

static int host_netrequest(lua_State* L)
{
    const char* request = luaL_checkstring(L, 1);
    fprintf(stdout, "@@H %s\n", request);
    fflush(stdout);

    char header[64];
    int i = 0;
    int ch;

    while ((ch = fgetc(stdin)) != EOF && ch != '\n')
        if (ch != '\r' && i < 63)
            header[i++] = char(ch);

    header[i] = '\0';

    int status = 503;
    long len = 0;
    long extra = 0;
    char source[16] = "offline";
    sscanf(header, "%d %ld %15s %ld", &status, &len, source, &extra);

    std::string body;

    if (len > 0 && len <= 50 * 1024 * 1024)
    {
        body.resize(len);
        size_t got = fread(body.data(), 1, (size_t)len, stdin);
        body.resize(got);
    }

    std::string headers;

    if (extra > 0 && extra <= 1024 * 1024)
    {
        headers.resize(extra);
        size_t got = fread(headers.data(), 1, (size_t)extra, stdin);
        headers.resize(got);
    }

    lua_pushnumber(L, double(status));
    lua_pushlstring(L, body.data(), body.size());
    lua_pushstring(L, source);
    lua_pushlstring(L, headers.data(), headers.size());

    return 4;
}

static int host_steps(lua_State* L)
{
    lua_pushnumber(L, double(steps));
    return 1;
}

static int host_limit(lua_State* L)
{
    budget = (long long)luaL_checknumber(L, 1);
    double seconds = luaL_optnumber(L, 2, 0);
    deadline = seconds > 0 ? now() + seconds : 0;
    steps = 0;

    return 0;
}

static int host_readonly(lua_State* L)
{
    luaL_checktype(L, 1, LUA_TTABLE);
    lua_setreadonly(L, 1, lua_toboolean(L, 2));

    return 0;
}

static uint32_t pcg32(uint64_t* state)
{
    uint64_t old = *state;
    *state = old * 6364136223846793005ULL + (105 | 1);

    uint32_t shifted = uint32_t(((old >> 18u) ^ old) >> 27u);
    uint32_t rot = uint32_t(old >> 59u);

    return (shifted >> rot) | (shifted << ((-int32_t(rot)) & 31));
}

static int host_rng(lua_State* L)
{
    uint64_t seed = uint64_t(int64_t(luaL_checknumber(L, 1)));

    uint64_t* state = (uint64_t*)lua_newuserdata(L, sizeof(uint64_t));
    *state = 0;

    pcg32(state);
    *state += seed;

    pcg32(state);
    return 1;
}

static int host_rngclone(lua_State* L)
{
    uint64_t* source = (uint64_t*)lua_touserdata(L, 1);
    luaL_argcheck(L, source, 1, "rng expected");

    uint64_t* state = (uint64_t*)lua_newuserdata(L, sizeof(uint64_t));
    *state = *source;

    return 1;
}

static int host_rngdraw(lua_State* L)
{
    uint64_t* state = (uint64_t*)lua_touserdata(L, 1);
    luaL_argcheck(L, state, 1, "rng expected");
    lua_pushnumber(L, double(pcg32(state)));

    return 1;
}

static std::string heapNeedle;
static std::string heapPath;
static int heapMin = 500;
static bool heapDone = false;

static void heapValue(FILE* f, const TValue* v)
{
    unsigned char tag = 0;

    switch (ttype(v))
    {

    case LUA_TNIL:
        fputc(0, f);
        break;

    case LUA_TBOOLEAN:
        fputc(1, f);
        fputc(bvalue(v) ? 1 : 0, f);

        break;

    case LUA_TNUMBER:
        fputc(2, f);
        {
            double d = nvalue(v);
            fwrite(&d, 8, 1, f);
        }

        break;

    case LUA_TSTRING:
        fputc(3, f);
        {
            unsigned int len = tsvalue(v)->len;
            fwrite(&len, 4, 1, f);
            fwrite(getstr(tsvalue(v)), 1, len, f);
        }

        break;

    default:
        fputc(4, f);

        fputc((unsigned char)ttype(v), f);
        {
            unsigned long long p = (unsigned long long)(uintptr_t)gcvalue(v);

            if (ttype(v) == LUA_TLIGHTUSERDATA)
                p = (unsigned long long)(uintptr_t)pvalue(v);

            if (ttype(v) == LUA_TVECTOR || ttype(v) == LUA_TBUFFER)
                p = 0;

            fwrite(&p, 8, 1, f);
        }

        break;
    }

    (void)tag;
}

struct HeapList
{
    std::vector<LuaTable*> tables;
};

static void heapNode(void* context, void* ptr, uint8_t tt, uint8_t memcat, size_t size, const char* name)
{
    if (tt == LUA_TTABLE)
        ((HeapList*)context)->tables.push_back((LuaTable*)ptr);
}

static void heapEdge(void*, void*, void*, const char*)
{
}

static void dumpHeap(lua_State* L, const std::string& path)
{
    HeapList list;
    luaC_enumheap(L, &list, heapNode, heapEdge);
    FILE* f = fopen(path.c_str(), "wb");

    if (!f)
        return;

    int written = 0;

    for (LuaTable* t : list.tables)
    {
        int nodes = sizenode(t);

        if (t->sizearray < heapMin && nodes < heapMin)
            continue;

        fputc('T', f);
        unsigned long long p = (unsigned long long)(uintptr_t)t;
        fwrite(&p, 8, 1, f);
        fwrite(&t->sizearray, 4, 1, f);

        for (int i = 0; i < t->sizearray; i++)
            heapValue(f, &t->array[i]);

        int count = 0;

        for (int i = 0; i < nodes; i++)
            if (!ttisnil(gval(&t->node[i])))
                count++;

        fwrite(&count, 4, 1, f);

        for (int i = 0; i < nodes; i++)
        {
            LuaNode* n = &t->node[i];

            if (ttisnil(gval(n)))
                continue;

            TValue key;
            getnodekey(L, &key, n);
            heapValue(f, &key);
            heapValue(f, gval(n));
        }

        written++;
    }

    fclose(f);
    fprintf(stdout, "HEAPDUMP %s %d tables\n", path.c_str(), written);
}

static void heapProtected(lua_State* L)
{
    if (heapDone || heapPath.empty())
        return;

    const char* message = lua_isstring(L, -1) ? lua_tostring(L, -1) : NULL;

    if (!message || !strstr(message, heapNeedle.c_str()))
        return;

    heapDone = true;
    dumpHeap(L, heapPath);
}

static std::string snapPrefix;

static void heapSnap(lua_State* L)
{
    char name[64];
    snprintf(name, sizeof(name), "_%lld.bin", steps);
    dumpHeap(L, snapPrefix + name);
}

static int host_heapsnap(lua_State* L)
{
    snapPrefix = luaL_checkstring(L, 1);
    snapEvery = (long long)luaL_checknumber(L, 2);
    heapMin = (int)luaL_optinteger(L, 3, 500);

    return 0;
}

static int host_heapnow(lua_State* L)
{
    heapPath = luaL_checkstring(L, 1);
    heapMin = (int)luaL_optinteger(L, 2, 500);
    dumpHeap(L, heapPath);

    return 0;
}

static int host_heapdump(lua_State* L)
{
    heapPath = luaL_checkstring(L, 1);
    heapMin = (int)luaL_optinteger(L, 2, 500);
    heapNeedle = luaL_optstring(L, 3, "");
    heapDone = false;
    lua_callbacks(L)->debugprotectederror = heapProtected;

    return 0;
}

static int host_args(lua_State* L)
{
    int level = (int)luaL_checkinteger(L, 1);
    int wantLocals = lua_toboolean(L, 2);
    lua_newtable(L);

    for (int n = 1; n <= 64; n++)
    {
        int ok = wantLocals ? (lua_getlocal(L, level, n) != NULL) : lua_getargument(L, level, n);

        if (!ok)
            break;

        lua_rawseti(L, -2, n);
    }

    return 1;
}

static int host_hash(lua_State* L)
{
    const char* name = luaL_checkstring(L, 1);
    size_t size = 0;
    const char* text = luaL_checklstring(L, 2, &size);
    const uint8_t* data = (const uint8_t*)text;
    std::string out;

    if (!strcmp(name, "Md5"))
        out = hashes::md5(data, size);
    else if (!strcmp(name, "Sha1"))
        out = hashes::sha1(data, size);
    else if (!strcmp(name, "Sha256"))
        out = hashes::sha256(data, size);
    else if (!strcmp(name, "Blake2b"))
        out = hashes::blake2b256(data, size);
    else if (!strcmp(name, "Blake3"))
        out = hashes::blake3(data, size);
    else
        luaL_error(L, "unknown hash");

    lua_pushlstring(L, out.data(), out.size());
    return 1;
}

extern "C" __declspec(dllimport) void* __stdcall LoadLibraryA(const char*);
extern "C" __declspec(dllimport) void* __stdcall GetProcAddress(void*, const char*);

static int host_sincos(lua_State* L)
{
    typedef float (*Trig)(float);
    static void* ucrt = LoadLibraryA("ucrtbase.dll");
    static Trig s = ucrt ? (Trig)GetProcAddress(ucrt, "sinf") : nullptr;
    static Trig c = ucrt ? (Trig)GetProcAddress(ucrt, "cosf") : nullptr;
    float angle = (float)luaL_checknumber(L, 1);
    lua_pushnumber(L, s ? s(angle) : sinf(angle));
    lua_pushnumber(L, c ? c(angle) : cosf(angle));

    return 2;
}

static int host_atan2f(lua_State* L)
{
    typedef float (*Pair)(float, float);
    static void* ucrt = LoadLibraryA("ucrtbase.dll");
    static Pair f = ucrt ? (Pair)GetProcAddress(ucrt, "atan2f") : nullptr;
    float y = (float)luaL_checknumber(L, 1), x = (float)luaL_checknumber(L, 2);
    lua_pushnumber(L, f ? f(y, x) : atan2f(y, x));

    return 1;
}

static int host_arc(lua_State* L)
{
    typedef float (*Trig)(float);
    static void* ucrt = LoadLibraryA("ucrtbase.dll");
    static Trig s = ucrt ? (Trig)GetProcAddress(ucrt, "asinf") : nullptr;
    static Trig c = ucrt ? (Trig)GetProcAddress(ucrt, "acosf") : nullptr;
    float x = (float)luaL_checknumber(L, 1);
    lua_pushnumber(L, s ? s(x) : asinf(x));
    lua_pushnumber(L, c ? c(x) : acosf(x));

    return 2;
}

static bool engineSource(const char* source)
{
    static const char* engine[] = {
        "textsize",  "moretypes",    "unicode",      "datatypes", "enums",      "path2d",       "instances",
        "behaviour", "arguments",    "camera",       "joints",    "humanoid",   "input",        "layout",
        "physics",   "localization", "signatures",   "oracle",    "reflection", "reflectiondb", "collections",
        "members",   "editable",     "editablemesh", "runtime",   "setup",      "runner"};

    for (const char* name : engine)
        if (strcmp(source, name) == 0)
            return true;

    return false;
}

static int host_site(lua_State* L)
{
    lua_State* T = lua_isthread(L, 1) ? lua_tothread(L, 1) : L;
    int allowed = lua_isnumber(L, 1) ? (int)lua_tointeger(L, 1) : 0;
    int engineFrames = 0;

    for (CallInfo* ci = T->ci; ci > T->base_ci; ci--)
    {
        if (!ttisfunction(ci->func) || clvalue(ci->func)->isC)
            continue;

        Proto* p = clvalue(ci->func)->l.p;
        const char* source = p->source ? getstr(p->source) : "?";

        if (*source == '=' || *source == '@')
            source++;

        if (engineSource(source))
        {
            if (allowed > 0 && ++engineFrames > allowed)
                return 0;

            continue;
        }

        int pc = pcRel(ci->savedpc, p);
        std::string site = siteOf(p, pc);
        lua_pushlstring(L, site.data(), site.size());
        lua_pushinteger(L, luaG_getline(p, pc));

        return 2;
    }

    return 0;
}

#include "inspect.h"
#include "profile.h"

static const luaL_Reg hostlib[] = {
    {"site", host_site},
    {"inspectat", host_inspectat},
    {"profile", host_profile},
    {"profilereport", host_profilereport},
    {"watch", host_watch},
    {"watchreport", host_watchreport},
    {"catches", host_catches},
    {"atan2f", host_atan2f},
    {"arc", host_arc},
    {"sincos", host_sincos},
    {"hash", host_hash},
    {"heapdump", host_heapdump},
    {"heapnow", host_heapnow},
    {"args", host_args},
    {"heapsnap", host_heapsnap},
    {"debuglib", host_debuglib},
    {"cfunction", host_cfunction},
    {"cclosure", host_cclosure},
    {"namecall", host_namecall},
    {"namecalled", host_namecalled},
    {"died", host_died},
    {"copy", host_copy},
    {"userdata", host_userdata},
    {"vectormeta", host_vectormeta},
    {"load", host_load},
    {"compile", host_compile},
    {"thread", host_thread},
    {"resume", host_resume},
    {"schedule", host_schedule},
    {"read", host_read},
    {"digits", host_digits},
    {"shortest", host_shortest},
    {"write", host_write},
    {"steps", host_steps},
    {"query", host_query},
    {"netrequest", host_netrequest},
    {"limit", host_limit},
    {"readonly", host_readonly},
    {"errors", host_errors},
    {"rng", host_rng},
    {"rngclone", host_rngclone},
    {"rngdraw", host_rngdraw},
    {NULL, NULL},
};

int main(int argc, char** argv)
{
    _MM_SET_FLUSH_ZERO_MODE(_MM_FLUSH_ZERO_ON);
    const char* skipFlags = getenv("EMU_SKIP_FLAGS");

    for (Luau::FValue<bool>* flag = Luau::FValue<bool>::list; flag; flag = flag->next)
    {
        if (strncmp(flag->name, "Luau", 4) == 0 && !Luau::isAnalysisFlagExperimental(flag->name))
            flag->value = true;

        if (skipFlags && strstr(skipFlags, flag->name))
            flag->value = false;
    }

    if (argc < 2)
    {
        fprintf(stderr, "usage: emuhost runner.luau [args]\n");
        return 2;
    }

#ifdef _WIN32
    _setmode(_fileno(stdout), _O_BINARY);
    _setmode(_fileno(stdin), _O_BINARY);
#endif
    lua_State* L = luaL_newstate();
    luaL_openlibs(L);
    luaL_register(L, "host", hostlib);
    lua_pushcclosurek(L, captureCall, "capture", 0, captureDone);
    lua_setfield(L, -2, "capture");
    lua_pop(L, 1);
    lua_pushliteral(L, "");

    if (lua_getmetatable(L, -1))
    {
        lua_pushliteral(L, "The metatable is locked");
        lua_setfield(L, -2, "__metatable");
        lua_pop(L, 1);
    }

    lua_pop(L, 1);
    luaL_sandbox(L);
    lua_callbacks(L)->interrupt = interrupt;

    lua_State* T = lua_newthread(L);
    luaL_sandboxthread(T);
    FILE* f = fopen(argv[1], "rb");

    if (!f)
    {
        fprintf(stderr, "cannot open %s\n", argv[1]);
        return 2;
    }

    std::string source;
    char buffer[65536];
    size_t n;

    while ((n = fread(buffer, 1, sizeof(buffer), f)) > 0)
        source.append(buffer, n);

    fclose(f);
    lua_CompileOptions options = {};
    options.optimizationLevel = 1;
    options.debugLevel = 1;
    size_t size = 0;
    char* code = luau_compile(source.data(), source.size(), &options, &size);
    std::string chunk = "=runner";

    if (luau_load(T, chunk.c_str(), code, size, 0) != 0)
    {
        fprintf(stdout, "%s\n", lua_tostring(T, -1));
        return 1;
    }

    free(code);

    if (const char* path = getenv("EMU_CALLLOG"))
    {
        callLogStart(L, path);
        lua_callbacks(L)->debugstep = step;
        lua_callbacks(L)->userthread = singleStepNewThreads;
        lua_singlestep(T, 1);
    }

    for (int i = 2; i < argc; i++)
        lua_pushstring(T, argv[i]);

    int status = lua_resume(T, NULL, argc - 2);

    if (status != LUA_OK && status != LUA_YIELD)
    {
        fprintf(stdout, "RUNNER ERROR %s\n%s\n", lua_tostring(T, -1), lua_debugtrace(T));
        return 1;
    }

    fflush(stdout);
    return 0;
}