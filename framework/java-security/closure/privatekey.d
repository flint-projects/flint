// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// Links what naming `PrivateKey` at run time costs.
module privatekey_probe;

import flint.java.security.privatekey : PrivateKey;

@safe:

int main(string[] args)
{
    return args.length > 0 && typeid(PrivateKey).toString().length > 0 ? 0 : 1;
}
