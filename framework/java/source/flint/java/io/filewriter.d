/*
 * Copyright (c) 1996, 2021, Oracle and/or its affiliates. All rights reserved.
 * DO NOT ALTER OR REMOVE COPYRIGHT NOTICES OR THIS FILE HEADER.
 *
 * This code is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License version 2 only, as
 * published by the Free Software Foundation.  Oracle designates this
 * particular file as subject to the "Classpath" exception as provided
 * by Oracle in the LICENSE file that accompanied this code.
 *
 * This code is distributed in the hope that it will be useful, but WITHOUT
 * ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
 * FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
 * version 2 for more details (a copy is included in the LICENSE file that
 * accompanied this code).
 *
 * You should have received a copy of the GNU General Public License version
 * 2 along with this work; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA.
 *
 * Please contact Oracle, 500 Oracle Parkway, Redwood Shores, CA 94065 USA
 * or visit www.oracle.com if you need additional information or have any
 * questions.
 */
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/io/
// FileWriter.java
// Modified by the Flint authors.

/// The Java type `java.io.FileWriter`.
module flint.java.io.filewriter;

import flint.java.io.file : File;
import flint.java.io.filedescriptor : FileDescriptor;
import flint.java.io.filenotfoundexception : FileNotFoundException;
import flint.java.io.fileoutputstream : FileOutputStream;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.io.outputstreamwriter : OutputStreamWriter;
import flint.java.nio.charset : Charset;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.io.FileWriter sha256:5cd252d320f68a34f234d9c6c0f27705b61f92b4a237d3a80ec404685836704a
/// Writes text to character files using a default buffer size. Encoding from characters to bytes uses either a
/// specified `charset` or the `default charset`. Whether or not a file is available or may be created depends upon the
/// underlying platform. Some platforms, in particular, allow a file to be opened for writing by only one `FileWriter`
/// (or other file-writing object) at a time. In such situations the constructors in this class will fail if the file
/// involved is already open. The `FileWriter` is meant for writing streams of characters. For writing streams of raw
/// bytes, consider using a `FileOutputStream`.
class FileWriter : OutputStreamWriter
{
    /// Constructs a `FileWriter` given a file name, using the `default charset`
    this(string fileName)
    {
        // port:translated java.io.FileWriter#<init>(String): B3 B12 B23 B34
        super(new FileOutputStream(fileName));
    }

    /// Constructs a `FileWriter` given a file name and a boolean indicating whether to append the data written, using
    /// the `default charset`.
    this(string fileName, bool append)
    {
        // port:translated java.io.FileWriter#<init>(String,boolean): B3 B12 B23 B34
        super(new FileOutputStream(fileName, append));
    }

    /// Constructs a `FileWriter` given the `File` to write, using the `default charset`
    this(File file)
    {
        // port:translated java.io.FileWriter#<init>(File): B3 B12 B23 B34
        super(new FileOutputStream(file));
    }

    /// Constructs a `FileWriter` given the `File` to write and a boolean indicating whether to append the data written,
    /// using the `default charset`.
    this(File file, bool append)
    {
        // port:translated java.io.FileWriter#<init>(File,boolean): B3 B12 B23 B34
        super(new FileOutputStream(file, append));
    }

    /// Constructs a `FileWriter` given a file descriptor, using the `default charset`.
    this(FileDescriptor fd)
    {
        // port:translated java.io.FileWriter#<init>(FileDescriptor): B3 B12 B23 B34
        super(new FileOutputStream(fd));
    }

    /// Constructs a `FileWriter` given a file name and `charset`.
    this(string fileName, Charset charset)
    {
        // port:translated java.io.FileWriter#<init>(String,Charset): B3 B12 B23 B34
        super(new FileOutputStream(fileName), charset);
    }

    /// Constructs a `FileWriter` given a file name, `charset` and a boolean indicating whether to append the data
    /// written.
    this(string fileName, Charset charset, bool append)
    {
        // port:translated java.io.FileWriter#<init>(String,Charset,boolean): B3 B12 B23 B34
        super(new FileOutputStream(fileName, append), charset);
    }

    /// Constructs a `FileWriter` given the `File` to write and `charset`.
    this(File file, Charset charset)
    {
        // port:translated java.io.FileWriter#<init>(File,Charset): B3 B12 B23 B34
        super(new FileOutputStream(file), charset);
    }

