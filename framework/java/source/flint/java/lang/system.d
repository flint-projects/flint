// Ported from openjdk 21.0.13: src/java.base/share/classes/java/lang/System.java
/*
 * Copyright (c) 1994, 2023, Oracle and/or its affiliates. All rights reserved.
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
// Modified by the Flint authors: use the target platform's line separator and Flint's wall and monotonic clocks;
// arraycopy over typed arrays; getProperty from the platform without a mutable property table.
module flint.java.lang.system;

import flint.engine.aot.clock : monoNanos = nanoTime, wallMillis = currentTimeMillis;

@safe:

/// Process-wide system facilities.
struct System
{
    /// Read the wall clock in signed milliseconds since the Unix epoch.
    alias currentTimeMillis = wallMillis;

    /// Read the monotonic clock in nanoseconds from an arbitrary origin. Only differences between reads are meaningful.
    alias nanoTime = monoNanos;

    /// The target platform's initial line separator, independent of later property changes.
    static string lineSeparator() pure nothrow @nogc
    {
        version (Windows)
            return "\r\n";
        else
            return "\n";
    }

    /++
    Java's `System.arraycopy` over typed D arrays (R27 erasure is by element type here, so Java's
    `ArrayStoreException` for mismatched or non-array arguments can't arise): copy `length` elements of `src` from
    `srcPos` into `dest` from `destPos`, as if through a temporary copy when the ranges overlap. Out-of-range
    positions throw `ArrayIndexOutOfBoundsException` with HotSpot's messages ("arraycopy: source index -1 out of
    bounds for int[3]", "arraycopy: length -1 is negative", "arraycopy: last destination index 5 out of bounds for
    char[4]"), checked in HotSpot's order. A `null` array is an empty one (R26), where Java throws
    `NullPointerException`.
    +/
    static void arraycopy(S, T)(scope S[] src, int srcPos, scope T[] dest, int destPos, int length)
            if (is(S : T))
    {
        if (srcPos < 0 || destPos < 0 || length < 0)
        {
            if (srcPos < 0)
                throwArraycopy("arraycopy: source index " ~ decimal(
                        srcPos) ~ " out of bounds for " ~ arrayName!T(src.length));
            if (destPos < 0)
                throwArraycopy("arraycopy: destination index " ~ decimal(
                        destPos) ~ " out of bounds for " ~ arrayName!T(dest.length));
            throwArraycopy("arraycopy: length " ~ decimal(length) ~ " is negative");
        }
        const lastSource = cast(ulong) length + cast(uint) srcPos;
        const lastDestination = cast(ulong) length + cast(uint) destPos;
        if (lastSource > src.length)
            throwArraycopy("arraycopy: last source index " ~ decimal(
                    lastSource) ~ " out of bounds for " ~ arrayName!T(src.length));
        if (lastDestination > dest.length)
            throwArraycopy("arraycopy: last destination index " ~ decimal(
                    lastDestination) ~ " out of bounds for " ~ arrayName!T(dest.length));
        if (length == 0)
            return;
        auto from = src[srcPos .. srcPos + length];
        auto to = dest[destPos .. destPos + length];
        if (to.ptr > from.ptr)
            foreach_reverse (i; 0 .. length)
                to[i] = from[i];
        else
                    foreach (i; 0 .. length)
                        to[i] = from[i];
    }

    /++
    Java's `System.getProperty(key)`: the platform's value of a standard system property, or `null`. Flint has no
    mutable property table (no module-level mutable state), so the values are those the JDK computes at startup on
    this platform: `line.separator`, `file.separator`, `path.separator`, `os.name`, `os.arch`, `java.io.tmpdir`,
    `user.dir`, `user.home` (from `HOME`), `file.encoding` and `native.encoding` ("UTF-8"), `java.version`
    ("21.0.13", the Java SE API Flint implements) and `java.specification.version` ("21"). An empty key throws
    `IllegalArgumentException` "key can't be empty"; a `null` key is an empty one (R26), where Java throws
    `NullPointerException` "key can't be null".
    +/
    static string getProperty(string key)
    {
        import flint.engine.aot.host : currentDirectory, environmentVariable;
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;

        if (key.length == 0)
            throw new IllegalArgumentException("key can't be empty");
        foreach (property; fixedProperties)
            if (property[0] == key)
                return property[1];
        if (key == "user.dir")
            return currentDirectory();
        if (key == "user.home")
            return environmentVariable(homeVariable, "?");
        if (key == "java.io.tmpdir")
            return temporaryDirectory();
        return null;
    }

    /// Java's `System.getProperty(key, def)`: the property's value, or `def` when it has none.
    static string getProperty(string key, string def)
    {
        const value = getProperty(key);
        return value is null ? def : value;
    }

    // The properties whose value is fixed for the build target.
    private static immutable string[2][] fixedProperties = [
        ["line.separator", lineSeparator()], ["file.separator", fileSeparator],
        ["path.separator", pathSeparator], ["os.name", osName], ["os.arch", osArch],
        ["file.encoding", "UTF-8"], ["native.encoding", "UTF-8"], ["java.version", "21.0.13"],
        ["java.specification.version", "21"],
    ];

    private static string temporaryDirectory()
    {
        import flint.engine.aot.host : environmentVariable;

        version (Windows)
            return environmentVariable("TEMP", "C:\\Windows\\Temp");
        else version (OSX)
            return environmentVariable("TMPDIR", "/tmp/");
        else
            return "/tmp";
    }

    version (Windows)
    {
        private enum fileSeparator = "\\", pathSeparator = ";";
    }
    else
    {
        private enum fileSeparator = "/", pathSeparator = ":";
    }

    private enum string osName = () {
        version (linux)
            return "Linux";
        else version (OSX)
            return "Mac OS X";
        else version (Windows)
            return "Windows";
        else version (FreeBSD)
            return "FreeBSD";
        else
            return "Unknown";
    }();

    private enum string osArch = () {
        version (X86_64)
            return "amd64";
        else version (AArch64)
            return "aarch64";
        else version (X86)
            return "x86";
        else
            return "unknown";
    }();

    version (Windows)
        private enum homeVariable = "USERPROFILE";
    else
        private enum homeVariable = "HOME";
}

// The Java type name HotSpot prints for an array of T: "int[3]", or "object array[3]" for references.
private string arrayName(T)(size_t length) pure nothrow
{
    static if (is(T == bool))
        enum name = "boolean[";
    else static if (is(T == byte) || is(T == ubyte))
        enum name = "byte[";
    else static if (is(T == wchar))
        enum name = "char[";
    else static if (is(T == short) || is(T == ushort))
        enum name = "short[";
    else static if (is(T == int) || is(T == uint))
        enum name = "int[";
    else static if (is(T == long) || is(T == ulong))
        enum name = "long[";
    else static if (is(T == float))
        enum name = "float[";
    else static if (is(T == double))
        enum name = "double[";
    else static if (is(T == class) || is(T == interface))
        enum name = "object array[";
    else
        enum name = T.stringof ~ "[";
    return name ~ decimal(length) ~ "]";
}

private string decimal(long value) pure nothrow
{
    char[20] digits;
    size_t at = digits.length;
    ulong magnitude = value < 0 ? -cast(ulong) value : value;
    do
    {
        digits[--at] = cast(char)('0' + magnitude % 10);
        magnitude /= 10;
    }
    while (magnitude != 0);
    return (value < 0 ? "-" : "") ~ digits[at .. $].idup;
}

pragma(inline, false) private noreturn throwArraycopy(string message) pure
{
    import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;

    throw new ArrayIndexOutOfBoundsException(message);
}
