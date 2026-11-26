// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module generalsecurityexception_control;

@safe:
int main(string[] args)
{
    if (args.length < 2)
        return 1;
    auto failure = new Exception(args[1]);
    return failure.msg == args[1] ? 0 : 1;
}
