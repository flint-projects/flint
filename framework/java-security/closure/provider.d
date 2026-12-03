// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// Links what naming `Provider` at run time costs.
module provider_probe;

import flint.java.security.provider : Provider;

@safe:

int main(string[] args)
{
    return args.length > 0 && typeid(Provider).toString().length > 0 ? 0 : 1;
}
