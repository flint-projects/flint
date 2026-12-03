// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
//
// Asymmetric keys over the pinned OpenSSL: KeyPairGenerator, KeyFactory (X.509 and PKCS#8 encodings), Signature,
// KeyAgreement and the RSA Cipher.
#include "flint_java_security_crypto.h"

#if defined(FLINT_HAS_OPENSSL)

#include <limits.h>
#include <stdlib.h>
#include <string.h>

#include <openssl/bn.h>
#include <openssl/core_names.h>
#include <openssl/crypto.h>
#include <openssl/ec.h>
#include <openssl/evp.h>
#include <openssl/params.h>
#include <openssl/rsa.h>
#include <openssl/x509.h>

enum { NAME_CAPACITY = 64 };

// flint_java_pkey is an EVP_PKEY.
#define PKEY(key) ((EVP_PKEY *)(key))

struct flint_java_sign {
    EVP_MD_CTX *context;   // the digesting context, or null for a one-shot signature
    EVP_PKEY *key;         // a reference for the one-shot path
    uint8_t *buffer;       // the buffered message of a one-shot signature
    size_t length;
    size_t capacity;
    int verify;
    int padding;
    int p1363;
    int ec;
    int salt_length;
    size_t size;
    char digest[NAME_CAPACITY]; // empty for a one-shot signature
    char mgf1[NAME_CAPACITY];   // empty for the default
};

static int copy_name(const char *name, size_t length, char output[NAME_CAPACITY])
{
    if (name == NULL || length == 0 || length >= NAME_CAPACITY || memchr(name, 0, length) != NULL)
        return 0;
    memcpy(output, name, length);
    output[length] = 0;
    return 1;
}

int flint_java_pkey_generate(const char *type, size_t type_length, unsigned bits, const char *group,
    size_t group_length, flint_java_pkey **key)
{
    char name[NAME_CAPACITY];
    char curve[NAME_CAPACITY];
    if (key == NULL || !copy_name(type, type_length, name) || (group_length != 0 && !copy_name(group, group_length,
        curve)))
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    *key = NULL;
    EVP_PKEY_CTX *context = EVP_PKEY_CTX_new_from_name(NULL, name, NULL);
    if (context == NULL)
        return FLINT_JAVA_CRYPTO_UNAVAILABLE;
    size_t rsa_bits = bits;
    OSSL_PARAM rsa[] = {OSSL_PARAM_construct_size_t(OSSL_PKEY_PARAM_RSA_BITS, &rsa_bits), OSSL_PARAM_construct_end()};
    OSSL_PARAM ec[] = {OSSL_PARAM_construct_utf8_string(OSSL_PKEY_PARAM_GROUP_NAME, curve, 0),
        OSSL_PARAM_construct_end()};
    const OSSL_PARAM *parameters = group_length != 0 ? ec : bits != 0 ? rsa : NULL;
    EVP_PKEY *created = NULL;
    int ok = EVP_PKEY_keygen_init(context) == 1
        && (parameters == NULL || EVP_PKEY_CTX_set_params(context, parameters) == 1)
        && EVP_PKEY_generate(context, &created) == 1;
    EVP_PKEY_CTX_free(context);
    if (!ok) {
        EVP_PKEY_free(created);
        return FLINT_JAVA_CRYPTO_INVALID_KEY;
    }
    *key = (flint_java_pkey *)created;
    return FLINT_JAVA_CRYPTO_OK;
}

int flint_java_pkey_from_public(const uint8_t *der, size_t length, flint_java_pkey **key)
{
    if (key == NULL || der == NULL || length == 0 || length > LONG_MAX)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    const unsigned char *cursor = der;
    EVP_PKEY *decoded = d2i_PUBKEY(NULL, &cursor, (long)length);
    if (decoded == NULL || cursor != der + length) {
        EVP_PKEY_free(decoded);
        *key = NULL;
        return FLINT_JAVA_CRYPTO_ENCODING;
    }
    *key = (flint_java_pkey *)decoded;
    return FLINT_JAVA_CRYPTO_OK;
}