    /// Constructs a `FileWriter` given the `File` to write, `charset` and a boolean indicating whether to append the
    /// data written.
    this(File file, Charset charset, bool append)
    {
        // port:translated java.io.FileWriter#<init>(File,Charset,boolean): B3 B12 B23 B34
        super(new FileOutputStream(file, append), charset);
    }
}

@("port:oracle java.io.FileWriter#<init>(File)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import flint.java.internal.oraclesandbox : OracleSandbox;

    auto sandbox = OracleSandbox.enter(); // the files the cases create go in a private directory
    scope (exit)
        sandbox.leave();
    assert(threw!NullPointerException(collectException(new FileWriter(cast(File) null))));
}

@("port:oracle java.io.FileWriter#<init>(File,Charset)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import flint.java.internal.oraclesandbox : OracleSandbox;

    auto sandbox = OracleSandbox.enter(); // the files the cases create go in a private directory
    scope (exit)
        sandbox.leave();
    assert(threw!NullPointerException(collectException(new FileWriter(cast(File) null, Charset.forName("UTF-8")))));
    {
        auto thrown = collectException(new FileWriter(cast(File) null, Charset.forName("ISO-8859-1")));
        assert(threw!NullPointerException(thrown));
    }
    assert(threw!NullPointerException(collectException(new FileWriter(cast(File) null, Charset.forName("UTF-16")))));
}

@("port:oracle java.io.FileWriter#<init>(File,Charset,boolean)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import flint.java.internal.oraclesandbox : OracleSandbox;

    auto sandbox = OracleSandbox.enter(); // the files the cases create go in a private directory
    scope (exit)
        sandbox.leave();
    {
        auto thrown = collectException(new FileWriter(cast(File) null, Charset.forName("UTF-8"), true));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new FileWriter(cast(File) null, Charset.forName("UTF-8"), false));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new FileWriter(cast(File) null, Charset.forName("ISO-8859-1"), true));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new FileWriter(cast(File) null, Charset.forName("ISO-8859-1"), false));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new FileWriter(cast(File) null, Charset.forName("UTF-16"), true));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new FileWriter(cast(File) null, Charset.forName("UTF-16"), false));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle java.io.FileWriter#<init>(File,boolean)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import flint.java.internal.oraclesandbox : OracleSandbox;

    auto sandbox = OracleSandbox.enter(); // the files the cases create go in a private directory
    scope (exit)
        sandbox.leave();
    assert(threw!NullPointerException(collectException(new FileWriter(cast(File) null, true))));
    assert(threw!NullPointerException(collectException(new FileWriter(cast(File) null, false))));
}

@("port:oracle java.io.FileWriter#<init>(FileDescriptor)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import flint.java.internal.oraclesandbox : OracleSandbox;

    auto sandbox = OracleSandbox.enter(); // the files the cases create go in a private directory
    scope (exit)
        sandbox.leave();
    assert(threw!NullPointerException(collectException(new FileWriter(cast(FileDescriptor) null))));
}

@("port:oracle java.io.FileWriter#<init>(String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import flint.java.internal.oraclesandbox : OracleSandbox;

    auto sandbox = OracleSandbox.enter(); // the files the cases create go in a private directory
    scope (exit)
        sandbox.leave();
    assert(threw!FileNotFoundException(collectException(new FileWriter(""))));
    new FileWriter("a");
    new FileWriter("abc");
    new FileWriter("ABC");
    new FileWriter("a-b");
    new FileWriter("rwx");
    new FileWriter("rw-r--r--");
    new FileWriter("0");
    new FileWriter("123");
    new FileWriter("-1");
    new FileWriter(" ");
    new FileWriter("\u00E9t\u00E9");
    new FileWriter("\U0001F600");
    new FileWriter("\uFFFD");
}

