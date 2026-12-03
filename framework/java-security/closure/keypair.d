// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// Links what naming `KeyPair` at run time costs.
module keypair_probe;

import flint.java.security.keypair : KeyPair;

@safe:

int main(string[] args)
{
    return args.length > 0 && typeid(KeyPair).toString().length > 0 ? 0 : 1;
}
