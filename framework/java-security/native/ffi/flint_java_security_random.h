// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
#ifndef FLINT_JAVA_RANDOM_H
#define FLINT_JAVA_RANDOM_H

#include <stddef.h>
#include <stdint.h>

enum flint_java_random_status {
    FLINT_JAVA_RANDOM_OK,
    FLINT_JAVA_RANDOM_ARGUMENT,
    FLINT_JAVA_RANDOM_UNAVAILABLE,
    FLINT_JAVA_RANDOM_MEMORY,
    FLINT_JAVA_RANDOM_PROVIDER,
};

typedef struct evp_rand_ctx_st flint_java_random;

int flint_java_random_open(flint_java_random **random);
void flint_java_random_close(flint_java_random *random);
int flint_java_random_next_bytes(flint_java_random *random, uint8_t *output, size_t length);
int flint_java_random_supplement(flint_java_random *random, const uint8_t *input, size_t length);
int flint_java_random_generate_seed(uint8_t *output, size_t length);

#endif
