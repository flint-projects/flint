// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
#ifndef FLINT_JAVA_DIGEST_H
#define FLINT_JAVA_DIGEST_H

#include <stddef.h>
#include <stdint.h>

enum flint_java_digest_algorithm {
    FLINT_JAVA_MD5,
    FLINT_JAVA_SHA1,
    FLINT_JAVA_SHA224,
    FLINT_JAVA_SHA256,
    FLINT_JAVA_SHA384,
    FLINT_JAVA_SHA512,
    FLINT_JAVA_SHA512_224,
    FLINT_JAVA_SHA512_256,
    FLINT_JAVA_SHA3_224,
    FLINT_JAVA_SHA3_256,
    FLINT_JAVA_SHA3_384,
    FLINT_JAVA_SHA3_512,
};

enum flint_java_digest_status {
    FLINT_JAVA_DIGEST_OK,
    FLINT_JAVA_DIGEST_ARGUMENT,
    FLINT_JAVA_DIGEST_UNAVAILABLE,
    FLINT_JAVA_DIGEST_MEMORY,
    FLINT_JAVA_DIGEST_PROVIDER,
    FLINT_JAVA_DIGEST_SHORT_OUTPUT,
};

typedef struct flint_java_digest flint_java_digest;

int flint_java_digest_open(int algorithm, flint_java_digest **digest, size_t *length);
void flint_java_digest_close(flint_java_digest *digest);
int flint_java_digest_update(flint_java_digest *digest, const uint8_t *input, size_t length);
int flint_java_digest_reset(flint_java_digest *digest);
int flint_java_digest_finish(flint_java_digest *digest, uint8_t *output, size_t capacity);

#endif
