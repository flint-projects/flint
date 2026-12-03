// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
//
// Symmetric ciphers (javax.crypto.Cipher AES, ChaCha20 and ChaCha20-Poly1305) over the pinned OpenSSL.
#include "flint_java_security_crypto.h"

#if defined(FLINT_HAS_OPENSSL)

#include <limits.h>
#include <stdlib.h>
#include <string.h>

#include <openssl/core_names.h>
#include <openssl/evp.h>
#include <openssl/params.h>

enum { NAME_CAPACITY = 64 };

struct flint_java_cipher {
    EVP_CIPHER_CTX *context;
    int aead;
    int encrypt;
    int started;
};

int flint_java_cipher_open(flint_java_cipher **cipher)
{
    if (cipher == NULL)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    *cipher = NULL;
    flint_java_cipher *created = calloc(1, sizeof(*created));
    if (created == NULL)
        return FLINT_JAVA_CRYPTO_MEMORY;
    created->context = EVP_CIPHER_CTX_new();
    if (created->context == NULL) {
        free(created);
        return FLINT_JAVA_CRYPTO_MEMORY;
    }
    *cipher = created;
    return FLINT_JAVA_CRYPTO_OK;
}

void flint_java_cipher_close(flint_java_cipher *cipher)
{
    if (cipher == NULL)
        return;
    EVP_CIPHER_CTX_free(cipher->context);
    free(cipher);
}

int flint_java_cipher_start(flint_java_cipher *cipher, const char *name, size_t name_length, int encrypt,
    const uint8_t *key, size_t key_length, const uint8_t *iv, size_t iv_length, int padding)
{
    char selected[NAME_CAPACITY];
    if (cipher == NULL || name == NULL || name_length == 0 || name_length >= NAME_CAPACITY
        || memchr(name, 0, name_length) != NULL || key == NULL || (iv == NULL && iv_length != 0))
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    memcpy(selected, name, name_length);
    selected[name_length] = 0;
    cipher->started = 0;
    EVP_CIPHER *algorithm = EVP_CIPHER_fetch(NULL, selected, NULL);
    if (algorithm == NULL)
        return FLINT_JAVA_CRYPTO_UNAVAILABLE;
    const int aead = (EVP_CIPHER_get_flags(algorithm) & EVP_CIPH_FLAG_AEAD_CIPHER) != 0;
    if ((size_t)EVP_CIPHER_get_key_length(algorithm) != key_length) {
        EVP_CIPHER_free(algorithm);
        return FLINT_JAVA_CRYPTO_INVALID_KEY;
    }
    if (!aead && (size_t)EVP_CIPHER_get_iv_length(algorithm) != iv_length) {
        EVP_CIPHER_free(algorithm);
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    }
    size_t aead_iv = iv_length;
    OSSL_PARAM parameters[] = {
        OSSL_PARAM_construct_size_t(OSSL_CIPHER_PARAM_AEAD_IVLEN, &aead_iv),
        OSSL_PARAM_construct_end(),
    };
    int ok = EVP_CIPHER_CTX_reset(cipher->context) == 1
        && EVP_CipherInit_ex2(cipher->context, algorithm, NULL, NULL, encrypt, aead ? parameters : NULL) == 1
        && EVP_CipherInit_ex2(cipher->context, NULL, key, iv_length ? iv : NULL, encrypt, NULL) == 1;
    EVP_CIPHER_free(algorithm);
    if (ok && !aead)
        ok = EVP_CIPHER_CTX_set_padding(cipher->context, padding) == 1;
    if (!ok)
        return FLINT_JAVA_CRYPTO_PROVIDER;
    cipher->aead = aead;
    cipher->encrypt = encrypt;
    cipher->started = 1;
    return FLINT_JAVA_CRYPTO_OK;
}

int flint_java_cipher_aad(flint_java_cipher *cipher, const uint8_t *aad, size_t length)
{
    if (cipher == NULL || (aad == NULL && length != 0) || length > INT_MAX)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    if (!cipher->started || !cipher->aead)
        return FLINT_JAVA_CRYPTO_PROVIDER;
    int ignored = 0;
    if (length != 0 && EVP_CipherUpdate(cipher->context, NULL, &ignored, aad, (int)length) != 1)
        return FLINT_JAVA_CRYPTO_PROVIDER;
    return FLINT_JAVA_CRYPTO_OK;
}

