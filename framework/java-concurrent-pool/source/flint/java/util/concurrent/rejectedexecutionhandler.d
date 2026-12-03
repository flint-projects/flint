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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/concurrent/
// RejectedExecutionHandler.java
// Modified by the Flint authors.

/// The Java type `java.util.concurrent.RejectedExecutionHandler`.
module flint.java.util.concurrent.rejectedexecutionhandler;

import flint.java.lang.runnable : Runnable;
import flint.java.util.concurrent.threadpoolexecutor : ThreadPoolExecutor;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.util.concurrent.RejectedExecutionHandler sha256:daa3b129bec8cdd8241235a84acf6c038f48f9f3e5e607a8d6d0b84e92abf02d
/// A handler for tasks that cannot be executed by a `ThreadPoolExecutor`.
interface RejectedExecutionHandler
{
    /// Method that may be invoked by a `ThreadPoolExecutor` when `execute` cannot accept a task. This may occur when no
    /// more threads or queue slots are available because their bounds would be exceeded, or upon shutdown of the
    /// Executor. In the absence of other alternatives, the method may throw an unchecked `RejectedExecutionException`,
    /// which will be propagated to the caller of `execute`.
    void rejectedExecution(Runnable r, ThreadPoolExecutor executor);
}
// port:end
