// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// The OpenSSL work the Cipher probe links, called directly: the probe's cap measures only Flint's part.
module cipher_control;

private struct EvpCipher;
private struct EvpCipherContext;

pragma(mangle, "EVP_CIPHER_fetch") extern (C) private EvpCipher* cipherFetch(void* context,
        const(char)* name, const(char)* properties);
pragma(mangle, "EVP_CIPHER_get_block_size") extern (C) private int blockSize(const(EvpCipher)* cipher);
pragma(mangle, "EVP_CIPHER_free") extern (C) private void cipherFree(EvpCipher* cipher);
pragma(mangle, "EVP_CIPHER_CTX_new") extern (C) private EvpCipherContext* contextNew();
pragma(mangle, "EVP_CIPHER_CTX_free") extern (C) private void contextFree(EvpCipherContext* context);

int main(string[] arguments)
{
    auto cipher = cipherFetch(null, arguments.length > 1 ? "AES-256-CBC" : "AES-128-GCM", null);
    auto context = contextNew();
    const size = cipher is null ? 0 : blockSize(cipher);
    contextFree(context);
    cipherFree(cipher);
    return size == 1 || size == 16 ? 0 : 1;
}
