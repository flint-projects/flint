// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// FileSystemException and its subclasses against values recorded on Temurin 21.0.13.
module file_system_exception_test;

import flint.java.lang.runtimeexception : javaToString;
import flint.java.nio.file.accessdeniedexception : AccessDeniedException;
import flint.java.nio.file.filealreadyexistsexception : FileAlreadyExistsException;
import flint.java.nio.file.filesystemexception : FileSystemException;
import flint.java.nio.file.nosuchfileexception : NoSuchFileException;

@safe:

@("FileSystemException formats file, other file and reason as Java does")
unittest
{
    assert(new FileSystemException("a", "b", "r").getMessage() == "a -> b: r");
    assert(new FileSystemException(null, null, "r").getMessage() == "r");
    assert(new FileSystemException(null, null, null).getMessage() is null);
    assert(new FileSystemException("a").getMessage() == "a");
    assert(new FileSystemException(null, "b", null).getMessage() == " -> b");
    assert(new FileSystemException(null).getMessage() is null);
    auto failure = new FileSystemException("a", "b", "r");
    assert(failure.getFile() == "a" && failure.getOtherFile() == "b" && failure.getReason() == "r");
    assert(new FileAlreadyExistsException("x").getReason() is null);
}

@("toString names the D class, as the other java.nio leaves outside flint:java do")
unittest
{
    enum prefix = "flint.java.nio.file.";
    assert(javaToString(new NoSuchFileException("x")) == prefix ~ "nosuchfileexception.NoSuchFileException: x");
    assert(javaToString(new AccessDeniedException("x", "y",
            "z")) == prefix ~ "accessdeniedexception.AccessDeniedException: x -> y: z");
    assert(javaToString(new FileAlreadyExistsException(
            "x")) == prefix ~ "filealreadyexistsexception.FileAlreadyExistsException: x");
    assert(javaToString(new FileSystemException("x")) == prefix ~ "filesystemexception.FileSystemException: x");
}
