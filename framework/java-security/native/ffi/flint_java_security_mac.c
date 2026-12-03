// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
//
// HMAC (javax.crypto.Mac) and PBKDF2 (SecretKeyFactory PBKDF2WithHmac*) over the pinned OpenSSL.
#include "flint_java_security_crypto.h"

#if defined(FLINT_HAS_OPENSSL)

#include <stdlib.h>
#include <string.h>

#include <openssl/core_names.h>
#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <openssl/kdf.h>
#include <openssl/params.h>

enum { NAME_CAPACITY = 64 };

struct flint_java_mac {
    EVP_MAC_CTX *context;
    char digest[NAME_CAPACITY];
    size_t length;
    int keyed;
};

// Copies a length-delimited OpenSSL name into a NUL-terminated buffer.
static int copy_name(const char *name, size_t length, char output[NAME_CAPACITY])
{
    if (name == NULL || length == 0 || length >= NAME_CAPACITY || memchr(name, 0, length) != NULL)
        return 0;
    memcpy(output, name, length);
    output[length] = 0;
    return 1;
}

int flint_java_mac_open(const char *digest, size_t digest_length, flint_java_mac **mac, size_t *length)
{
    if (mac == NULL || length == NULL)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    *mac = NULL;
    *length = 0;
    flint_java_mac *created = calloc(1, sizeof(*created));
    if (created == NULL)
        return FLINT_JAVA_CRYPTO_MEMORY;
    if (!copy_name(digest, digest_length, created->digest)) {
        free(created);
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    }
    EVP_MD *md = EVP_MD_fetch(NULL, created->digest, NULL);
    EVP_MAC *hmac = md == NULL ? NULL : EVP_MAC_fetch(NULL, OSSL_MAC_NAME_HMAC, NULL);
    if (hmac == NULL) {
        EVP_MD_free(md);
        free(created);
        return FLINT_JAVA_CRYPTO_UNAVAILABLE;
    }
    const int size = EVP_MD_get_size(md);
    EVP_MD_free(md);
    created->context = EVP_MAC_CTX_new(hmac);
    EVP_MAC_free(hmac);
    if (created->context == NULL || size <= 0) {
        const int status = created->context == NULL ? FLINT_JAVA_CRYPTO_MEMORY : FLINT_JAVA_CRYPTO_PROVIDER;
        flint_java_mac_close(created);
        return status;
    }
    created->length = (size_t)size;
    *mac = created;
    *length = created->length;
    return FLINT_JAVA_CRYPTO_OK;
}

int flint_java_mac_init(flint_java_mac *mac, const uint8_t *key, size_t key_length)
{
    static const uint8_t empty[1];
    if (mac == NULL || (key == NULL && key_length != 0))
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    OSSL_PARAM parameters[] = {
        OSSL_PARAM_construct_utf8_string(OSSL_MAC_PARAM_DIGEST, mac->digest, 0),
        OSSL_PARAM_construct_end(),
    };
    // A non-null key, even an empty one, replaces the previous key (a null one would reuse it).
    mac->keyed = EVP_MAC_init(mac->context, key_length == 0 ? empty : key, key_length, parameters) == 1;
    return mac->keyed ? FLINT_JAVA_CRYPTO_OK : FLINT_JAVA_CRYPTO_INVALID_KEY;
}

int flint_java_mac_update(flint_java_mac *mac, const uint8_t *input, size_t length)
{
    if (mac == NULL || (input == NULL && length != 0))
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    if (!mac->keyed)
        return FLINT_JAVA_CRYPTO_PROVIDER;
    if (length != 0 && EVP_MAC_update(mac->context, input, length) != 1)
        return FLINT_JAVA_CRYPTO_PROVIDER;
    return FLINT_JAVA_CRYPTO_OK;
}

int flint_java_mac_reset(flint_java_mac *mac)
{
    if (mac == NULL)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    if (!mac->keyed)
        return FLINT_JAVA_CRYPTO_OK;
    // A null key restarts the computation with the current key.
    mac->keyed = EVP_MAC_init(mac->context, NULL, 0, NULL) == 1;
    return mac->keyed ? FLINT_JAVA_CRYPTO_OK : FLINT_JAVA_CRYPTO_PROVIDER;
}

