// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import flint.java.nio.file.filealreadyexistsexception : FileAlreadyExistsException;

@safe:

int main(string[] args)
{
    auto failure = new FileAlreadyExistsException(args[0]);
    return cast(int)((failure.getMessage().length + (failure.getOtherFile() is null ? 1 : 0)) & 127);
}
