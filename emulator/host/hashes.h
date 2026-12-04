#pragma once
#include <math.h>
#include <stdint.h>
#include <string.h>
#include <string>
#include <vector>

namespace hashes
{

static inline uint32_t rol(uint32_t x, int n)
{
    return (x << n) | (x >> (32 - n));
}

static inline uint32_t ror(uint32_t x, int n)
{
    return (x >> n) | (x << (32 - n));
}

static inline uint64_t ror64(uint64_t x, int n)
{
    return (x >> n) | (x << (64 - n));
}

static inline uint32_t le32(const uint8_t* p)
{
    return uint32_t(p[0]) | uint32_t(p[1]) << 8 | uint32_t(p[2]) << 16 | uint32_t(p[3]) << 24;
}

static inline uint32_t be32(const uint8_t* p)
{
    return uint32_t(p[3]) | uint32_t(p[2]) << 8 | uint32_t(p[1]) << 16 | uint32_t(p[0]) << 24;
}

static void put(std::string& out, uint64_t value, int bytes, bool big)
{
    for (int i = 0; i < bytes; i++)
        out.push_back(char((value >> (8 * (big ? bytes - 1 - i : i))) & 0xff));
}

static std::vector<uint8_t> padded(const uint8_t* data, size_t size, bool big)
{
    std::vector<uint8_t> all(data, data + size);
    all.push_back(0x80);

    while (all.size() % 64 != 56)
        all.push_back(0);

    uint64_t bits = uint64_t(size) * 8;

    for (int i = 0; i < 8; i++)
        all.push_back(uint8_t(bits >> (8 * (big ? 7 - i : i))));

    return all;
}

static std::string md5(const uint8_t* data, size_t size)
{
    static const int shift[64] = {7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
                                  5, 9,  14, 20, 5, 9,  14, 20, 5, 9,  14, 20, 5, 9,  14, 20,
                                  4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
                                  6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21};

    uint32_t k[64];

    for (int i = 0; i < 64; i++)
        k[i] = uint32_t(floor(fabs(sin(double(i + 1))) * 4294967296.0));

    uint32_t h[4] = {0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476};
    std::vector<uint8_t> all = padded(data, size, false);

    for (size_t at = 0; at < all.size(); at += 64)
    {
        uint32_t a = h[0], b = h[1], c = h[2], d = h[3];

        for (int i = 0; i < 64; i++)
        {
            uint32_t f;
            int g;

            if (i < 16)
                f = (b & c) | (~b & d), g = i;
            else if (i < 32)
                f = (d & b) | (~d & c), g = (5 * i + 1) % 16;
            else if (i < 48)
                f = b ^ c ^ d, g = (3 * i + 5) % 16;
            else
                f = c ^ (b | ~d), g = (7 * i) % 16;

            uint32_t next = d;
            d = c;
            c = b;
            b = b + rol(a + f + k[i] + le32(&all[at + 4 * g]), shift[i]);
            a = next;
        }

        h[0] += a, h[1] += b, h[2] += c, h[3] += d;
    }

    std::string out;

    for (uint32_t word : h)
        put(out, word, 4, false);

    return out;
}

static std::string sha1(const uint8_t* data, size_t size)
{
    uint32_t h[5] = {0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0};
    std::vector<uint8_t> all = padded(data, size, true);

    for (size_t at = 0; at < all.size(); at += 64)
    {
        uint32_t w[80];

        for (int i = 0; i < 16; i++)
            w[i] = be32(&all[at + 4 * i]);

        for (int i = 16; i < 80; i++)
            w[i] = rol(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);

        uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4];

        for (int i = 0; i < 80; i++)
        {
            uint32_t f, k;

            if (i < 20)
                f = (b & c) | (~b & d), k = 0x5a827999;
            else if (i < 40)
                f = b ^ c ^ d, k = 0x6ed9eba1;
            else if (i < 60)
                f = (b & c) | (b & d) | (c & d), k = 0x8f1bbcdc;
            else
                f = b ^ c ^ d, k = 0xca62c1d6;

            uint32_t t = rol(a, 5) + f + e + k + w[i];
            e = d, d = c, c = rol(b, 30), b = a, a = t;
        }

        h[0] += a, h[1] += b, h[2] += c, h[3] += d, h[4] += e;
    }

    std::string out;

    for (uint32_t word : h)
        put(out, word, 4, true);

    return out;
}

