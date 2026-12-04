extern "C" __declspec(dllimport) void* __stdcall LoadLibraryA(const char*);
extern "C" __declspec(dllimport) void* __stdcall GetProcAddress(void*, const char*);

#define EMU_MATH1(n)                                                                                                   \
    extern "C" double emu_##n(double x)                                                                                \
    {                                                                                                                  \
        typedef double (*F)(double);                                                                                   \
        static F f = (F)GetProcAddress(LoadLibraryA("ucrtbase.dll"), #n);                                              \
        return f(x);                                                                                                   \
    }
#define EMU_MATH2(n)                                                                                                   \
    extern "C" double emu_##n(double x, double y)                                                                      \
    {                                                                                                                  \
        typedef double (*F)(double, double);                                                                           \
        static F f = (F)GetProcAddress(LoadLibraryA("ucrtbase.dll"), #n);                                              \
        return f(x, y);                                                                                                \
    }
EMU_MATH1(sin)
EMU_MATH1(cos)
EMU_MATH1(tan)
EMU_MATH1(asin)
EMU_MATH1(acos)
EMU_MATH1(atan)
EMU_MATH1(sinh)
EMU_MATH1(cosh)
EMU_MATH1(tanh)
EMU_MATH1(exp)
EMU_MATH1(log)
EMU_MATH1(log10)
EMU_MATH1(log2)
EMU_MATH2(atan2)
EMU_MATH2(pow)
EMU_MATH2(fmod)