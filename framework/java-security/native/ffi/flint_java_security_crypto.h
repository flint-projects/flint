// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
//
// The JCA engine's OpenSSL calls beyond digests and random bytes: HMAC, PBKDF2, symmetric ciphers and asymmetric
// keys (generation, X.509/PKCS#8 encodings, signatures, key agreement, RSA encryption). Every function takes
// length-delimited inputs, never retains a caller buffer, and returns a flint_java_crypto_status.
#ifndef FLINT_JAVA_SECURITY_CRYPTO_H
#define FLINT_JAVA_SECURITY_CRYPTO_H

#include <stddef.h>
#include <stdint.h>

enum flint_java_crypto_status {
    FLINT_JAVA_CRYPTO_OK,
    FLINT_JAVA_CRYPTO_ARGUMENT,
    FLINT_JAVA_CRYPTO_UNAVAILABLE,
    FLINT_JAVA_CRYPTO_MEMORY,
    FLINT_JAVA_CRYPTO_PROVIDER,
    FLINT_JAVA_CRYPTO_SHORT_OUTPUT,
    FLINT_JAVA_CRYPTO_INVALID_KEY,  // the key's size, encoding or type doesn't fit the operation
    FLINT_JAVA_CRYPTO_BAD_TAG,      // AEAD authentication failed
    FLINT_JAVA_CRYPTO_BAD_PADDING,  // decryption padding is malformed
    FLINT_JAVA_CRYPTO_MISMATCH,     // a well-formed signature doesn't verify
    FLINT_JAVA_CRYPTO_ENCODING,     // a signature or key encoding is malformed
};

// The asymmetric key types the engine distinguishes.
enum flint_java_pkey_type {
    FLINT_JAVA_PKEY_OTHER,
    FLINT_JAVA_PKEY_RSA,
    FLINT_JAVA_PKEY_RSA_PSS,
    FLINT_JAVA_PKEY_EC,
    FLINT_JAVA_PKEY_ED25519,
    FLINT_JAVA_PKEY_ED448,
    FLINT_JAVA_PKEY_X25519,
    FLINT_JAVA_PKEY_X448,
};

// RSA paddings of signatures and encryption.
enum flint_java_rsa_padding {
    FLINT_JAVA_RSA_DEFAULT,
    FLINT_JAVA_RSA_PKCS1,
    FLINT_JAVA_RSA_PSS,
    FLINT_JAVA_RSA_NONE,
    FLINT_JAVA_RSA_OAEP,
};

typedef struct flint_java_mac flint_java_mac;
typedef struct flint_java_cipher flint_java_cipher;
typedef struct flint_java_pkey flint_java_pkey;
typedef struct flint_java_sign flint_java_sign;

// HMAC over the OpenSSL digest named digest[0 .. digest_length).
int flint_java_mac_open(const char *digest, size_t digest_length, flint_java_mac **mac, size_t *length);
int flint_java_mac_init(flint_java_mac *mac, const uint8_t *key, size_t key_length);
int flint_java_mac_update(flint_java_mac *mac, const uint8_t *input, size_t length);
// Writes the MAC (exactly `length` bytes from open) and restarts with the same key.
int flint_java_mac_finish(flint_java_mac *mac, uint8_t *output, size_t capacity);
int flint_java_mac_reset(flint_java_mac *mac);
int flint_java_mac_copy(const flint_java_mac *mac, flint_java_mac **copy);
void flint_java_mac_close(flint_java_mac *mac);

// PBKDF2 with HMAC over the named digest.
int flint_java_pbkdf2(const char *digest, size_t digest_length, const uint8_t *password, size_t password_length,
    const uint8_t *salt, size_t salt_length, uint64_t iterations, uint8_t *output, size_t output_length);

// A symmetric cipher context. start() selects the OpenSSL cipher by name, its direction, key, IV and padding.
int flint_java_cipher_open(flint_java_cipher **cipher);
int flint_java_cipher_start(flint_java_cipher *cipher, const char *name, size_t name_length, int encrypt,
    const uint8_t *key, size_t key_length, const uint8_t *iv, size_t iv_length, int padding);
