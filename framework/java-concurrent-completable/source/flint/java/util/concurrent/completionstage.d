// Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/concurrent/CompletionStage.java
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
// Modified by the Flint authors: D interfaces cannot hold virtual templates, so Java's abstract generic methods are
// final templates that run on the CompletableFuture behind the stage (D-JDK-17); an implementation provides
// `toCompletableFuture`.
/++
Java's `CompletionStage`: a stage of a possibly asynchronous computation, whose dependent stages run when it
completes. Each method takes the Java functional interface or the D delegate it stands for (R9).
+/
module flint.java.util.concurrent.completionstage;

import flint.java.lang.runnable : Runnable;
import flint.java.util.concurrent.completablefuture : CompletableFuture;
import flint.java.util.concurrent.executor : Executor;
import flint.java.util.function_.consumer : Consumer;
import flint.java.util.function_.function_ : Function;
import flint.java.util.function_ : BiConsumer, BiFunction;

@safe:

/// Java's `CompletionStage<T>`.
interface CompletionStage(T)
{
    /// A `CompletableFuture` with this stage's completion state: the future itself for a `CompletableFuture`.
    CompletableFuture!T toCompletableFuture();

    // The future the dependent stages hang on: this stage itself when it is a CompletableFuture (a minimal stage
    // included, so its dependents stay minimal), else the one `toCompletableFuture` returns.
    private final CompletableFuture!T asFuture()
    {
        auto self = cast(CompletableFuture!T) cast(Object) this;
        return self !is null ? self : toCompletableFuture();
    }

    /// A stage completed with `fn` of this stage's value.
    CompletionStage!U thenApply(U)(Function!(T, U) fn)
    {
        return asFuture().thenApply!U(fn);
    }

    /// ditto
    CompletionStage!U thenApply(U)(U delegate(T) @safe fn)
    {
        return asFuture().thenApply!U(fn);
    }

    /// A stage completed (with null) after `action` consumes this stage's value.
    CompletionStage!Object thenAccept()(Consumer!T action)
    {
        return asFuture().thenAccept(action);
    }

    /// ditto
    CompletionStage!Object thenAccept()(void delegate(T) @safe action)
    {
        return asFuture().thenAccept(action);
    }

    /// A stage completed (with null) after `action` runs.
    CompletionStage!Object thenRun()(Runnable action)
    {
        return asFuture().thenRun(action);
    }

    /// ditto
    CompletionStage!Object thenRun()(void delegate() @safe action)
    {
        return asFuture().thenRun(action);
    }

    /// A stage completed with `fn` of this and `other`'s values.
    CompletionStage!V thenCombine(U, V)(CompletionStage!U other, BiFunction!(T, U, V) fn)
    {
        return asFuture().thenCombine!(U, V)(other, fn);
    }

    /// ditto
    CompletionStage!V thenCombine(U, V)(CompletionStage!U other, V delegate(T, U) @safe fn)
    {
        return asFuture().thenCombine!(U, V)(other, fn);
    }

    /// A stage completed (with null) after `action` consumes this and `other`'s values.
    CompletionStage!Object thenAcceptBoth(U)(CompletionStage!U other, BiConsumer!(T, U) action)
    {
        return asFuture().thenAcceptBoth!U(other, action);
    }

    /// ditto
    CompletionStage!Object thenAcceptBoth(U)(CompletionStage!U other, void delegate(T, U) @safe action)
    {
        return asFuture().thenAcceptBoth!U(other, action);
    }

    /// A stage completed (with null) after `action` runs once this and `other` complete.
    CompletionStage!Object runAfterBoth(U)(CompletionStage!U other, Runnable action)
    {
        return asFuture().runAfterBoth!U(other, action);
    }

    /// ditto
    CompletionStage!Object runAfterBoth(U)(CompletionStage!U other, void delegate() @safe action)
    {
        return asFuture().runAfterBoth!U(other, action);
    }

    /// A stage completed with `fn` of whichever of this and `other` completes first.
    CompletionStage!U applyToEither(U)(CompletionStage!T other, Function!(T, U) fn)
    {
        return asFuture().applyToEither!U(other, fn);
    }