@("port:oracle java.io.FileWriter#<init>(String,Charset)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import flint.java.internal.oraclesandbox : OracleSandbox;

    auto sandbox = OracleSandbox.enter(); // the files the cases create go in a private directory
    scope (exit)
        sandbox.leave();
    assert(threw!FileNotFoundException(collectException(new FileWriter("", Charset.forName("UTF-8")))));
    assert(threw!FileNotFoundException(collectException(new FileWriter("", Charset.forName("ISO-8859-1")))));
    assert(threw!FileNotFoundException(collectException(new FileWriter("", Charset.forName("UTF-16")))));
    new FileWriter("a", Charset.forName("UTF-8"));
    new FileWriter("a", Charset.forName("ISO-8859-1"));
    new FileWriter("a", Charset.forName("UTF-16"));
    new FileWriter("abc", Charset.forName("UTF-8"));
    new FileWriter("abc", Charset.forName("ISO-8859-1"));
    new FileWriter("abc", Charset.forName("UTF-16"));
    new FileWriter("ABC", Charset.forName("UTF-8"));
    new FileWriter("ABC", Charset.forName("ISO-8859-1"));
    new FileWriter("ABC", Charset.forName("UTF-16"));
    new FileWriter("a-b", Charset.forName("UTF-8"));
    new FileWriter("a-b", Charset.forName("ISO-8859-1"));
    new FileWriter("a-b", Charset.forName("UTF-16"));
    new FileWriter("rwx", Charset.forName("UTF-8"));
    new FileWriter("rwx", Charset.forName("ISO-8859-1"));
    new FileWriter("rwx", Charset.forName("UTF-16"));
    new FileWriter("rw-r--r--", Charset.forName("UTF-8"));
    new FileWriter("rw-r--r--", Charset.forName("ISO-8859-1"));
    new FileWriter("rw-r--r--", Charset.forName("UTF-16"));
    new FileWriter("0", Charset.forName("UTF-8"));
    new FileWriter("0", Charset.forName("ISO-8859-1"));
    new FileWriter("0", Charset.forName("UTF-16"));
    new FileWriter("123", Charset.forName("UTF-8"));
    new FileWriter("123", Charset.forName("ISO-8859-1"));
    new FileWriter("123", Charset.forName("UTF-16"));
    new FileWriter("-1", Charset.forName("UTF-8"));
    new FileWriter("-1", Charset.forName("ISO-8859-1"));
    new FileWriter("-1", Charset.forName("UTF-16"));
    new FileWriter(" ", Charset.forName("UTF-8"));
    new FileWriter(" ", Charset.forName("ISO-8859-1"));
    new FileWriter(" ", Charset.forName("UTF-16"));
    new FileWriter("\u00E9t\u00E9", Charset.forName("UTF-8"));
    new FileWriter("\u00E9t\u00E9", Charset.forName("ISO-8859-1"));
    new FileWriter("\u00E9t\u00E9", Charset.forName("UTF-16"));
    new FileWriter("\U0001F600", Charset.forName("UTF-8"));
    new FileWriter("\U0001F600", Charset.forName("ISO-8859-1"));
    new FileWriter("\U0001F600", Charset.forName("UTF-16"));
    new FileWriter("\uFFFD", Charset.forName("UTF-8"));
    new FileWriter("\uFFFD", Charset.forName("ISO-8859-1"));
    new FileWriter("\uFFFD", Charset.forName("UTF-16"));
}

