// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module providerexception_control;

import flint.java.lang : RuntimeException;

@safe:
int main(string[] args)
{
    if (args.length < 2)
        return 1;
    auto failure = new RuntimeException(args[1]);
    return failure.msg == args[1] ? 0 : 1;
}