    /// ditto
    CompletionStage!U applyToEither(U)(CompletionStage!T other, U delegate(T) @safe fn)
    {
        return asFuture().applyToEither!U(other, fn);
    }

    /// A stage completed after `action` consumes whichever of this and `other` completes first.
    CompletionStage!Object acceptEither()(CompletionStage!T other, Consumer!T action)
    {
        return asFuture().acceptEither(other, action);
    }

    /// ditto
    CompletionStage!Object acceptEither()(CompletionStage!T other, void delegate(T) @safe action)
    {
        return asFuture().acceptEither(other, action);
    }

    /// A stage completed after `action` runs once either this or `other` completes.
    CompletionStage!Object runAfterEither(U)(CompletionStage!U other, Runnable action)
    {
        return asFuture().runAfterEither!U(other, action);
    }

    /// ditto
    CompletionStage!Object runAfterEither(U)(CompletionStage!U other, void delegate() @safe action)
    {
        return asFuture().runAfterEither!U(other, action);
    }

    /// A stage completed with the stage `fn` returns for this stage's value.
    CompletionStage!U thenCompose(U)(Function!(T, CompletionStage!U) fn)
    {
        return asFuture().thenCompose!U(fn);
    }

    /// ditto
    CompletionStage!U thenCompose(U)(CompletionStage!U delegate(T) @safe fn)
    {
        return asFuture().thenCompose!U(fn);
    }

    /// A stage completed with `fn` of this stage's value or exception.
    CompletionStage!U handle(U)(BiFunction!(T, Throwable, U) fn)
    {
        return asFuture().handle!U(fn);
    }

    /// ditto
    CompletionStage!U handle(U)(U delegate(T, Throwable) @safe fn)
    {
        return asFuture().handle!U(fn);
    }

    /// A stage with this stage's result, completed after `action` sees it.
    CompletionStage!T whenComplete()(BiConsumer!(T, Throwable) action)
    {
        return asFuture().whenComplete(action);
    }

    /// ditto
    CompletionStage!T whenComplete()(void delegate(T, Throwable) @safe action)
    {
        return asFuture().whenComplete(action);
    }

    /// A stage with this stage's value, or `fn` of its exception.
    CompletionStage!T exceptionally()(Function!(Throwable, T) fn)
    {
        return asFuture().exceptionally(fn);
    }

    /// ditto
    CompletionStage!T exceptionally()(T delegate(Throwable) @safe fn)
    {
        return asFuture().exceptionally(fn);
    }

    /// A stage with this stage's value, or completed with the stage `fn` returns for its exception.
    CompletionStage!T exceptionallyCompose()(Function!(Throwable, CompletionStage!T) fn)
    {
        return asFuture().exceptionallyCompose(fn);
    }

    /// ditto
    CompletionStage!T exceptionallyCompose()(CompletionStage!T delegate(Throwable) @safe fn)
    {
        return asFuture().exceptionallyCompose(fn);
    }

    /// A stage completed with `fn` of this stage's value. Run asynchronously.
    CompletionStage!U thenApplyAsync(U)(Function!(T, U) fn)
    {
        return asFuture().thenApplyAsync!U(fn);
    }

    /// ditto
    CompletionStage!U thenApplyAsync(U)(U delegate(T) @safe fn)
    {
        return asFuture().thenApplyAsync!U(fn);
    }

    /// A stage completed (with null) after `action` consumes this stage's value. Run asynchronously.
    CompletionStage!Object thenAcceptAsync()(Consumer!T action)
    {
        return asFuture().thenAcceptAsync(action);
    }

    /// ditto
    CompletionStage!Object thenAcceptAsync()(void delegate(T) @safe action)
    {
        return asFuture().thenAcceptAsync(action);
    }

    /// A stage completed (with null) after `action` runs. Run asynchronously.
    CompletionStage!Object thenRunAsync()(Runnable action)
    {
        return asFuture().thenRunAsync(action);
    }

