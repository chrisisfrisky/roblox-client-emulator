#pragma once
#include <stdint.h>
#include <string.h>

namespace grisu
{

struct Fp
{
    uint64_t f;
    int e;
};

static const Fp cachedPowers[87] = {
    {0xfa8fd5a0081c0288ULL, -1220}, {0xbaaee17fa23ebf76ULL, -1193}, {0x8b16fb203055ac76ULL, -1166},
    {0xcf42894a5dce35eaULL, -1140}, {0x9a6bb0aa55653b2dULL, -1113}, {0xe61acf033d1a45dfULL, -1087},
    {0xab70fe17c79ac6caULL, -1060}, {0xff77b1fcbebcdc4fULL, -1034}, {0xbe5691ef416bd60cULL, -1007},
    {0x8dd01fad907ffc3cULL, -980},  {0xd3515c2831559a83ULL, -954},  {0x9d71ac8fada6c9b5ULL, -927},
    {0xea9c227723ee8bcbULL, -901},  {0xaecc49914078536dULL, -874},  {0x823c12795db6ce57ULL, -847},
    {0xc21094364dfb5637ULL, -821},  {0x9096ea6f3848984fULL, -794},  {0xd77485cb25823ac7ULL, -768},
    {0xa086cfcd97bf97f4ULL, -741},  {0xef340a98172aace5ULL, -715},  {0xb23867fb2a35b28eULL, -688},
    {0x84c8d4dfd2c63f3bULL, -661},  {0xc5dd44271ad3cdbaULL, -635},  {0x936b9fcebb25c996ULL, -608},
    {0xdbac6c247d62a584ULL, -582},  {0xa3ab66580d5fdaf6ULL, -555},  {0xf3e2f893dec3f126ULL, -529},
    {0xb5b5ada8aaff80b8ULL, -502},  {0x87625f056c7c4a8bULL, -475},  {0xc9bcff6034c13053ULL, -449},
    {0x964e858c91ba2655ULL, -422},  {0xdff9772470297ebdULL, -396},  {0xa6dfbd9fb8e5b88fULL, -369},
    {0xf8a95fcf88747d94ULL, -343},  {0xb94470938fa89bcfULL, -316},  {0x8a08f0f8bf0f156bULL, -289},
    {0xcdb02555653131b6ULL, -263},  {0x993fe2c6d07b7facULL, -236},  {0xe45c10c42a2b3b06ULL, -210},
    {0xaa242499697392d3ULL, -183},  {0xfd87b5f28300ca0eULL, -157},  {0xbce5086492111aebULL, -130},
    {0x8cbccc096f5088ccULL, -103},  {0xd1b71758e219652cULL, -77},   {0x9c40000000000000ULL, -50},
    {0xe8d4a51000000000ULL, -24},   {0xad78ebc5ac620000ULL, 3},     {0x813f3978f8940984ULL, 30},
    {0xc097ce7bc90715b3ULL, 56},    {0x8f7e32ce7bea5c70ULL, 83},    {0xd5d238a4abe98068ULL, 109},
    {0x9f4f2726179a2245ULL, 136},   {0xed63a231d4c4fb27ULL, 162},   {0xb0de65388cc8ada8ULL, 189},
    {0x83c7088e1aab65dbULL, 216},   {0xc45d1df942711d9aULL, 242},   {0x924d692ca61be758ULL, 269},
    {0xda01ee641a708deaULL, 295},   {0xa26da3999aef774aULL, 322},   {0xf209787bb47d6b85ULL, 348},
    {0xb454e4a179dd1877ULL, 375},   {0x865b86925b9bc5c2ULL, 402},   {0xc83553c5c8965d3dULL, 428},
    {0x952ab45cfa97a0b3ULL, 455},   {0xde469fbd99a05fe3ULL, 481},   {0xa59bc234db398c25ULL, 508},
    {0xf6c69a72a3989f5cULL, 534},   {0xb7dcbf5354e9beceULL, 561},   {0x88fcf317f22241e2ULL, 588},
    {0xcc20ce9bd35c78a5ULL, 614},   {0x98165af37b2153dfULL, 641},   {0xe2a0b5dc971f303aULL, 667},
    {0xa8d9d1535ce3b396ULL, 694},   {0xfb9b7cd9a4a7443cULL, 720},   {0xbb764c4ca7a44410ULL, 747},
    {0x8bab8eefb6409c1aULL, 774},   {0xd01fef10a657842cULL, 800},   {0x9b10a4e5e9913129ULL, 827},
    {0xe7109bfba19c0c9dULL, 853},   {0xac2820d9623bf429ULL, 880},   {0x80444b5e7aa7cf85ULL, 907},
    {0xbf21e44003acdd2dULL, 933},   {0x8e679c2f5e44ff8fULL, 960},   {0xd433179d9c8cb841ULL, 986},
    {0x9e19db92b4e31ba9ULL, 1013},  {0xeb96bf6ebadf77d9ULL, 1039},  {0xaf87023b9bf0ee6bULL, 1066},
};

static Fp multiply(Fp a, Fp b)
{
    unsigned __int128 p = (unsigned __int128)a.f * b.f;
    uint64_t high = (uint64_t)(p >> 64);

    if ((uint64_t)p & (1ULL << 63))
        high++;

    return {high, a.e + b.e + 64};
}

static Fp normalize(Fp v)
{
    while (!(v.f & (1ULL << 63)))
    {
        v.f <<= 1;
        v.e--;
    }

    return v;
}

static void roundDigit(char* buffer, int length, uint64_t delta, uint64_t rest, uint64_t unit, uint64_t distance)
{
    while (rest < distance && delta - rest >= unit &&
           (rest + unit < distance || distance - rest > rest + unit - distance))
    {
        buffer[length - 1]--;
        rest += unit;
    }
}

static int digits(double value, char* buffer, int* exponent)
{
    const uint64_t hidden = 1ULL << 52;
    uint64_t bits;
    memcpy(&bits, &value, 8);
    int biased = (int)((bits >> 52) & 0x7ff);
    uint64_t significand = bits & (hidden - 1);
    Fp v = biased ? Fp{significand + hidden, biased - 1075} : Fp{significand, -1074};

    Fp plus = {(v.f << 1) + 1, v.e - 1};

    while (!(plus.f & (hidden << 1)))
    {
        plus.f <<= 1;
        plus.e--;
    }

    plus.f <<= 10;
    plus.e -= 10;
    Fp minus = v.f == hidden ? Fp{(v.f << 2) - 1, v.e - 2} : Fp{(v.f << 1) - 1, v.e - 1};
    minus.f <<= minus.e - plus.e;
    minus.e = plus.e;

    double dk = (-61 - plus.e) * 0.30102999566398114 + 347;
    int k = (int)dk;

    if (dk - k > 0.0)
        k++;

    int index = (k >> 3) + 1;
    int K = -(-348 + (index << 3));
    Fp power = cachedPowers[index];

    Fp Wp = multiply(plus, power);
    Fp Wm = multiply(minus, power);
    Wm.f++;
    Wp.f--;

    static const uint64_t pow10[] = {1ULL,
                                     10ULL,
                                     100ULL,
                                     1000ULL,
                                     10000ULL,
                                     100000ULL,
                                     1000000ULL,
                                     10000000ULL,
                                     100000000ULL,
                                     1000000000ULL,
                                     10000000000ULL,
                                     100000000000ULL,
                                     1000000000000ULL,
                                     10000000000000ULL,
                                     100000000000000ULL,
                                     1000000000000000ULL,
                                     10000000000000000ULL,
                                     100000000000000000ULL,
                                     1000000000000000000ULL,
                                     10000000000000000000ULL};

    uint64_t delta = Wp.f - Wm.f;
    uint64_t distance = Wp.f - multiply(normalize(v), power).f;
    int shift = -Wp.e;
    uint64_t one = 1ULL << shift;
    uint32_t p1 = (uint32_t)(Wp.f >> shift);
    uint64_t p2 = Wp.f & (one - 1);
    int kappa = 1;

    while (kappa < 10 && p1 >= pow10[kappa])
        kappa++;

    int length = 0;

    while (kappa > 0)
    {
        uint32_t d = (uint32_t)(p1 / pow10[kappa - 1]);
        p1 = (uint32_t)(p1 % pow10[kappa - 1]);

        if (d || length)
            buffer[length++] = (char)('0' + d);

        kappa--;
        uint64_t rest = ((uint64_t)p1 << shift) + p2;

        if (rest <= delta)
        {
            *exponent = K + kappa;
            roundDigit(buffer, length, delta, rest, pow10[kappa] << shift, distance);
            return length;
        }
    }

    for (;;)
    {
        p2 *= 10;
        delta *= 10;
        char d = (char)(p2 >> shift);

        if (d || length)
            buffer[length++] = (char)('0' + d);

        p2 &= one - 1;
        kappa--;

        if (p2 < delta)
        {
            *exponent = K + kappa;
            int back = -kappa;
            roundDigit(buffer, length, delta, p2, one, distance * (back < 9 ? pow10[back] : 0));

            return length;
        }
    }
}
}