int flint_java_pkey_from_private(const uint8_t *der, size_t length, flint_java_pkey **key)
{
    if (key == NULL || der == NULL || length == 0 || length > LONG_MAX)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    *key = NULL;
    const unsigned char *cursor = der;
    PKCS8_PRIV_KEY_INFO *info = d2i_PKCS8_PRIV_KEY_INFO(NULL, &cursor, (long)length);
    if (info == NULL || cursor != der + length) {
        PKCS8_PRIV_KEY_INFO_free(info);
        return FLINT_JAVA_CRYPTO_ENCODING;
    }
    EVP_PKEY *decoded = EVP_PKCS82PKEY(info);
    PKCS8_PRIV_KEY_INFO_free(info);
    if (decoded == NULL)
        return FLINT_JAVA_CRYPTO_ENCODING;
    *key = (flint_java_pkey *)decoded;
    return FLINT_JAVA_CRYPTO_OK;
}

// Writes an i2d encoding through a temporary buffer; a null output reports the length only.
static int encoded(int needed, unsigned char *der, uint8_t *output, size_t capacity, size_t *length)
{
    if (needed <= 0 || der == NULL) {
        OPENSSL_free(der);
        return FLINT_JAVA_CRYPTO_PROVIDER;
    }
    *length = (size_t)needed;
    int status = FLINT_JAVA_CRYPTO_OK;
    if (output != NULL && capacity < (size_t)needed)
        status = FLINT_JAVA_CRYPTO_SHORT_OUTPUT;
    else if (output != NULL)
        memcpy(output, der, (size_t)needed);
    OPENSSL_clear_free(der, (size_t)needed);
    return status;
}

int flint_java_pkey_public_der(const flint_java_pkey *key, uint8_t *output, size_t capacity, size_t *length)
{
    if (key == NULL || length == NULL)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    unsigned char *der = NULL;
    const int needed = i2d_PUBKEY(PKEY(key), &der);
    return encoded(needed, der, output, capacity, length);
}

int flint_java_pkey_private_der(const flint_java_pkey *key, uint8_t *output, size_t capacity, size_t *length)
{
    if (key == NULL || length == NULL)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    PKCS8_PRIV_KEY_INFO *info = EVP_PKEY2PKCS8(PKEY(key));
    if (info == NULL)
        return FLINT_JAVA_CRYPTO_INVALID_KEY;
    unsigned char *der = NULL;
    const int needed = i2d_PKCS8_PRIV_KEY_INFO(info, &der);
    PKCS8_PRIV_KEY_INFO_free(info);
    return encoded(needed, der, output, capacity, length);
}

int flint_java_pkey_type(const flint_java_pkey *key)
{
    static const char *const names[] = {
        [FLINT_JAVA_PKEY_RSA] = "RSA",
        [FLINT_JAVA_PKEY_RSA_PSS] = "RSA-PSS",
        [FLINT_JAVA_PKEY_EC] = "EC",
        [FLINT_JAVA_PKEY_ED25519] = "ED25519",
        [FLINT_JAVA_PKEY_ED448] = "ED448",
        [FLINT_JAVA_PKEY_X25519] = "X25519",
        [FLINT_JAVA_PKEY_X448] = "X448",
    };
    if (key == NULL)
        return FLINT_JAVA_PKEY_OTHER;
    for (size_t i = 1; i < sizeof(names) / sizeof(names[0]); i++)
        if (EVP_PKEY_is_a(PKEY(key), names[i]))
            return (int)i;
    return FLINT_JAVA_PKEY_OTHER;
}

int flint_java_pkey_bn_param(const flint_java_pkey *key, const char *name, size_t name_length, uint8_t *output,
    size_t capacity, size_t *length)
{
    char selected[NAME_CAPACITY];
    if (key == NULL || length == NULL || !copy_name(name, name_length, selected))
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    *length = 0;
    BIGNUM *value = NULL;
    if (EVP_PKEY_get_bn_param(PKEY(key), selected, &value) != 1 || value == NULL)
        return FLINT_JAVA_CRYPTO_UNAVAILABLE;
    const int needed = BN_num_bytes(value);
    int status = FLINT_JAVA_CRYPTO_OK;
    if (output != NULL && capacity < (size_t)needed)
        status = FLINT_JAVA_CRYPTO_SHORT_OUTPUT;
    else if (output != NULL && BN_bn2bin(value, output) != needed)
        status = FLINT_JAVA_CRYPTO_PROVIDER;
    if (status == FLINT_JAVA_CRYPTO_OK)
        *length = (size_t)needed;
    BN_clear_free(value);
    return status;
}