    /// ditto
    CompletionStage!Object thenRunAsync()(void delegate() @safe action)
    {
        return asFuture().thenRunAsync(action);
    }

    /// A stage completed with `fn` of this and `other`'s values. Run asynchronously.
    CompletionStage!V thenCombineAsync(U, V)(CompletionStage!U other, BiFunction!(T, U, V) fn)
    {
        return asFuture().thenCombineAsync!(U, V)(other, fn);
    }

    /// ditto
    CompletionStage!V thenCombineAsync(U, V)(CompletionStage!U other, V delegate(T, U) @safe fn)
    {
        return asFuture().thenCombineAsync!(U, V)(other, fn);
    }

    /// A stage completed (with null) after `action` consumes this and `other`'s values. Run asynchronously.
    CompletionStage!Object thenAcceptBothAsync(U)(CompletionStage!U other, BiConsumer!(T, U) action)
    {
        return asFuture().thenAcceptBothAsync!U(other, action);
    }

    /// ditto
    CompletionStage!Object thenAcceptBothAsync(U)(CompletionStage!U other, void delegate(T, U) @safe action)
    {
        return asFuture().thenAcceptBothAsync!U(other, action);
    }

    /// A stage completed (with null) after `action` runs once this and `other` complete. Run asynchronously.
    CompletionStage!Object runAfterBothAsync(U)(CompletionStage!U other, Runnable action)
    {
        return asFuture().runAfterBothAsync!U(other, action);
    }

    /// ditto
    CompletionStage!Object runAfterBothAsync(U)(CompletionStage!U other, void delegate() @safe action)
    {
        return asFuture().runAfterBothAsync!U(other, action);
    }

    /// A stage completed with `fn` of whichever of this and `other` completes first. Run asynchronously.
    CompletionStage!U applyToEitherAsync(U)(CompletionStage!T other, Function!(T, U) fn)
    {
        return asFuture().applyToEitherAsync!U(other, fn);
    }

    /// ditto
    CompletionStage!U applyToEitherAsync(U)(CompletionStage!T other, U delegate(T) @safe fn)
    {
        return asFuture().applyToEitherAsync!U(other, fn);
    }

    /// A stage completed after `action` consumes whichever of this and `other` completes first. Run asynchronously.
    CompletionStage!Object acceptEitherAsync()(CompletionStage!T other, Consumer!T action)
    {
        return asFuture().acceptEitherAsync(other, action);
    }

    /// ditto
    CompletionStage!Object acceptEitherAsync()(CompletionStage!T other, void delegate(T) @safe action)
    {
        return asFuture().acceptEitherAsync(other, action);
    }

    /// A stage completed after `action` runs once either this or `other` completes. Run asynchronously.
    CompletionStage!Object runAfterEitherAsync(U)(CompletionStage!U other, Runnable action)
    {
        return asFuture().runAfterEitherAsync!U(other, action);
    }

    /// ditto
    CompletionStage!Object runAfterEitherAsync(U)(CompletionStage!U other, void delegate() @safe action)
    {
        return asFuture().runAfterEitherAsync!U(other, action);
    }

    /// A stage completed with the stage `fn` returns for this stage's value. Run asynchronously.
    CompletionStage!U thenComposeAsync(U)(Function!(T, CompletionStage!U) fn)
    {
        return asFuture().thenComposeAsync!U(fn);
    }

    /// ditto
    CompletionStage!U thenComposeAsync(U)(CompletionStage!U delegate(T) @safe fn)
    {
        return asFuture().thenComposeAsync!U(fn);
    }

    /// A stage completed with `fn` of this stage's value or exception. Run asynchronously.
    CompletionStage!U handleAsync(U)(BiFunction!(T, Throwable, U) fn)
    {
        return asFuture().handleAsync!U(fn);
    }

    /// ditto
    CompletionStage!U handleAsync(U)(U delegate(T, Throwable) @safe fn)
    {
        return asFuture().handleAsync!U(fn);
    }

    /// A stage with this stage's result, completed after `action` sees it. Run asynchronously.
    CompletionStage!T whenCompleteAsync()(BiConsumer!(T, Throwable) action)
    {
        return asFuture().whenCompleteAsync(action);
    }

