/*
 * Copyright (c) 1996, 2020, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: openjdk-21.0.13/src/java.base/share/classes/java/io/
// OptionalDataException.java
// Modified by the Flint authors.

/// The Java type `java.io.OptionalDataException`.
module flint.java.io.optionaldataexception;

import flint.java.io.objectstreamexception : ObjectStreamException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.io.OptionalDataException sha256:9f8f46a57a24acf9ff818dd677df7ea5e1138d57d608633b74a0494be26d6e19
/// Exception indicating the failure of an object read operation due to unread primitive data, or the end of data
/// belonging to a serialized object in the stream. This exception may be thrown in two cases: An attempt was made to
/// read an object when the next element in the stream is primitive data. In this case, the OptionalDataException's
/// length field is set to the number of bytes of primitive data immediately readable from the stream, and the eof field
/// is set to false. An attempt was made to read past the end of data consumable by a class-defined readObject or
/// readExternal method. In this case, the OptionalDataException's eof field is set to true, and the length field is set
/// to 0.
class OptionalDataException : ObjectStreamException
{
    package this(int len, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.io.OptionalDataException#<init>(int): B2 B3 B9 B23
        super(line, file);
        eof = false;
        length = len;
    }

    package this(bool end, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.io.OptionalDataException#<init>(boolean): B2 B3 B9 B23
        super(line, file);
        length = 0;
        eof = end;
    }

    /// The number of bytes of primitive data available to be read in the current buffer.
    int length;
    /// True if there is no more data in the buffered part of the stream.
    bool eof;

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.io.OptionalDataException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.io.OptionalDataException"; // Java's getClass().getName()
    }
}
// port:end