static std::string sha256(const uint8_t* data, size_t size)
{
    static const uint32_t k[64] = {
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2};

    uint32_t h[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};
    std::vector<uint8_t> all = padded(data, size, true);

    for (size_t at = 0; at < all.size(); at += 64)
    {
        uint32_t w[64];

        for (int i = 0; i < 16; i++)
            w[i] = be32(&all[at + 4 * i]);

        for (int i = 16; i < 64; i++)
        {
            uint32_t s0 = ror(w[i - 15], 7) ^ ror(w[i - 15], 18) ^ (w[i - 15] >> 3);
            uint32_t s1 = ror(w[i - 2], 17) ^ ror(w[i - 2], 19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16] + s0 + w[i - 7] + s1;
        }

        uint32_t v[8];
        memcpy(v, h, sizeof(v));

        for (int i = 0; i < 64; i++)
        {
            uint32_t s1 = ror(v[4], 6) ^ ror(v[4], 11) ^ ror(v[4], 25);
            uint32_t ch = (v[4] & v[5]) ^ (~v[4] & v[6]);
            uint32_t t1 = v[7] + s1 + ch + k[i] + w[i];
            uint32_t s0 = ror(v[0], 2) ^ ror(v[0], 13) ^ ror(v[0], 22);
            uint32_t maj = (v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2]);
            v[7] = v[6], v[6] = v[5], v[5] = v[4], v[4] = v[3] + t1;
            v[3] = v[2], v[2] = v[1], v[1] = v[0], v[0] = t1 + s0 + maj;
        }

        for (int i = 0; i < 8; i++)
            h[i] += v[i];
    }

    std::string out;

    for (uint32_t word : h)
        put(out, word, 4, true);

    return out;
}

static std::string blake2b256(const uint8_t* data, size_t size)
{
    static const uint64_t iv[8] = {0x6a09e667f3bcc908ULL, 0xbb67ae8584caa73bULL, 0x3c6ef372fe94f82bULL,
                                   0xa54ff53a5f1d36f1ULL, 0x510e527fade682d1ULL, 0x9b05688c2b3e6c1fULL,
                                   0x1f83d9abfb41bd6bULL, 0x5be0cd19137e2179ULL};

    static const uint8_t sigma[12][16] = {
        {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15}, {14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3},
        {11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4}, {7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8},
        {9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13}, {2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9},
        {12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11}, {13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10},
        {6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5}, {10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0},
        {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15}, {14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3}};

    uint64_t h[8];
    memcpy(h, iv, sizeof(h));
    h[0] ^= 0x01010000 ^ 32;
    size_t done = 0;
    bool last = false;

    while (!last)
    {
        uint8_t block[128] = {0};
        size_t left = size - done;
        size_t take = left < 128 ? left : 128;

        if (take)
            memcpy(block, data + done, take);

        done += take;
        last = done == size;
        uint64_t m[16], v[16];

        for (int i = 0; i < 16; i++)
            m[i] = uint64_t(le32(block + 8 * i)) | uint64_t(le32(block + 8 * i + 4)) << 32;

        for (int i = 0; i < 8; i++)
            v[i] = h[i], v[i + 8] = iv[i];

        v[12] ^= uint64_t(done);

        if (last)
            v[14] = ~v[14];

        auto mix = [&](int a, int b, int c, int d, uint64_t x, uint64_t y)
        {
            v[a] = v[a] + v[b] + x;
            v[d] = ror64(v[d] ^ v[a], 32);
            v[c] = v[c] + v[d];
            v[b] = ror64(v[b] ^ v[c], 24);
            v[a] = v[a] + v[b] + y;
            v[d] = ror64(v[d] ^ v[a], 16);
            v[c] = v[c] + v[d];
            v[b] = ror64(v[b] ^ v[c], 63);
        };

        for (int r = 0; r < 12; r++)
        {
            const uint8_t* s = sigma[r];
            mix(0, 4, 8, 12, m[s[0]], m[s[1]]);
            mix(1, 5, 9, 13, m[s[2]], m[s[3]]);
            mix(2, 6, 10, 14, m[s[4]], m[s[5]]);
            mix(3, 7, 11, 15, m[s[6]], m[s[7]]);
            mix(0, 5, 10, 15, m[s[8]], m[s[9]]);
            mix(1, 6, 11, 12, m[s[10]], m[s[11]]);
            mix(2, 7, 8, 13, m[s[12]], m[s[13]]);
            mix(3, 4, 9, 14, m[s[14]], m[s[15]]);
        }

        for (int i = 0; i < 8; i++)
            h[i] ^= v[i] ^ v[i + 8];
    }

    std::string out;

    for (int i = 0; i < 4; i++)
        put(out, h[i], 8, false);

    return out;
}