int flint_java_pkey_bits(const flint_java_pkey *key)
{
    return key == NULL ? 0 : EVP_PKEY_get_bits(PKEY(key));
}

void flint_java_pkey_free(flint_java_pkey *key)
{
    EVP_PKEY_free(PKEY(key));
}

// Applies an RSA padding (and the PSS salt and MGF1 digest) to a signature or encryption context.
static int rsa_padding(EVP_PKEY_CTX *context, int padding, int salt_length, const char *mgf1)
{
    switch (padding) {
    case FLINT_JAVA_RSA_DEFAULT:
        return 1;
    case FLINT_JAVA_RSA_PKCS1:
        return EVP_PKEY_CTX_set_rsa_padding(context, RSA_PKCS1_PADDING) > 0;
    case FLINT_JAVA_RSA_NONE:
        return EVP_PKEY_CTX_set_rsa_padding(context, RSA_NO_PADDING) > 0;
    case FLINT_JAVA_RSA_PSS:
        return EVP_PKEY_CTX_set_rsa_padding(context, RSA_PKCS1_PSS_PADDING) > 0
            && EVP_PKEY_CTX_set_rsa_pss_saltlen(context, salt_length) > 0
            && (mgf1 == NULL || EVP_PKEY_CTX_set_rsa_mgf1_md_name(context, mgf1, NULL) > 0);
    default:
        return 0;
    }
}

// (Re)initializes a digesting context for its key, digest and padding: Java's Signature is ready for a new message
// after each sign or verify.
static int restart(flint_java_sign *sign)
{
    if (sign->context == NULL)
        return 1;
    EVP_PKEY_CTX *parameters = NULL;
    if (EVP_MD_CTX_reset(sign->context) != 1)
        return 0;
    const int initialized = sign->verify
        ? EVP_DigestVerifyInit_ex(sign->context, &parameters, sign->digest, NULL, NULL, sign->key, NULL)
        : EVP_DigestSignInit_ex(sign->context, &parameters, sign->digest, NULL, NULL, sign->key, NULL);
    return initialized == 1
        && rsa_padding(parameters, sign->padding, sign->salt_length, sign->mgf1[0] != 0 ? sign->mgf1 : NULL);
}

int flint_java_sign_open(const flint_java_pkey *key, int verify, const char *digest, size_t digest_length,
    int padding, int salt_length, const char *mgf1, size_t mgf1_length, int p1363, flint_java_sign **sign)
{
    char md[NAME_CAPACITY];
    char mgf[NAME_CAPACITY];
    if (key == NULL || sign == NULL || (digest_length != 0 && !copy_name(digest, digest_length, md))
        || (mgf1_length != 0 && !copy_name(mgf1, mgf1_length, mgf)))
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    *sign = NULL;
    flint_java_sign *created = calloc(1, sizeof(*created));
    if (created == NULL)
        return FLINT_JAVA_CRYPTO_MEMORY;
    created->verify = verify;
    created->padding = padding;
    created->p1363 = p1363;
    created->ec = EVP_PKEY_is_a(PKEY(key), "EC");
    created->size = (size_t)EVP_PKEY_get_size(PKEY(key));
    if (!EVP_PKEY_up_ref(PKEY(key))) {
        free(created);
        return FLINT_JAVA_CRYPTO_PROVIDER;
    }
    created->key = PKEY(key);
    created->salt_length = salt_length;
    if (digest_length != 0)
        memcpy(created->digest, md, digest_length + 1);
    if (mgf1_length != 0)
        memcpy(created->mgf1, mgf, mgf1_length + 1);
    if (digest_length == 0) {
        *sign = created; // one-shot: the message is buffered until finish
        return FLINT_JAVA_CRYPTO_OK;
    }
    created->context = EVP_MD_CTX_new();
    if (created->context == NULL || !restart(created)) {
        flint_java_sign_close(created);
        return FLINT_JAVA_CRYPTO_INVALID_KEY;
    }
    *sign = created;
    return FLINT_JAVA_CRYPTO_OK;
}

