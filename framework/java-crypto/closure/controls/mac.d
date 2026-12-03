// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// The OpenSSL work the Mac probe needs, called directly: the probe's cap measures only Flint's part.
module mac_control;

private struct EvpMac;
private struct EvpMd;

pragma(mangle, "EVP_MAC_fetch") extern (C) private EvpMac* macFetch(void* context, const(char)* name,
        const(char)* properties);
pragma(mangle, "EVP_MAC_free") extern (C) private void macFree(EvpMac* mac);
pragma(mangle, "EVP_MD_fetch") extern (C) private EvpMd* mdFetch(void* context, const(char)* name,
        const(char)* properties);
pragma(mangle, "EVP_MD_get_size") extern (C) private int mdSize(const(EvpMd)* md);
pragma(mangle, "EVP_MD_free") extern (C) private void mdFree(EvpMd* md);

int main(string[] arguments)
{
    auto md = mdFetch(null, arguments.length > 1 ? "SHA2-512" : "SHA2-256", null);
    auto mac = macFetch(null, "HMAC", null);
    const size = md is null ? 0 : mdSize(md);
    macFree(mac);
    mdFree(md);
    return mac !is null && size == 32 ? 0 : 1;
}
