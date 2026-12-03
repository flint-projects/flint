// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// Links what naming `Key` at run time costs.
module key_probe;

import flint.java.security.key : Key;

@safe:

int main(string[] args)
{
    return args.length > 0 && typeid(Key).toString().length > 0 ? 0 : 1;
}
