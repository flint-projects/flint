// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
#include "flint_java_security_random.h"

#if defined(FLINT_HAS_OPENSSL)

#include <openssl/core_names.h>
#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <openssl/params.h>

enum { RANDOM_STRENGTH = 256 };

int flint_java_random_open(flint_java_random **random)
{
    if (random == NULL)
        return FLINT_JAVA_RANDOM_ARGUMENT;
    *random = NULL;

    EVP_RAND *algorithm = EVP_RAND_fetch(NULL, "CTR-DRBG", NULL);
    if (algorithm == NULL)
        return FLINT_JAVA_RANDOM_UNAVAILABLE;
    // A null parent lets the provider obtain its own system entropy.
    EVP_RAND_CTX *created = EVP_RAND_CTX_new(algorithm, NULL);
    EVP_RAND_free(algorithm);
    if (created == NULL)
        return FLINT_JAVA_RANDOM_MEMORY;

    char cipher[] = "AES-256-CTR";
    OSSL_PARAM parameters[] = {
        OSSL_PARAM_construct_utf8_string(OSSL_DRBG_PARAM_CIPHER, cipher, 0),
        OSSL_PARAM_construct_end(),
    };
    if (EVP_RAND_enable_locking(created) != 1
        || EVP_RAND_instantiate(created, RANDOM_STRENGTH, 0, NULL, 0, parameters) != 1) {
        EVP_RAND_CTX_free(created);
        return FLINT_JAVA_RANDOM_PROVIDER;
    }
    *random = created;
    return FLINT_JAVA_RANDOM_OK;
}

void flint_java_random_close(flint_java_random *random)
{
    EVP_RAND_CTX_free(random);
}

int flint_java_random_next_bytes(flint_java_random *random, uint8_t *output, size_t length)
{
    if (random == NULL || (output == NULL && length != 0))
        return FLINT_JAVA_RANDOM_ARGUMENT;
    if (length == 0 || EVP_RAND_generate(random, output, length, RANDOM_STRENGTH, 0, NULL, 0) == 1)
        return FLINT_JAVA_RANDOM_OK;

    // Provider failure can follow an earlier successful chunk.
    OPENSSL_cleanse(output, length);
    return FLINT_JAVA_RANDOM_PROVIDER;
}

int flint_java_random_supplement(flint_java_random *random, const uint8_t *input, size_t length)
{
    if (random == NULL || (input == NULL && length != 0))
        return FLINT_JAVA_RANDOM_ARGUMENT;
    // Caller bytes supplement fresh provider entropy as additional input.
    if (length == 0 || EVP_RAND_reseed(random, 0, NULL, 0, input, length) == 1)
        return FLINT_JAVA_RANDOM_OK;
    return FLINT_JAVA_RANDOM_PROVIDER;
}

int flint_java_random_generate_seed(uint8_t *output, size_t length)
{
    if (length == 0)
        return FLINT_JAVA_RANDOM_OK;
    if (output == NULL)
        return FLINT_JAVA_RANDOM_ARGUMENT;

    EVP_RAND *algorithm = EVP_RAND_fetch(NULL, "SEED-SRC", NULL);
    if (algorithm == NULL)
        return FLINT_JAVA_RANDOM_UNAVAILABLE;
    EVP_RAND_CTX *source = EVP_RAND_CTX_new(algorithm, NULL);
    EVP_RAND_free(algorithm);
    if (source == NULL)
        return FLINT_JAVA_RANDOM_MEMORY;

    size_t maximum_request = 0;
    OSSL_PARAM parameters[] = {
        OSSL_PARAM_construct_size_t(OSSL_RAND_PARAM_MAX_REQUEST, &maximum_request),
        OSSL_PARAM_construct_end(),
    };
    int status = FLINT_JAVA_RANDOM_PROVIDER;
    if (EVP_RAND_instantiate(source, RANDOM_STRENGTH, 0, NULL, 0, NULL) != 1
        || EVP_RAND_CTX_get_params(source, parameters) != 1 || maximum_request == 0)
        goto done;

    for (size_t offset = 0; offset < length;) {
        const size_t remaining = length - offset;
        const size_t chunk = remaining < maximum_request ? remaining : maximum_request;
        // Short requests cannot contain more bits of entropy than fit in the chunk.
        const unsigned int strength = chunk < RANDOM_STRENGTH / 8
            ? (unsigned int)(chunk * 8) : RANDOM_STRENGTH;
        if (EVP_RAND_generate(source, output + offset, chunk, strength, 0, NULL, 0) != 1)
            goto done;
        offset += chunk;
    }
    status = FLINT_JAVA_RANDOM_OK;

done:
    if (status != FLINT_JAVA_RANDOM_OK)
        OPENSSL_cleanse(output, length);
    EVP_RAND_CTX_free(source);
    return status;
}

#endif
