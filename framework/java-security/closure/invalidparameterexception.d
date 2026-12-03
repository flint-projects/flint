// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// Links what naming `InvalidParameterException` at run time costs.
module invalidparameterexception_probe;

import flint.java.security.invalidparameterexception : InvalidParameterException;

@safe:

int main(string[] args)
{
    return args.length > 0 && typeid(InvalidParameterException).toString().length > 0 ? 0 : 1;
}
