/*
 * Copyright (c) 2022, Oracle and/or its affiliates. All rights reserved.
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
// MatchException.java
// Modified by the Flint authors.

/// The Java type `java.lang.MatchException`.
module flint.java.lang.matchexception;

import flint.java.lang.runtimeexception : RuntimeException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.MatchException sha256:6ac139602a5a3448aab17114b8e119446161066e21d6d0df0dc3f4a460118968
/// Thrown to indicate an unexpected failure in pattern matching. `MatchException` may be thrown when an exhaustive
/// pattern matching language construct (such as a `switch` expression) encounters a value that does not match any of
/// the specified patterns at run time, even though the construct has been deemed exhaustive. This is intentional and
/// can arise from a number of cases: Separate compilation anomalies, where parts of the type hierarchy that the
/// patterns reference have been changed, but the pattern matching construct has not been recompiled. For example, if a
/// sealed interface has a different set of permitted subtypes at run time than it had at compile time, or if an enum
/// class has a different set of enum constants at runtime than it had at compile time, or if the type hierarchy has
/// been changed in some incompatible way between compile time and run time. `null` values and nested patterns involving
/// sealed classes. If, for example, an interface `I` is `sealed` with two permitted subclasses `A` and `B`, and a
/// record class `R` has a single component of type `I`, then the two record patterns `R(A a)` and `R(B b)` together are
/// considered to be exhaustive for the type `R`, but neither of these patterns will match against the result of `new
/// R(null)`. `null` values and nested record patterns. Given a record class `S` with a single component of type `T`,
/// where `T` is another record class with a single component of type `String`, then the nested record pattern `R(S(var
/// s))` is considered exhaustive for the type `R` but it does not match against the result of `new R(null)` (whereas it
/// does match against the result of `new R(new S(null))` does). `MatchException` may also be thrown by the process of
/// pattern matching a value against a pattern. For example, pattern matching involving a record pattern may require
/// accessor methods to be implicitly invoked in order to extract the component values. If any of these accessor methods
/// throws an exception, pattern matching completes abruptly and throws `MatchException`. The original exception will be
/// set as a `cause` of the `MatchException`. No `suppressed` exceptions will be recorded.
final class MatchException : RuntimeException
{
    /// Constructs an `MatchException` with the specified detail message and cause.
    this(string message, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.MatchException#<init>(String,Throwable): B3 B23
        super(message, cause, file, line);
    }

    this()(string message, typeof(null) cause, string file = __FILE__, size_t line = __LINE__)
    {
        // compiler:forward java.lang.MatchException#<init>(String,Throwable)@null
        this(message, cast(Throwable) null, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.MatchException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.MatchException"; // Java's getClass().getName()
    }
}
// port:end