int flint_java_sign_update(flint_java_sign *sign, const uint8_t *input, size_t length)
{
    if (sign == NULL || (input == NULL && length != 0))
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    if (length == 0)
        return FLINT_JAVA_CRYPTO_OK;
    if (sign->context != NULL)
        return EVP_DigestUpdate(sign->context, input, length) == 1 ? FLINT_JAVA_CRYPTO_OK : FLINT_JAVA_CRYPTO_PROVIDER;
    if (length > SIZE_MAX / 2 - sign->length)
        return FLINT_JAVA_CRYPTO_MEMORY;
    if (sign->length + length > sign->capacity) {
        size_t capacity = sign->capacity ? sign->capacity : 256;
        while (capacity < sign->length + length)
            capacity *= 2;
        uint8_t *grown = OPENSSL_clear_realloc(sign->buffer, sign->capacity, capacity);
        if (grown == NULL)
            return FLINT_JAVA_CRYPTO_MEMORY;
        sign->buffer = grown;
        sign->capacity = capacity;
    }
    memcpy(sign->buffer + sign->length, input, length);
    sign->length += length;
    return FLINT_JAVA_CRYPTO_OK;
}

int flint_java_sign_size(const flint_java_sign *sign, size_t *length)
{
    if (sign == NULL || length == NULL)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    *length = sign->size;
    return FLINT_JAVA_CRYPTO_OK;
}

// The one-shot paths: EdDSA signs the message; NONEwithRSA and NONEwithECDSA sign it as a digest.
static EVP_PKEY_CTX *raw_context(flint_java_sign *sign, int verify)
{
    EVP_PKEY_CTX *context = EVP_PKEY_CTX_new_from_pkey(NULL, sign->key, NULL);
    if (context == NULL || (verify ? EVP_PKEY_verify_init(context) : EVP_PKEY_sign_init(context)) != 1
        || !rsa_padding(context, sign->padding, 0, NULL)) {
        EVP_PKEY_CTX_free(context);
        return NULL;
    }
    return context;
}

static int is_eddsa(const flint_java_sign *sign)
{
    return EVP_PKEY_is_a(sign->key, "ED25519") || EVP_PKEY_is_a(sign->key, "ED448");
}

// The fixed width of each ECDSA integer: the group order's byte length.
static size_t ecdsa_width(const flint_java_sign *sign)
{
    return ((size_t)EVP_PKEY_get_bits(sign->key) + 7) / 8;
}

// Converts a DER ECDSA-Sig-Value to IEEE P1363 r || s, each `width` bytes.
static int der_to_p1363(const uint8_t *der, size_t length, size_t width, uint8_t *output, size_t capacity,
    size_t *written)
{
    const unsigned char *cursor = der;
    ECDSA_SIG *value = d2i_ECDSA_SIG(NULL, &cursor, (long)length);
    if (value == NULL)
        return FLINT_JAVA_CRYPTO_PROVIDER;
    int status = FLINT_JAVA_CRYPTO_OK;
    if (capacity < 2 * width)
        status = FLINT_JAVA_CRYPTO_SHORT_OUTPUT;
    else if (BN_bn2binpad(ECDSA_SIG_get0_r(value), output, (int)width) < 0
             || BN_bn2binpad(ECDSA_SIG_get0_s(value), output + width, (int)width) < 0)
        status = FLINT_JAVA_CRYPTO_PROVIDER;
    else
        *written = 2 * width;
    ECDSA_SIG_free(value);
    return status;
}

// Converts IEEE P1363 r || s to DER; malformed input is an ENCODING failure.
static int p1363_to_der(const uint8_t *input, size_t length, size_t width, unsigned char **der, int *der_length)
{
    if (length != 2 * width || width == 0)
        return FLINT_JAVA_CRYPTO_ENCODING;
    ECDSA_SIG *value = ECDSA_SIG_new();
    BIGNUM *r = BN_bin2bn(input, (int)width, NULL);
    BIGNUM *s = BN_bin2bn(input + width, (int)width, NULL);
    if (value == NULL || r == NULL || s == NULL || ECDSA_SIG_set0(value, r, s) != 1) {
        BN_free(r);
        BN_free(s);
        ECDSA_SIG_free(value);
        return FLINT_JAVA_CRYPTO_MEMORY;
    }
    *der = NULL;
    *der_length = i2d_ECDSA_SIG(value, der);
    ECDSA_SIG_free(value);
    return *der_length > 0 ? FLINT_JAVA_CRYPTO_OK : FLINT_JAVA_CRYPTO_MEMORY;
}

