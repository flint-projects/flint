// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import flint.java.nio.file.files : Files;

@safe:

int main(string[] args)
{
    // A probe imports only its leaf, so the Path argument is null: Files rejects it with Java's
    // NullPointerException after linking its metadata path.
    try
        return (Files.exists(null) ? 1 : 0) + (Files.isDirectory(null) ? 2 : 0);
    catch (Exception failure)
        return cast(int) args.length & 3;
}
