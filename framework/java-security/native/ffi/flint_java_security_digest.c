// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
#include "flint_java_security_digest.h"

#if defined(FLINT_HAS_OPENSSL)

#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#include <openssl/evp.h>

struct flint_java_digest {
    EVP_MD *algorithm;
    EVP_MD_CTX *context;
    size_t length;
    bool ready;
};

static const char *const algorithms[] = {
    [FLINT_JAVA_MD5] = "MD5",
    [FLINT_JAVA_SHA1] = "SHA1",
    [FLINT_JAVA_SHA224] = "SHA224",
    [FLINT_JAVA_SHA256] = "SHA256",
    [FLINT_JAVA_SHA384] = "SHA384",
    [FLINT_JAVA_SHA512] = "SHA512",
    [FLINT_JAVA_SHA512_224] = "SHA512-224",
    [FLINT_JAVA_SHA512_256] = "SHA512-256",
    [FLINT_JAVA_SHA3_224] = "SHA3-224",
    [FLINT_JAVA_SHA3_256] = "SHA3-256",
    [FLINT_JAVA_SHA3_384] = "SHA3-384",
    [FLINT_JAVA_SHA3_512] = "SHA3-512",
};

int flint_java_digest_open(int algorithm, flint_java_digest **digest, size_t *length)
{
    if (digest == NULL || length == NULL)
        return FLINT_JAVA_DIGEST_ARGUMENT;
    *digest = NULL;
    *length = 0;
    if ((unsigned int)algorithm >= sizeof(algorithms) / sizeof(algorithms[0]))
        return FLINT_JAVA_DIGEST_ARGUMENT;

    flint_java_digest *created = calloc(1, sizeof(*created));
    if (created == NULL)
        return FLINT_JAVA_DIGEST_MEMORY;
    created->algorithm = EVP_MD_fetch(NULL, algorithms[algorithm], NULL);
    if (created->algorithm == NULL) {
        flint_java_digest_close(created);
        return FLINT_JAVA_DIGEST_UNAVAILABLE;
    }
    const int size = EVP_MD_get_size(created->algorithm);
    if (size <= 0 || size > EVP_MAX_MD_SIZE) {
        flint_java_digest_close(created);
        return FLINT_JAVA_DIGEST_PROVIDER;
    }
    created->length = (size_t)size;
    created->context = EVP_MD_CTX_new();
    if (created->context == NULL) {
        flint_java_digest_close(created);
        return FLINT_JAVA_DIGEST_MEMORY;
    }
    const int status = flint_java_digest_reset(created);
    if (status != FLINT_JAVA_DIGEST_OK) {
        flint_java_digest_close(created);
        return status;
    }
    *digest = created;
    *length = created->length;
    return FLINT_JAVA_DIGEST_OK;
}

void flint_java_digest_close(flint_java_digest *digest)
{
    if (digest == NULL)
        return;
    EVP_MD_CTX_free(digest->context);
    EVP_MD_free(digest->algorithm);
    free(digest);
}

int flint_java_digest_update(flint_java_digest *digest, const uint8_t *input, size_t length)
{
    if (digest == NULL || (input == NULL && length != 0))
        return FLINT_JAVA_DIGEST_ARGUMENT;
    if (!digest->ready)
        return FLINT_JAVA_DIGEST_PROVIDER;
    if (length != 0)
        digest->ready = EVP_DigestUpdate(digest->context, input, length) == 1;
    return digest->ready ? FLINT_JAVA_DIGEST_OK : FLINT_JAVA_DIGEST_PROVIDER;
}

int flint_java_digest_reset(flint_java_digest *digest)
{
    if (digest == NULL)
        return FLINT_JAVA_DIGEST_ARGUMENT;
    digest->ready = EVP_DigestInit_ex2(digest->context, digest->algorithm, NULL) == 1;
    return digest->ready ? FLINT_JAVA_DIGEST_OK : FLINT_JAVA_DIGEST_PROVIDER;
}

int flint_java_digest_finish(flint_java_digest *digest, uint8_t *output, size_t capacity)
{
    if (digest == NULL)
        return FLINT_JAVA_DIGEST_ARGUMENT;
    if (capacity < digest->length)
        return FLINT_JAVA_DIGEST_SHORT_OUTPUT;
    if (output == NULL)
        return FLINT_JAVA_DIGEST_ARGUMENT;
    if (!digest->ready)
        return FLINT_JAVA_DIGEST_PROVIDER;

    // Publish bytes only after both finalization and reset succeed.
    uint8_t staged[EVP_MAX_MD_SIZE];
    unsigned int written = 0;
    digest->ready = false;
    if (EVP_DigestFinal_ex(digest->context, staged, &written) != 1 || written != digest->length)
        return FLINT_JAVA_DIGEST_PROVIDER;
    const int status = flint_java_digest_reset(digest);
    if (status == FLINT_JAVA_DIGEST_OK)
        memcpy(output, staged, written);
    return status;
}

#endif
