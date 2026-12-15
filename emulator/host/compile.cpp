#include "luacode.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

#include <fcntl.h>
#include <io.h>
#include <xmmintrin.h>

int main(int argc, char** argv)
{
    _MM_SET_FLUSH_ZERO_MODE(_MM_FLUSH_ZERO_ON);
    int level = 1;
    const char* path = nullptr;

    for (int i = 1; i < argc; i++)
    {
        if (strcmp(argv[i], "--binary") == 0)
            continue;

        if (strncmp(argv[i], "-O", 2) == 0 && argv[i][2] >= '0' && argv[i][2] <= '2' && argv[i][3] == 0)
            level = argv[i][2] - '0';

        else
            path = argv[i];
    }

    if (!path)
    {
        fprintf(stderr, "usage: luau-compile [--binary] [-O0|-O1|-O2] <file>\n");
        return 2;
    }

    FILE* f = fopen(path, "rb");

    if (!f)
    {
        fprintf(stderr, "cannot open %s\n", path);
        return 2;
    }

    std::string source;
    char buffer[65536];
    size_t n;

    while ((n = fread(buffer, 1, sizeof(buffer), f)) > 0)
        source.append(buffer, n);

    fclose(f);

    lua_CompileOptions options = {};
    options.optimizationLevel = level;
    options.debugLevel = 1;
    size_t size = 0;
    char* code = luau_compile(source.data(), source.size(), &options, &size);

    if (!code)
    {
        fprintf(stderr, "%s: out of memory\n", path);
        return 1;
    }

    if (size > 0 && code[0] == 0)
    {
        fprintf(stderr, "%s%.*s\n", path, int(size - 1), code + 1);
        free(code);

        return 1;
    }

    _setmode(_fileno(stdout), _O_BINARY);
    fwrite(code, 1, size, stdout);
    free(code);

    return 0;
}