// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module flint.java.nio.file.files_test;

import flint.java.io : IOException;
import flint.java.lang : NullPointerException;
import flint.java.nio.file.files : Files;
import flint.java.nio.file.linkoption : LinkOption;
import flint.java.nio.file.path : Path;
import std.exception : collectException;

@safe:

enum testSource = __FILE_FULL_PATH__;

@("Files reports metadata for a regular file")
unittest
{
    auto file = Path.of(testSource);
    assert(Files.exists(file));
    assert(!Files.notExists(file));
    assert(Files.isRegularFile(file));
    assert(!Files.isDirectory(file));
    assert(!Files.isSymbolicLink(file));
    assert(Files.isReadable(file));
    assert(Files.size(file) > 0);
    assert(Files.getLastModifiedTime(file).toMillis() > 0);
}

@("Files distinguishes absence from an indeterminate metadata failure")
unittest
{
    auto missing = Path.of(testSource ~ "-flint-missing");
    assert(!Files.exists(missing));
    assert(Files.notExists(missing));
    assert(!Files.isReadable(missing));
    assert(!Files.isDirectory(missing));
    assert(!Files.isRegularFile(missing));
    assert(!Files.isSymbolicLink(missing));
    assert(collectException!IOException(Files.size(missing)) !is null);
    assert(collectException!IOException(Files.getLastModifiedTime(missing)) !is null);

    // A regular file as a parent component fails with ENOTDIR: not absent, and not knowable.
    auto child = Path.of(testSource, "child");
    assert(!Files.exists(child));
    assert(!Files.notExists(child));
    assert(collectException!IOException(Files.size(child)) !is null);
}

version (Posix) @("Files follows the default root and honours NOFOLLOW_LINKS")
unittest
{
    auto root = Path.of("/");
    assert(Files.exists(root));
    assert(Files.exists(root, LinkOption.NOFOLLOW_LINKS));
    assert(Files.isDirectory(root));
    assert(!Files.isRegularFile(root));
    assert(!Files.isSymbolicLink(root));
    assert(Files.isReadable(root));
    assert(Files.getLastModifiedTime(root).toMillis() > 0);
}

@("Files rejects a null path")
unittest
{
    assert(collectException!NullPointerException(Files.exists(null)) !is null);
    assert(collectException!NullPointerException(Files.notExists(null)) !is null);
    assert(collectException!NullPointerException(Files.isReadable(null)) !is null);
    assert(collectException!NullPointerException(Files.isDirectory(null)) !is null);
    assert(collectException!NullPointerException(Files.isRegularFile(null)) !is null);
    assert(collectException!NullPointerException(Files.isSymbolicLink(null)) !is null);
    assert(collectException!NullPointerException(Files.size(null)) !is null);
    assert(collectException!NullPointerException(Files.getLastModifiedTime(null)) !is null);
}
