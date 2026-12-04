/*
 * Copyright (c) 2005, 2021, Oracle and/or its affiliates. All rights reserved.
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
/*
 *******************************************************************************
 * (C) Copyright IBM Corp. 1996-2005 - All Rights Reserved                     *
 *                                                                             *
 * The original version of this source code and documentation is copyrighted   *
 * and owned by IBM, These materials are provided under terms of a License     *
 * Agreement between IBM and Sun. This technology is protected by multiple     *
 * US and International patents. This notice and attribution to IBM may not    *
 * to removed.                                                                 *
 *******************************************************************************
 */
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/text/Normalizer.java
// Modified by the Flint authors: a hand port (the porter refuses the nested enum Form, R13), over the Normalizer
// engine (flint.java.text.internal.normalization) and the pinned utf8proc.

/++
Java SE 21 `java.text.Normalizer`: Unicode normalization into NFD, NFC, NFKD and NFKC, as Java 21's Unicode 15.0
data gives it.

`normalize` and `isNormalized` take a D `string` (Java's `String`) or a `CharSequence`, whose `toString()` they read,
as Java's do. A lone surrogate in Java's text is U+FFFD in Flint's (R14); both stay where they are in every form.
The engine needs the pinned utf8proc linked (`FlintNativeUtf8proc`); without it, normalizing non-ASCII text throws
`UnsupportedOperationException`.
+/
module flint.java.text.normalizer;

import flint.java.lang.charsequence : CharSequence;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.text.internal.normalization : isNormalizedText, normalizeText;

@safe:

/// Java's `java.text.Normalizer`: static normalization of text.
final class Normalizer
{
    @disable this();

    /// Java's `Normalizer.Form`: the Unicode normalization forms, in Java's declaration order.
    enum Form
    {
        NFD, /// Canonical decomposition.
        NFC, /// Canonical decomposition, followed by canonical composition.
        NFKD, /// Compatibility decomposition.
        NFKC, /// Compatibility decomposition, followed by canonical composition.
    }

    /// `Normalizer.normalize(src, form)`: `src` in the normalization form `form`.
    static string normalize(string src, Form form)
    {
        return normalizeText(src, form);
    }

    /// ditto, for a `CharSequence`; Java's `NullPointerException` for null.
    static string normalize(CharSequence src, Form form)
    {
        if (src is null)
            throw new NullPointerException();
        return normalize(src.toString(), form);
    }

    /// `Normalizer.isNormalized(src, form)`: whether `src` is already in the normalization form `form`.
    static bool isNormalized(string src, Form form)
    {
        return isNormalizedText(src, form);
    }

    /// ditto, for a `CharSequence`; Java's `NullPointerException` for null.
    static bool isNormalized(CharSequence src, Form form)
    {
        if (src is null)
            throw new NullPointerException();
        return isNormalized(src.toString(), form);
    }
}

private static immutable string[Normalizer.Form.max + 1] formNames = ["NFD", "NFC", "NFKD", "NFKC"];

/// `Normalizer.Form.name()` and `toString()`: the declared name (R20).
string name(Normalizer.Form form) pure nothrow @nogc
{
    return formNames[form];
}

/// `Normalizer.Form.ordinal()`: the position in declaration order (R20).
int ordinal(Normalizer.Form form) pure nothrow @nogc
{
    return cast(int) form;
}

/// `Normalizer.Form.values()`: a fresh array of the forms in declaration order (R20).
Normalizer.Form[] values() pure nothrow
{
    return [Normalizer.Form.NFD, Normalizer.Form.NFC, Normalizer.Form.NFKD, Normalizer.Form.NFKC];
}

/// `Normalizer.Form.valueOf(name)`: the form of that exact name (R20), or Java's `IllegalArgumentException`.
Normalizer.Form valueOf(scope const(char)[] spelling)
{
    foreach (i, candidate; formNames)
        if (candidate == spelling)
            return cast(Normalizer.Form) i;
    throw new IllegalArgumentException("No enum constant java.text.Normalizer.Form." ~ spelling.idup);
}

@("Normalizer.Form: Java's names, order and valueOf")
unittest
{
    import std.exception : collectException;

    assert(values() == [
        Normalizer.Form.NFD, Normalizer.Form.NFC, Normalizer.Form.NFKD, Normalizer.Form.NFKC
    ]);
    assert(name(Normalizer.Form.NFKC) == "NFKC" && ordinal(Normalizer.Form.NFKC) == 3);
    assert(valueOf("NFC") == Normalizer.Form.NFC);
    assert(collectException!IllegalArgumentException(valueOf("nfc"))
            .msg == "No enum constant java.text.Normalizer.Form.nfc");
    assert(Normalizer.normalize("plain ASCII", Normalizer.Form.NFKD) == "plain ASCII");
    assert(collectException!NullPointerException(Normalizer.normalize(cast(CharSequence) null,
            Normalizer.Form.NFC)) !is null);
}