int flint_java_cipher_update(flint_java_cipher *cipher, const uint8_t *input, size_t length, uint8_t *output,
    size_t capacity, size_t *written)
{
    if (cipher == NULL || written == NULL || (input == NULL && length != 0) || length > INT_MAX - 64)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    *written = 0;
    if (!cipher->started)
        return FLINT_JAVA_CRYPTO_PROVIDER;
    if (length == 0)
        return FLINT_JAVA_CRYPTO_OK;
    const size_t block = (size_t)EVP_CIPHER_CTX_get_block_size(cipher->context);
    if (output == NULL || capacity < length + block)
        return FLINT_JAVA_CRYPTO_SHORT_OUTPUT;
    int out = 0;
    if (EVP_CipherUpdate(cipher->context, output, &out, input, (int)length) != 1)
        return FLINT_JAVA_CRYPTO_PROVIDER;
    *written = (size_t)out;
    return FLINT_JAVA_CRYPTO_OK;
}

int flint_java_cipher_finish(flint_java_cipher *cipher, uint8_t *output, size_t capacity, size_t *written)
{
    if (cipher == NULL || written == NULL)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    *written = 0;
    if (!cipher->started)
        return FLINT_JAVA_CRYPTO_PROVIDER;
    const size_t block = (size_t)EVP_CIPHER_CTX_get_block_size(cipher->context);
    uint8_t staged[EVP_MAX_BLOCK_LENGTH];
    if (block > sizeof(staged))
        return FLINT_JAVA_CRYPTO_PROVIDER;
    int out = 0;
    if (EVP_CipherFinal_ex(cipher->context, staged, &out) != 1) {
        // Decryption fails here on a bad AEAD tag or malformed padding; encryption on a partial block.
        if (cipher->encrypt)
            return FLINT_JAVA_CRYPTO_ARGUMENT;
        return cipher->aead ? FLINT_JAVA_CRYPTO_BAD_TAG : FLINT_JAVA_CRYPTO_BAD_PADDING;
    }
    if ((size_t)out > capacity || (out != 0 && output == NULL))
        return FLINT_JAVA_CRYPTO_SHORT_OUTPUT;
    if (out != 0)
        memcpy(output, staged, (size_t)out);
    *written = (size_t)out;
    return FLINT_JAVA_CRYPTO_OK;
}

int flint_java_cipher_get_tag(flint_java_cipher *cipher, uint8_t *tag, size_t length)
{
    if (cipher == NULL || tag == NULL || length == 0 || length > 16)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    if (!cipher->aead || !cipher->encrypt)
        return FLINT_JAVA_CRYPTO_PROVIDER;
    OSSL_PARAM parameters[] = {
        OSSL_PARAM_construct_octet_string(OSSL_CIPHER_PARAM_AEAD_TAG, tag, length),
        OSSL_PARAM_construct_end(),
    };
    return EVP_CIPHER_CTX_get_params(cipher->context, parameters) == 1 ? FLINT_JAVA_CRYPTO_OK
                                                                         : FLINT_JAVA_CRYPTO_PROVIDER;
}

int flint_java_cipher_set_tag(flint_java_cipher *cipher, const uint8_t *tag, size_t length)
{
    if (cipher == NULL || tag == NULL || length == 0 || length > 16)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    if (!cipher->aead || cipher->encrypt)
        return FLINT_JAVA_CRYPTO_PROVIDER;
    OSSL_PARAM parameters[] = {
        OSSL_PARAM_construct_octet_string(OSSL_CIPHER_PARAM_AEAD_TAG, (void *)tag, length),
        OSSL_PARAM_construct_end(),
    };
    return EVP_CIPHER_CTX_set_params(cipher->context, parameters) == 1 ? FLINT_JAVA_CRYPTO_OK
                                                                         : FLINT_JAVA_CRYPTO_PROVIDER;
}

#endif
