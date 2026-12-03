// Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/concurrent/RecursiveAction.java
/*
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
 * This file is available under and governed by the GNU General Public
 * License version 2 only, as published by the Free Software Foundation.
 * However, the following notice accompanied the original version of this
 * file:
 *
 * Written by Doug Lea with assistance from members of JCP JSR-166
 * Expert Group and released to the public domain, as explained at
 * http://creativecommons.org/publicdomain/zero/1.0/
 */
// Modified by the Flint authors: Java's `ForkJoinTask<Void>` is `ForkJoinTask!Object` whose result is always
// null (R23).
/// Java's `RecursiveAction`: a resultless `ForkJoinTask` whose work is `compute`.
module flint.java.util.concurrent.recursiveaction;

import flint.java.util.concurrent.forkjointask : ForkJoinTask;

@safe:

/// A recursive resultless task: subclasses implement `compute`.
abstract class RecursiveAction : ForkJoinTask!Object
{
    /// A new task.
    this() pure nothrow @nogc
    {
    }

    /// The main computation performed by this task.
    protected abstract void compute();

    /// Always null: Java's `Void` result.
    final override Object getRawResult()
    {
        return null;
    }

    /// Requires a null completion value; has no effect.
    protected final override void setRawResult(Object mustBeNull)
    {
    }

    /// Run `compute`.
    protected final override bool exec()
    {
        compute();
        return true;
    }
}
