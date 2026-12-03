// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import flint.java.nio.file.accessdeniedexception : AccessDeniedException;

@safe:

int main(string[] args)
{
    auto failure = new AccessDeniedException(args[0], null, args.length > 1 ? "denied" : null);
    return cast(int)(failure.getMessage().length & 127);
}