int flint_java_cipher_aad(flint_java_cipher *cipher, const uint8_t *aad, size_t length);
// Needs capacity >= length + the cipher's block size.
int flint_java_cipher_update(flint_java_cipher *cipher, const uint8_t *input, size_t length, uint8_t *output,
    size_t capacity, size_t *written);
int flint_java_cipher_finish(flint_java_cipher *cipher, uint8_t *output, size_t capacity, size_t *written);
int flint_java_cipher_get_tag(flint_java_cipher *cipher, uint8_t *tag, size_t length);
int flint_java_cipher_set_tag(flint_java_cipher *cipher, const uint8_t *tag, size_t length);
void flint_java_cipher_close(flint_java_cipher *cipher);

// Asymmetric keys. type is an OpenSSL key type name ("RSA", "RSA-PSS", "EC", "ED25519", ...); bits applies to RSA,
// group (a curve name) to EC.
int flint_java_pkey_generate(const char *type, size_t type_length, unsigned bits, const char *group,
    size_t group_length, flint_java_pkey **key);
int flint_java_pkey_from_public(const uint8_t *der, size_t length, flint_java_pkey **key);
int flint_java_pkey_from_private(const uint8_t *der, size_t length, flint_java_pkey **key);
// Writes the X.509 SubjectPublicKeyInfo (or PKCS#8 PrivateKeyInfo) DER; a null output only reports its length.
int flint_java_pkey_public_der(const flint_java_pkey *key, uint8_t *output, size_t capacity, size_t *length);
int flint_java_pkey_private_der(const flint_java_pkey *key, uint8_t *output, size_t capacity, size_t *length);
int flint_java_pkey_type(const flint_java_pkey *key);
// A BIGNUM parameter ("n", "e", "d", "rsa-factor1", "qx", "priv", ...) as big-endian magnitude bytes; a null output
// only reports the length. UNAVAILABLE when the key has no such parameter.
int flint_java_pkey_bn_param(const flint_java_pkey *key, const char *name, size_t name_length, uint8_t *output,
    size_t capacity, size_t *length);
int flint_java_pkey_bits(const flint_java_pkey *key);
void flint_java_pkey_free(flint_java_pkey *key);

// Signatures. A null or empty digest signs the message itself (EdDSA, NONEwithRSA, NONEwithECDSA); the context
// then buffers the message. p1363 selects IEEE P1363 (r || s) instead of DER for ECDSA.
int flint_java_sign_open(const flint_java_pkey *key, int verify, const char *digest, size_t digest_length,
    int padding, int salt_length, const char *mgf1, size_t mgf1_length, int p1363, flint_java_sign **sign);
int flint_java_sign_update(flint_java_sign *sign, const uint8_t *input, size_t length);
// The signature length bound for an output buffer.
int flint_java_sign_size(const flint_java_sign *sign, size_t *length);
int flint_java_sign_finish(flint_java_sign *sign, uint8_t *output, size_t capacity, size_t *length);
int flint_java_verify_finish(flint_java_sign *sign, const uint8_t *signature, size_t length);
void flint_java_sign_close(flint_java_sign *sign);

// ECDH and XDH: the shared secret of a private key and a peer public key.
int flint_java_pkey_derive(const flint_java_pkey *key, const flint_java_pkey *peer, uint8_t *output, size_t capacity,
    size_t *length);

// RSA encryption and decryption with PKCS#1 v1.5, OAEP or no padding.
int flint_java_rsa_crypt(const flint_java_pkey *key, int encrypt, int padding, const char *oaep_digest,
    size_t oaep_digest_length, const char *mgf1, size_t mgf1_length, const uint8_t *label, size_t label_length,
    const uint8_t *input, size_t length, uint8_t *output, size_t capacity, size_t *written);
// The RSA modulus size in bytes, the output size of rsa_crypt.
int flint_java_rsa_size(const flint_java_pkey *key, size_t *length);

#endif
