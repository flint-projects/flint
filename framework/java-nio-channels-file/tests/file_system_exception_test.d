// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// FileSystemException and its subclasses against values recorded on Temurin 21.0.13.
module file_system_exception_test;

import flint.java.lang.throwable : javaToString;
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

@("toString prints the Java class name: the hand leaves extend the compiled IOException (ADR-038 cutover 2)")
unittest
{
    enum prefix = "java.nio.file.";
    assert(javaToString(new NoSuchFileException("x")) == prefix ~ "NoSuchFileException: x");
    assert(javaToString(new AccessDeniedException("x", "y", "z")) == prefix ~ "AccessDeniedException: x -> y: z");
    assert(javaToString(new FileAlreadyExistsException("x")) == prefix ~ "FileAlreadyExistsException: x");
    assert(javaToString(new FileSystemException("x")) == prefix ~ "FileSystemException: x");
}
