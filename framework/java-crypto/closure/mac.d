// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// Links what resolving an HMAC costs: Mac.getInstance, the build-time table and the OpenSSL HMAC shim.
module mac_probe;

import flint.javax.crypto.mac : Mac;

int main(string[] arguments)
{
    return Mac.getInstance(arguments.length > 1 ? arguments[1] : "HmacSHA256").getMacLength() == 32 ? 0 : 1;
}