int flint_java_mac_finish(flint_java_mac *mac, uint8_t *output, size_t capacity)
{
    if (mac == NULL || output == NULL)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    if (capacity < mac->length)
        return FLINT_JAVA_CRYPTO_SHORT_OUTPUT;
    if (!mac->keyed)
        return FLINT_JAVA_CRYPTO_PROVIDER;
    uint8_t staged[EVP_MAX_MD_SIZE];
    size_t written = 0;
    if (EVP_MAC_final(mac->context, staged, &written, sizeof(staged)) != 1 || written != mac->length) {
        mac->keyed = 0;
        return FLINT_JAVA_CRYPTO_PROVIDER;
    }
    const int status = flint_java_mac_reset(mac);
    if (status == FLINT_JAVA_CRYPTO_OK)
        memcpy(output, staged, written);
    OPENSSL_cleanse(staged, sizeof(staged));
    return status;
}

int flint_java_mac_copy(const flint_java_mac *mac, flint_java_mac **copy)
{
    if (mac == NULL || copy == NULL)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    *copy = NULL;
    flint_java_mac *created = calloc(1, sizeof(*created));
    if (created == NULL)
        return FLINT_JAVA_CRYPTO_MEMORY;
    *created = *mac;
    created->context = EVP_MAC_CTX_dup(mac->context);
    if (created->context == NULL) {
        free(created);
        return FLINT_JAVA_CRYPTO_MEMORY;
    }
    *copy = created;
    return FLINT_JAVA_CRYPTO_OK;
}

void flint_java_mac_close(flint_java_mac *mac)
{
    if (mac == NULL)
        return;
    EVP_MAC_CTX_free(mac->context);
    free(mac);
}

int flint_java_pbkdf2(const char *digest, size_t digest_length, const uint8_t *password, size_t password_length,
    const uint8_t *salt, size_t salt_length, uint64_t iterations, uint8_t *output, size_t output_length)
{
    char name[NAME_CAPACITY];
    if (!copy_name(digest, digest_length, name) || (password == NULL && password_length != 0)
        || (salt == NULL && salt_length != 0) || output == NULL || output_length == 0 || iterations == 0)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    EVP_KDF *algorithm = EVP_KDF_fetch(NULL, OSSL_KDF_NAME_PBKDF2, NULL);
    if (algorithm == NULL)
        return FLINT_JAVA_CRYPTO_UNAVAILABLE;
    EVP_KDF_CTX *context = EVP_KDF_CTX_new(algorithm);
    EVP_KDF_free(algorithm);
    if (context == NULL)
        return FLINT_JAVA_CRYPTO_MEMORY;
    static const uint8_t empty[1];
    // Java's PBKDF2 has no SP 800-132 lower bounds on key, salt or iterations: pkcs5 = 1 turns OpenSSL's off.
    int lenient = 1;
    OSSL_PARAM parameters[] = {
        OSSL_PARAM_construct_utf8_string(OSSL_KDF_PARAM_DIGEST, name, 0),
        OSSL_PARAM_construct_octet_string(OSSL_KDF_PARAM_PASSWORD, (void *)(password_length ? password : empty),
            password_length),
        OSSL_PARAM_construct_octet_string(OSSL_KDF_PARAM_SALT, (void *)(salt_length ? salt : empty), salt_length),
        OSSL_PARAM_construct_uint64(OSSL_KDF_PARAM_ITER, &iterations),
        OSSL_PARAM_construct_int(OSSL_KDF_PARAM_PKCS5, &lenient),
        OSSL_PARAM_construct_end(),
    };
    const int derived = EVP_KDF_derive(context, output, output_length, parameters) == 1;
    EVP_KDF_CTX_free(context);
    if (!derived)
        OPENSSL_cleanse(output, output_length);
    return derived ? FLINT_JAVA_CRYPTO_OK : FLINT_JAVA_CRYPTO_PROVIDER;
}

#endif
