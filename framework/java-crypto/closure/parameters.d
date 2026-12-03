// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// Links what registering SunJCE's cipher parameters costs a composition root (D-JDK-19).
module parameters_probe;

import flint.javax.crypto.parameters : registerCipherParameters;

@safe:

int main(string[] args)
{
    registerCipherParameters();
    return args.length > 0 ? 0 : 1;
}
