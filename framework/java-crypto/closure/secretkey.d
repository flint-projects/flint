// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// Links what naming `SecretKey` at run time costs.
module secretkey_probe;

import flint.javax.crypto.secretkey : SecretKey;

@safe:

int main(string[] args)
{
    return args.length > 0 && typeid(SecretKey).toString().length > 0 ? 0 : 1;
}