    /// ditto
    CompletionStage!T whenCompleteAsync()(void delegate(T, Throwable) @safe action)
    {
        return asFuture().whenCompleteAsync(action);
    }

    /// A stage with this stage's value, or `fn` of its exception. Run asynchronously.
    CompletionStage!T exceptionallyAsync()(Function!(Throwable, T) fn)
    {
        return asFuture().exceptionallyAsync(fn);
    }

    /// ditto
    CompletionStage!T exceptionallyAsync()(T delegate(Throwable) @safe fn)
    {
        return asFuture().exceptionallyAsync(fn);
    }

    /// A stage with this stage's value, or completed with the stage `fn` returns for its exception. Run asynchronously.
    CompletionStage!T exceptionallyComposeAsync()(Function!(Throwable, CompletionStage!T) fn)
    {
        return asFuture().exceptionallyComposeAsync(fn);
    }

    /// ditto
    CompletionStage!T exceptionallyComposeAsync()(CompletionStage!T delegate(Throwable) @safe fn)
    {
        return asFuture().exceptionallyComposeAsync(fn);
    }

    /// A stage completed with `fn` of this stage's value. Run asynchronously.
    CompletionStage!U thenApplyAsync(U)(Function!(T, U) fn, Executor executor)
    {
        return asFuture().thenApplyAsync!U(fn, executor);
    }

    /// ditto
    CompletionStage!U thenApplyAsync(U)(U delegate(T) @safe fn, Executor executor)
    {
        return asFuture().thenApplyAsync!U(fn, executor);
    }

    /// A stage completed (with null) after `action` consumes this stage's value. Run asynchronously.
    CompletionStage!Object thenAcceptAsync()(Consumer!T action, Executor executor)
    {
        return asFuture().thenAcceptAsync(action, executor);
    }

    /// ditto
    CompletionStage!Object thenAcceptAsync()(void delegate(T) @safe action, Executor executor)
    {
        return asFuture().thenAcceptAsync(action, executor);
    }

    /// A stage completed (with null) after `action` runs. Run asynchronously.
    CompletionStage!Object thenRunAsync()(Runnable action, Executor executor)
    {
        return asFuture().thenRunAsync(action, executor);
    }

    /// ditto
    CompletionStage!Object thenRunAsync()(void delegate() @safe action, Executor executor)
    {
        return asFuture().thenRunAsync(action, executor);
    }

    /// A stage completed with `fn` of this and `other`'s values. Run asynchronously.
    CompletionStage!V thenCombineAsync(U, V)(CompletionStage!U other, BiFunction!(T, U, V) fn, Executor executor)
    {
        return asFuture().thenCombineAsync!(U, V)(other, fn, executor);
    }

    /// ditto
    CompletionStage!V thenCombineAsync(U, V)(CompletionStage!U other, V delegate(T, U) @safe fn, Executor executor)
    {
        return asFuture().thenCombineAsync!(U, V)(other, fn, executor);
    }

    /// A stage completed (with null) after `action` consumes this and `other`'s values. Run asynchronously.
    CompletionStage!Object thenAcceptBothAsync(U)(CompletionStage!U other, BiConsumer!(T, U) action, Executor executor)
    {
        return asFuture().thenAcceptBothAsync!U(other, action, executor);
    }

    /// ditto
    CompletionStage!Object thenAcceptBothAsync(U)(CompletionStage!U other, void delegate(T,
            U) @safe action, Executor executor)
    {
        return asFuture().thenAcceptBothAsync!U(other, action, executor);
    }

    /// A stage completed (with null) after `action` runs once this and `other` complete. Run asynchronously.
    CompletionStage!Object runAfterBothAsync(U)(CompletionStage!U other, Runnable action, Executor executor)
    {
        return asFuture().runAfterBothAsync!U(other, action, executor);
    }

    /// ditto
    CompletionStage!Object runAfterBothAsync(U)(CompletionStage!U other, void delegate() @safe action, Executor e)
    {
        return asFuture().runAfterBothAsync!U(other, action, e);
    }

