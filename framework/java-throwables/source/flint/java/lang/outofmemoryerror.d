/*
 * Copyright (c) 1994, 2020, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: openjdk-21.0.13/src/java.base/share/classes/java/lang/
// OutOfMemoryError.java
// Modified by the Flint authors.

/// The Java type `java.lang.OutOfMemoryError`.
module flint.java.lang.outofmemoryerror;

import flint.java.lang.virtualmachineerror : VirtualMachineError;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.OutOfMemoryError sha256:8492a70e9880f7be74c72e059d743d4e272be131de6d7da2ec3fb1dbe3e473e1
/// Thrown when the Java Virtual Machine cannot allocate an object because it is out of memory, and no more memory could
/// be made available by the garbage collector. `OutOfMemoryError` objects may be constructed by the virtual machine as
/// if `Throwable, boolean, boolean) suppression were disabled and/or the stack trace was not writable`.
class OutOfMemoryError : VirtualMachineError
{
    /// Constructs an `OutOfMemoryError` with no detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.lang.OutOfMemoryError#<init>(): B23
        super(line, file);
    }

    /// Constructs an `OutOfMemoryError` with the specified detail message.
    this(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.OutOfMemoryError#<init>(String): B3 B23
        super(s, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.OutOfMemoryError#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.OutOfMemoryError"; // Java's getClass().getName()
    }
}
// port:end