int flint_java_sign_finish(flint_java_sign *sign, uint8_t *output, size_t capacity, size_t *length)
{
    if (sign == NULL || output == NULL || length == NULL || sign->verify)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    *length = 0;
    uint8_t *staged = OPENSSL_zalloc(sign->size + 16);
    if (staged == NULL)
        return FLINT_JAVA_CRYPTO_MEMORY;
    size_t written = sign->size + 16;
    int ok;
    if (sign->context != NULL) {
        ok = EVP_DigestSignFinal(sign->context, staged, &written) == 1;
    } else if (is_eddsa(sign)) {
        EVP_MD_CTX *context = EVP_MD_CTX_new();
        ok = context != NULL && EVP_DigestSignInit_ex(context, NULL, NULL, NULL, NULL, sign->key, NULL) == 1
            && EVP_DigestSign(context, staged, &written, sign->buffer, sign->length) == 1;
        EVP_MD_CTX_free(context);
    } else {
        EVP_PKEY_CTX *context = raw_context(sign, 0);
        ok = context != NULL && EVP_PKEY_sign(context, staged, &written, sign->buffer, sign->length) == 1;
        EVP_PKEY_CTX_free(context);
    }
    sign->length = 0;
    if (!restart(sign))
        ok = 0;
    int status = ok ? FLINT_JAVA_CRYPTO_OK : FLINT_JAVA_CRYPTO_PROVIDER;
    if (ok && sign->ec && sign->p1363)
        status = der_to_p1363(staged, written, ecdsa_width(sign), output, capacity, length);
    else if (ok && written > capacity)
        status = FLINT_JAVA_CRYPTO_SHORT_OUTPUT;
    else if (ok) {
        memcpy(output, staged, written);
        *length = written;
    }
    OPENSSL_clear_free(staged, sign->size + 16);
    return status;
}

int flint_java_verify_finish(flint_java_sign *sign, const uint8_t *signature, size_t length)
{
    if (sign == NULL || (signature == NULL && length != 0) || !sign->verify)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    unsigned char *der = NULL;
    int der_length = 0;
    if (sign->ec && sign->p1363) {
        const int converted = p1363_to_der(signature, length, ecdsa_width(sign), &der, &der_length);
        if (converted != FLINT_JAVA_CRYPTO_OK) {
            sign->length = 0;
            return restart(sign) ? converted : FLINT_JAVA_CRYPTO_PROVIDER;
        }
        signature = der;
        length = (size_t)der_length;
    }
    int verified;
    if (sign->context != NULL) {
        verified = EVP_DigestVerifyFinal(sign->context, signature, length);
    } else if (is_eddsa(sign)) {
        EVP_MD_CTX *context = EVP_MD_CTX_new();
        verified = context != NULL && EVP_DigestVerifyInit_ex(context, NULL, NULL, NULL, NULL, sign->key, NULL) == 1
            ? EVP_DigestVerify(context, signature, length, sign->buffer, sign->length) : -1;
        EVP_MD_CTX_free(context);
    } else {
        EVP_PKEY_CTX *context = raw_context(sign, 1);
        verified = context != NULL ? EVP_PKEY_verify(context, signature, length, sign->buffer, sign->length) : -1;
        EVP_PKEY_CTX_free(context);
    }
    OPENSSL_free(der);
    sign->length = 0;
    if (!restart(sign))
        return FLINT_JAVA_CRYPTO_PROVIDER;
    return verified == 1 ? FLINT_JAVA_CRYPTO_OK : FLINT_JAVA_CRYPTO_MISMATCH;
}

void flint_java_sign_close(flint_java_sign *sign)
{
    if (sign == NULL)
        return;
    EVP_MD_CTX_free(sign->context);
    EVP_PKEY_free(sign->key);
    OPENSSL_clear_free(sign->buffer, sign->capacity);
    free(sign);
}