struct Node
{
    uint32_t cv[8];
    uint32_t block[16];
    uint64_t counter;
    uint32_t length, flags;
};

static const uint32_t blake3iv[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                                     0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};

static void compress(const Node& node, uint64_t counter, uint32_t extra, uint32_t out[8])
{
    uint32_t v[16] = {node.cv[0],        node.cv[1],
                      node.cv[2],        node.cv[3],
                      node.cv[4],        node.cv[5],
                      node.cv[6],        node.cv[7],
                      blake3iv[0],       blake3iv[1],
                      blake3iv[2],       blake3iv[3],
                      uint32_t(counter), uint32_t(counter >> 32),
                      node.length,       node.flags | extra};

    uint32_t m[16];
    memcpy(m, node.block, sizeof(m));
    static const int order[16] = {2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8};

    auto mix = [&](int a, int b, int c, int d, uint32_t x, uint32_t y)
    {
        v[a] = v[a] + v[b] + x;
        v[d] = ror(v[d] ^ v[a], 16);
        v[c] = v[c] + v[d];
        v[b] = ror(v[b] ^ v[c], 12);
        v[a] = v[a] + v[b] + y;
        v[d] = ror(v[d] ^ v[a], 8);
        v[c] = v[c] + v[d];
        v[b] = ror(v[b] ^ v[c], 7);
    };

    for (int r = 0; r < 7; r++)
    {
        mix(0, 4, 8, 12, m[0], m[1]);
        mix(1, 5, 9, 13, m[2], m[3]);
        mix(2, 6, 10, 14, m[4], m[5]);
        mix(3, 7, 11, 15, m[6], m[7]);
        mix(0, 5, 10, 15, m[8], m[9]);
        mix(1, 6, 11, 12, m[10], m[11]);
        mix(2, 7, 8, 13, m[12], m[13]);
        mix(3, 4, 9, 14, m[14], m[15]);
        uint32_t next[16];

        for (int i = 0; i < 16; i++)
            next[i] = m[order[i]];

        memcpy(m, next, sizeof(m));
    }

    for (int i = 0; i < 8; i++)
        out[i] = v[i] ^ v[i + 8];
}

static void words(const uint8_t* data, size_t size, uint32_t out[16])
{
    uint8_t block[64] = {0};

    if (size)
        memcpy(block, data, size);

    for (int i = 0; i < 16; i++)
        out[i] = le32(block + 4 * i);
}

static Node chunk(const uint8_t* data, size_t size, uint64_t counter)
{
    Node node;
    memcpy(node.cv, blake3iv, sizeof(node.cv));
    node.counter = counter;
    size_t blocks = size ? (size + 63) / 64 : 1;

    for (size_t i = 0; i < blocks; i++)
    {
        size_t take = size - i * 64 < 64 ? size - i * 64 : 64;
        words(data + i * 64, take, node.block);
        node.length = uint32_t(take);
        node.flags = (i == 0 ? 1 : 0) | (i + 1 == blocks ? 2 : 0);

        if (i + 1 < blocks)
        {
            uint32_t next[8];
            compress(node, counter, 0, next);
            memcpy(node.cv, next, sizeof(next));
        }
    }

    return node;
}

static Node parent(const uint32_t left[8], const uint32_t right[8])
{
    Node node;
    memcpy(node.cv, blake3iv, sizeof(node.cv));
    memcpy(node.block, left, 32);
    memcpy(node.block + 8, right, 32);
    node.counter = 0;
    node.length = 64;
    node.flags = 4;

    return node;
}

struct Chaining
{
    uint32_t w[8];
};

static std::string blake3(const uint8_t* data, size_t size)
{
    std::vector<Chaining> stack;
    size_t chunks = size ? (size + 1023) / 1024 : 1;

    for (size_t i = 0; i + 1 < chunks; i++)
    {
        Chaining made;
        compress(chunk(data + i * 1024, 1024, i), i, 0, made.w);

        for (size_t total = i + 1; (total & 1) == 0; total >>= 1)
        {
            Chaining joined;
            compress(parent(stack.back().w, made.w), 0, 0, joined.w);
            stack.pop_back();
            made = joined;
        }

        stack.push_back(made);
    }

    size_t last = chunks - 1;
    Node node = chunk(data + last * 1024, size - last * 1024, last);

    while (!stack.empty())
    {
        Chaining below;
        compress(node, node.counter, 0, below.w);
        node = parent(stack.back().w, below.w);
        stack.pop_back();
    }

    uint32_t root[8];
    compress(node, 0, 8, root);
    std::string out;

    for (uint32_t word : root)
        put(out, word, 4, false);

    return out;
}
}