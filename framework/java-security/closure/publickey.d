// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// Links what naming `PublicKey` at run time costs.
module publickey_probe;

import flint.java.security.publickey : PublicKey;

@safe:

int main(string[] args)
{
    return args.length > 0 && typeid(PublicKey).toString().length > 0 ? 0 : 1;
}
