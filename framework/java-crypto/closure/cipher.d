// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// Links what resolving a cipher transformation costs: Cipher.getInstance, the build-time table and the engine SPI.
module cipher_probe;

import flint.javax.crypto.cipher : Cipher;

int main(string[] arguments)
{
    return Cipher.getInstance(arguments.length > 1 ? arguments[1] : "AES/GCM/NoPadding").getBlockSize() == 16 ? 0 : 1;
}
