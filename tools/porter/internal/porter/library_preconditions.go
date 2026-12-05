// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import "strings"

// preconditionsModule is the runtime module of jdk.internal.util.Preconditions' checks (CL100): library.json's
// Preconditions intrinsics name it.
const preconditionsModule = "preconditions"

// preconditionsText is the runtime preconditions module (CL100): Preconditions.checkIndex, checkFromToIndex and
// checkFromIndexSize on int and long, as OpenJDK 21 checks, with its outOfBoundsMessage texts. The formatter the
// Java call passes (AIOOBE_FORMATTER, SIOOBE_FORMATTER, IOOBE_FORMATTER or null) is the template argument, which
// picks the exception class: library.json's formatters map each field to it, so no BiFunction object is made. The
// module is apart from `arrays` (which flint:java-throwables holds) so only a caller reads it.
func preconditionsText(p string, aioobe, sioobe, ioobe [2]string) string {
	return strings.NewReplacer("PREFIX.", p, "AIOOBE_MODULE", aioobe[0], "AIOOBE_CLASS", aioobe[1],
		"SIOOBE_MODULE", sioobe[0], "SIOOBE_CLASS", sioobe[1], "IOOBE_MODULE", ioobe[0], "IOOBE_CLASS", ioobe[1]).
		Replace(preconditionsD)
}

const preconditionsD = `/// jdk.internal.util.Preconditions' index checks (CL100).
module PREFIX.preconditions;

import PREFIX.strings : javaString;
import AIOOBE_MODULE : AIOOBE_CLASS;
import SIOOBE_MODULE : SIOOBE_CLASS;
import IOOBE_MODULE : IOOBE_CLASS;

@safe:

/// ` + "`Preconditions.checkIndex(index, length, formatter)`" + `: index, or the formatter's exception with
/// "Index i out of bounds for length n".
T javaCheckIndex(string kind, T)(T index, T length) pure
{
    if (index < 0 || index >= length)
        throw outOfBounds!kind("Index " ~ javaString(index) ~ " out of bounds for length " ~ javaString(length));
    return index;
}

/// ` + "`Preconditions.checkFromToIndex(fromIndex, toIndex, length, formatter)`" + `: fromIndex, or
/// "Range [f, t) out of bounds for length n".
T javaCheckFromToIndex(string kind, T)(T fromIndex, T toIndex, T length) pure
{
    if (fromIndex < 0 || fromIndex > toIndex || toIndex > length)
        throw outOfBounds!kind("Range [" ~ javaString(fromIndex) ~ ", " ~ javaString(toIndex) ~
                ") out of bounds for length " ~ javaString(length));
    return fromIndex;
}

/// ` + "`Preconditions.checkFromIndexSize(fromIndex, size, length, formatter)`" + `: fromIndex, or
/// "Range [f, f + s) out of bounds for length n".
T javaCheckFromIndexSize(string kind, T)(T fromIndex, T size, T length) pure
{
    if ((length | fromIndex | size) < 0 || size > length - fromIndex)
        throw outOfBounds!kind("Range [" ~ javaString(fromIndex) ~ ", " ~ javaString(fromIndex) ~ " + " ~
                javaString(size) ~ ") out of bounds for length " ~ javaString(length));
    return fromIndex;
}

// the exception the formatter names: Preconditions' outOfBoundsExceptionFormatter over its constructor (a null
// formatter is IndexOutOfBoundsException's, as IOOBE_FORMATTER)
pragma(inline, false) private Throwable outOfBounds(string kind)(string message) pure
{
    static if (kind == "AIOOBE")
        return new AIOOBE_CLASS(message);
    else static if (kind == "SIOOBE")
        return new SIOOBE_CLASS(message);
    else
    {
        static assert(kind == "IOOBE", "an unknown formatter");
        return new IOOBE_CLASS(message);
    }
}
`
