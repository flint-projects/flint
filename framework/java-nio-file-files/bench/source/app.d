// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import flint.java.nio.file.files : Files;
import flint.java.nio.file.path : Path;

@safe:

int main(string[] args)
{
    auto path = Path.of(args.length > 1 ? args[1] : args[0]);
    return (Files.exists(path) ? 1 : 0) + (Files.isDirectory(path) ? 2 : 0) + (Files.isReadable(path) ? 4 : 0);
}