    /// A stage completed with `fn` of whichever of this and `other` completes first. Run asynchronously.
    CompletionStage!U applyToEitherAsync(U)(CompletionStage!T other, Function!(T, U) fn, Executor executor)
    {
        return asFuture().applyToEitherAsync!U(other, fn, executor);
    }

    /// ditto
    CompletionStage!U applyToEitherAsync(U)(CompletionStage!T other, U delegate(T) @safe fn, Executor executor)
    {
        return asFuture().applyToEitherAsync!U(other, fn, executor);
    }

    /// A stage completed after `action` consumes whichever of this and `other` completes first. Run asynchronously.
    CompletionStage!Object acceptEitherAsync()(CompletionStage!T other, Consumer!T action, Executor executor)
    {
        return asFuture().acceptEitherAsync(other, action, executor);
    }

    /// ditto
    CompletionStage!Object acceptEitherAsync()(CompletionStage!T other, void delegate(T) @safe action, Executor e)
    {
        return asFuture().acceptEitherAsync(other, action, e);
    }

    /// A stage completed after `action` runs once either this or `other` completes. Run asynchronously.
    CompletionStage!Object runAfterEitherAsync(U)(CompletionStage!U other, Runnable action, Executor executor)
    {
        return asFuture().runAfterEitherAsync!U(other, action, executor);
    }

    /// ditto
    CompletionStage!Object runAfterEitherAsync(U)(CompletionStage!U other, void delegate() @safe action,
            Executor executor)
    {
        return asFuture().runAfterEitherAsync!U(other, action, executor);
    }

    /// A stage completed with the stage `fn` returns for this stage's value. Run asynchronously.
    CompletionStage!U thenComposeAsync(U)(Function!(T, CompletionStage!U) fn, Executor executor)
    {
        return asFuture().thenComposeAsync!U(fn, executor);
    }

    /// ditto
    CompletionStage!U thenComposeAsync(U)(CompletionStage!U delegate(T) @safe fn, Executor executor)
    {
        return asFuture().thenComposeAsync!U(fn, executor);
    }

    /// A stage completed with `fn` of this stage's value or exception. Run asynchronously.
    CompletionStage!U handleAsync(U)(BiFunction!(T, Throwable, U) fn, Executor executor)
    {
        return asFuture().handleAsync!U(fn, executor);
    }

    /// ditto
    CompletionStage!U handleAsync(U)(U delegate(T, Throwable) @safe fn, Executor executor)
    {
        return asFuture().handleAsync!U(fn, executor);
    }

    /// A stage with this stage's result, completed after `action` sees it. Run asynchronously.
    CompletionStage!T whenCompleteAsync()(BiConsumer!(T, Throwable) action, Executor executor)
    {
        return asFuture().whenCompleteAsync(action, executor);
    }

    /// ditto
    CompletionStage!T whenCompleteAsync()(void delegate(T, Throwable) @safe action, Executor executor)
    {
        return asFuture().whenCompleteAsync(action, executor);
    }

    /// A stage with this stage's value, or `fn` of its exception. Run asynchronously.
    CompletionStage!T exceptionallyAsync()(Function!(Throwable, T) fn, Executor executor)
    {
        return asFuture().exceptionallyAsync(fn, executor);
    }

    /// ditto
    CompletionStage!T exceptionallyAsync()(T delegate(Throwable) @safe fn, Executor executor)
    {
        return asFuture().exceptionallyAsync(fn, executor);
    }

    /// A stage with this stage's value, or completed with the stage `fn` returns for its exception. Run asynchronously.
    CompletionStage!T exceptionallyComposeAsync()(Function!(Throwable, CompletionStage!T) fn, Executor executor)
    {
        return asFuture().exceptionallyComposeAsync(fn, executor);
    }

    /// ditto
    CompletionStage!T exceptionallyComposeAsync()(CompletionStage!T delegate(Throwable) @safe fn, Executor executor)
    {
        return asFuture().exceptionallyComposeAsync(fn, executor);
    }
}
