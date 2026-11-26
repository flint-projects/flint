// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module generalsecurityexception_probe;

import flint.java.security.generalsecurityexception : GeneralSecurityException;

@safe:

int main(string[] arguments)
{
    if (arguments.length < 2)
        return 1;
    auto failure = new GeneralSecurityException(arguments[1]);
    return failure.msg == arguments[1] ? 0 : 1;
}