int flint_java_pkey_derive(const flint_java_pkey *key, const flint_java_pkey *peer, uint8_t *output, size_t capacity,
    size_t *length)
{
    if (key == NULL || peer == NULL || length == NULL)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    *length = 0;
    EVP_PKEY_CTX *context = EVP_PKEY_CTX_new_from_pkey(NULL, PKEY(key), NULL);
    size_t needed = 0;
    int ok = context != NULL && EVP_PKEY_derive_init(context) == 1
        && EVP_PKEY_derive_set_peer(context, PKEY(peer)) == 1 && EVP_PKEY_derive(context, NULL, &needed) == 1;
    if (!ok) {
        EVP_PKEY_CTX_free(context);
        return FLINT_JAVA_CRYPTO_INVALID_KEY;
    }
    int status = FLINT_JAVA_CRYPTO_OK;
    if (output == NULL)
        *length = needed;
    else if (capacity < needed)
        status = FLINT_JAVA_CRYPTO_SHORT_OUTPUT;
    else if (EVP_PKEY_derive(context, output, &needed) == 1)
        *length = needed;
    else
        status = FLINT_JAVA_CRYPTO_PROVIDER;
    EVP_PKEY_CTX_free(context);
    return status;
}

int flint_java_rsa_size(const flint_java_pkey *key, size_t *length)
{
    if (key == NULL || length == NULL)
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    const int size = EVP_PKEY_get_size(PKEY(key));
    if (size <= 0)
        return FLINT_JAVA_CRYPTO_INVALID_KEY;
    *length = (size_t)size;
    return FLINT_JAVA_CRYPTO_OK;
}

int flint_java_rsa_crypt(const flint_java_pkey *key, int encrypt, int padding, const char *oaep_digest,
    size_t oaep_digest_length, const char *mgf1, size_t mgf1_length, const uint8_t *label, size_t label_length,
    const uint8_t *input, size_t length, uint8_t *output, size_t capacity, size_t *written)
{
    char md[NAME_CAPACITY];
    char mgf[NAME_CAPACITY];
    if (key == NULL || written == NULL || output == NULL || (input == NULL && length != 0)
        || (label == NULL && label_length != 0) || (oaep_digest_length != 0 && !copy_name(oaep_digest,
        oaep_digest_length, md)) || (mgf1_length != 0 && !copy_name(mgf1, mgf1_length, mgf)))
        return FLINT_JAVA_CRYPTO_ARGUMENT;
    *written = 0;
    EVP_PKEY_CTX *context = EVP_PKEY_CTX_new_from_pkey(NULL, PKEY(key), NULL);
    int ok = context != NULL && (encrypt ? EVP_PKEY_encrypt_init(context) : EVP_PKEY_decrypt_init(context)) == 1;
    if (ok && padding == FLINT_JAVA_RSA_OAEP) {
        ok = EVP_PKEY_CTX_set_rsa_padding(context, RSA_PKCS1_OAEP_PADDING) > 0
            && (oaep_digest_length == 0 || EVP_PKEY_CTX_set_rsa_oaep_md_name(context, md, NULL) > 0)
            && (mgf1_length == 0 || EVP_PKEY_CTX_set_rsa_mgf1_md_name(context, mgf, NULL) > 0);
        if (ok && label_length != 0) {
            unsigned char *copy = OPENSSL_memdup(label, label_length);
            ok = copy != NULL && EVP_PKEY_CTX_set0_rsa_oaep_label(context, copy, (int)label_length) > 0;
            if (!ok)
                OPENSSL_free(copy);
        }
    } else if (ok) {
        // Java's PKCS#1 v1.5 decryption reports bad padding; OpenSSL's implicit rejection would return random bytes.
        ok = rsa_padding(context, padding, 0, NULL)
            && (encrypt || padding != FLINT_JAVA_RSA_PKCS1
                || EVP_PKEY_CTX_ctrl_str(context, "rsa_pkcs1_implicit_rejection", "0") > 0);
    }
    if (!ok) {
        EVP_PKEY_CTX_free(context);
        return FLINT_JAVA_CRYPTO_INVALID_KEY;
    }
    size_t out = capacity;
    const int done = encrypt ? EVP_PKEY_encrypt(context, output, &out, input, length)
                             : EVP_PKEY_decrypt(context, output, &out, input, length);
    EVP_PKEY_CTX_free(context);
    if (done != 1)
        return encrypt ? FLINT_JAVA_CRYPTO_ARGUMENT : FLINT_JAVA_CRYPTO_BAD_PADDING;
    *written = out;
    return FLINT_JAVA_CRYPTO_OK;
}

#endif
