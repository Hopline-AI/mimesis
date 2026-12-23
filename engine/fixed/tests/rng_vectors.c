// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later

// Prints rng_vectors.txt: the first 16 outputs of xoshiro256** for seeds 0 and 42, seeded with 4 SplitMix64 outputs,
// as in Blackman and Vigna's public-domain reference (prng.di.unimi.it). gen_tables.py checks the file against its
// own model and turns it into src/tests/rng_ref.rt. From the repository root:
//
//     cc -O2 -o /tmp/rng_vectors engine/fixed/tests/rng_vectors.c && /tmp/rng_vectors > engine/fixed/tests/rng_vectors.txt

#include <inttypes.h>
#include <stdio.h>

static uint64_t splitmix64(uint64_t *x) {
    uint64_t z = (*x += 0x9e3779b97f4a7c15);
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9;
    z = (z ^ (z >> 27)) * 0x94d049bb133111eb;
    return z ^ (z >> 31);
}

static uint64_t rotl(uint64_t x, int k) { return (x << k) | (x >> (64 - k)); }

static uint64_t next(uint64_t s[4]) {
    const uint64_t result = rotl(s[1] * 5, 7) * 9;
    const uint64_t t = s[1] << 17;
    s[2] ^= s[0];
    s[3] ^= s[1];
    s[1] ^= s[2];
    s[0] ^= s[3];
    s[2] ^= t;
    s[3] = rotl(s[3], 45);
    return result;
}

int main(void) {
    const uint64_t seeds[2] = {0, 42};
    printf("# seed index output: xoshiro256** seeded with 4 SplitMix64 outputs\n");
    for (int i = 0; i < 2; i++) {
        uint64_t x = seeds[i], s[4];
        for (int k = 0; k < 4; k++) s[k] = splitmix64(&x);
        for (int n = 0; n < 16; n++) printf("%" PRIu64 " %d 0x%016" PRIx64 "\n", seeds[i], n, next(s));
    }
    return 0;
}
