// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import flint.java.nio.file.filesystemexception : FileSystemException;

@safe:

int main(string[] args)
{
    auto failure = new FileSystemException(args[0], args.length > 1 ? args[1] : null, "reason");
    return cast(int)((failure.getMessage().length + failure.getReason().length) & 127);
}
