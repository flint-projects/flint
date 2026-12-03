// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// Links what naming `KeyAgreement` at run time costs.
module keyagreement_probe;

import flint.javax.crypto.keyagreement : KeyAgreement;

@safe:

int main(string[] args)
{
    return args.length > 0 && typeid(KeyAgreement).toString().length > 0 ? 0 : 1;
}
