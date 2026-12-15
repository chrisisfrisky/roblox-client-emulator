#pragma once

struct lua_State;
int emuMaxCalls(lua_State* L);

#define LUAI_MAXCALLS (emuMaxCalls(L))