@("port:oracle java.io.FileWriter#<init>(String,Charset,boolean)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import flint.java.internal.oraclesandbox : OracleSandbox;

    auto sandbox = OracleSandbox.enter(); // the files the cases create go in a private directory
    scope (exit)
        sandbox.leave();
    assert(threw!FileNotFoundException(collectException(new FileWriter("", Charset.forName("UTF-8"), true))));
    new FileWriter("a", Charset.forName("ISO-8859-1"), false);
    new FileWriter("abc", Charset.forName("UTF-16"), true);
    new FileWriter("ABC", Charset.forName("UTF-8"), false);
    new FileWriter("a-b", Charset.forName("ISO-8859-1"), true);
    new FileWriter("rwx", Charset.forName("UTF-16"), false);
    new FileWriter("rw-r--r--", Charset.forName("UTF-8"), true);
    new FileWriter("0", Charset.forName("ISO-8859-1"), false);
    new FileWriter("123", Charset.forName("UTF-16"), true);
    new FileWriter("-1", Charset.forName("UTF-8"), false);
    new FileWriter(" ", Charset.forName("ISO-8859-1"), true);
    new FileWriter("\u00E9t\u00E9", Charset.forName("UTF-16"), false);
    new FileWriter("\U0001F600", Charset.forName("UTF-8"), true);
    new FileWriter("\uFFFD", Charset.forName("ISO-8859-1"), false);
    new FileWriter(" ", Charset.forName("UTF-8"), true);
    new FileWriter("a-b", Charset.forName("UTF-8"), true);
    new FileWriter("\uFFFD", Charset.forName("UTF-8"), false);
    new FileWriter("0", Charset.forName("UTF-8"), true);
    new FileWriter("rwx", Charset.forName("UTF-16"), false);
    new FileWriter("ABC", Charset.forName("UTF-8"), true);
    new FileWriter("0", Charset.forName("UTF-16"), true);
    new FileWriter("ABC", Charset.forName("ISO-8859-1"), false);
    new FileWriter("\U0001F600", Charset.forName("UTF-16"), true);
    new FileWriter("\U0001F600", Charset.forName("ISO-8859-1"), false);
    new FileWriter("rw-r--r--", Charset.forName("UTF-16"), true);
    new FileWriter("a", Charset.forName("ISO-8859-1"), true);
    new FileWriter("\U0001F600", Charset.forName("UTF-8"), false);
    assert(threw!FileNotFoundException(collectException(new FileWriter("", Charset.forName("UTF-8"), true))));
    new FileWriter("rwx", Charset.forName("ISO-8859-1"), false);
    new FileWriter(" ", Charset.forName("ISO-8859-1"), true);
    new FileWriter("rwx", Charset.forName("ISO-8859-1"), true);
    new FileWriter("rw-r--r--", Charset.forName("UTF-16"), false);
    assert(threw!FileNotFoundException(collectException(new FileWriter("", Charset.forName("UTF-8"), true))));
    new FileWriter("ABC", Charset.forName("UTF-8"), false);
    new FileWriter("\U0001F600", Charset.forName("UTF-8"), true);
    new FileWriter("rw-r--r--", Charset.forName("UTF-8"), false);
    new FileWriter("a", Charset.forName("UTF-16"), false);
    new FileWriter("rwx", Charset.forName("UTF-8"), false);
    new FileWriter(" ", Charset.forName("UTF-8"), true);
    new FileWriter("-1", Charset.forName("UTF-8"), false);
    new FileWriter("\U0001F600", Charset.forName("UTF-16"), false);
    new FileWriter(" ", Charset.forName("UTF-16"), false);
    new FileWriter("a", Charset.forName("ISO-8859-1"), true);
    new FileWriter(" ", Charset.forName("UTF-8"), true);
    new FileWriter("\U0001F600", Charset.forName("UTF-8"), true);
    new FileWriter("123", Charset.forName("ISO-8859-1"), true);
    new FileWriter("rw-r--r--", Charset.forName("ISO-8859-1"), true);
    new FileWriter("rw-r--r--", Charset.forName("ISO-8859-1"), false);
}

@("port:oracle java.io.FileWriter#<init>(String,boolean)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import flint.java.internal.oraclesandbox : OracleSandbox;

    auto sandbox = OracleSandbox.enter(); // the files the cases create go in a private directory
    scope (exit)
        sandbox.leave();
    assert(threw!FileNotFoundException(collectException(new FileWriter("", true))));
    assert(threw!FileNotFoundException(collectException(new FileWriter("", false))));
    new FileWriter("a", true);
    new FileWriter("a", false);
    new FileWriter("abc", true);
    new FileWriter("abc", false);
    new FileWriter("ABC", true);
    new FileWriter("ABC", false);
    new FileWriter("a-b", true);
    new FileWriter("a-b", false);
    new FileWriter("rwx", true);
    new FileWriter("rwx", false);
    new FileWriter("rw-r--r--", true);
    new FileWriter("rw-r--r--", false);
    new FileWriter("0", true);
    new FileWriter("0", false);
    new FileWriter("123", true);
    new FileWriter("123", false);
    new FileWriter("-1", true);
    new FileWriter("-1", false);
    new FileWriter(" ", true);
    new FileWriter(" ", false);
    new FileWriter("\u00E9t\u00E9", true);
    new FileWriter("\u00E9t\u00E9", false);
    new FileWriter("\U0001F600", true);
    new FileWriter("\U0001F600", false);
    new FileWriter("\uFFFD", true);
    new FileWriter("\uFFFD", false);
}
// port:end
