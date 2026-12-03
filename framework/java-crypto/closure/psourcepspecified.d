// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// Links what naming `PSourcePSpecified` at run time costs.
module psourcepspecified_probe;

import flint.javax.crypto.spec.psourcepspecified : PSourcePSpecified;

@safe:

int main(string[] args)
{
    return args.length > 0 && typeid(PSourcePSpecified).toString().length > 0 ? 0 : 1;
}
