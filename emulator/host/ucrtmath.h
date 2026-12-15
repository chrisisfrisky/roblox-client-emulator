#pragma once
#include <math.h>
#include <cmath>
extern "C" double emu_sin(double);
#define sin(x) emu_sin(x)
extern "C" double emu_cos(double);
#define cos(x) emu_cos(x)
extern "C" double emu_tan(double);
#define tan(x) emu_tan(x)
extern "C" double emu_asin(double);
#define asin(x) emu_asin(x)
extern "C" double emu_acos(double);
#define acos(x) emu_acos(x)
extern "C" double emu_atan(double);
#define atan(x) emu_atan(x)
extern "C" double emu_sinh(double);
#define sinh(x) emu_sinh(x)
extern "C" double emu_cosh(double);
#define cosh(x) emu_cosh(x)
extern "C" double emu_tanh(double);
#define tanh(x) emu_tanh(x)
extern "C" double emu_exp(double);
#define exp(x) emu_exp(x)
extern "C" double emu_log(double);
#define log(x) emu_log(x)
extern "C" double emu_log10(double);
#define log10(x) emu_log10(x)
extern "C" double emu_log2(double);
#define log2(x) emu_log2(x)
extern "C" double emu_atan2(double, double);
#define atan2(x, y) emu_atan2(x, y)
extern "C" double emu_pow(double, double);
#define pow(x, y) emu_pow(x, y)
extern "C" double emu_fmod(double, double);
#define fmod(x, y) emu_fmod(x, y)