/*
 * Copyright (c) 1995, 2023, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/lang/Process.java and
// src/java.base/unix/classes/java/lang/ProcessImpl.java
// Modified by the Flint authors: the child is flint.os.spawn's ChildProcess (posix_spawn, a pidfd for its exit); no
// ProcessHandle, onExit, info, children, the reaper thread or the Reader and Writer views.
module flint.java.lang.process;

import flint.java.io.inputstream : InputStream;
import flint.java.io.outputstream : OutputStream;
import flint.java.util.concurrent : TimeUnit;

@safe:

/++
Java's `Process`: a child process `ProcessBuilder.start` started, its standard streams and its exit.

Adapted: `exitValue` on a running process throws `IllegalStateException` (Java's `IllegalThreadStateException`, not
ported). `toHandle`, `onExit`, `info`, `children`, `descendants` and `inputReader`/`errorReader`/`outputWriter` are not
declared. A wait blocks the calling OS thread (a reactor task fiber's worker too), checking for an interrupt every
10 ms.
+/
abstract class Process
{
    /// For subclasses.
    this() pure nothrow @nogc
    {
    }

    /// The child's standard input, or a stream that refuses writes when it is not a pipe.
    abstract OutputStream getOutputStream();

    /// The child's standard output, or an empty stream when it is not a pipe.
    abstract InputStream getInputStream();

    /// The child's standard error, or an empty stream when it is not a pipe or goes to standard output.
    abstract InputStream getErrorStream();

    /// Wait until the child exits and return its exit value. Throws `InterruptedException` when interrupted.
    abstract int waitFor();

    /// Wait at most `timeout` `unit`s for the child to exit; whether it has. Java's default: polls `exitValue`.
    bool waitFor(long timeout, TimeUnit unit)
    {
        import flint.java.lang.system : System;
        import flint.java.util.concurrent : toMillis, toNanos;

        long remainingNanos = unit.toNanos(timeout);
        if (hasExited())
            return true;
        if (timeout <= 0)
            return false;
        const deadline = System.nanoTime() + remainingNanos;
        do
        {
            const millis = TimeUnit.NANOSECONDS.toMillis(remainingNanos) + 1;
            pause(millis < 100 ? millis : 100);
            if (hasExited())
                return true;
            remainingNanos = deadline - System.nanoTime();
        }
        while (remainingNanos > 0);
        return false;
    }

    /// The exit value. Throws `IllegalStateException` "process hasn't exited" while the child runs.
    abstract int exitValue();

    /// End the child, normally when `supportsNormalTermination`.
    abstract void destroy();

    /// End the child forcibly; this process. Java's default calls `destroy`.
    Process destroyForcibly()
    {
        destroy();
        return this;
    }

    /// Whether `destroy` ends the child normally. Java's default throws `UnsupportedOperationException`.
    bool supportsNormalTermination()
    {
        throwUnsupported("supportsNormalTermination()", this);
    }

    /// Whether the child has not exited yet.
    bool isAlive()
    {
        return !hasExited();
    }

    /// The child's process id. Java's default throws `UnsupportedOperationException` (through `toHandle`).
    long pid()
    {
        throwUnsupported("toHandle()", this);
    }

    private bool hasExited()
    {
        import flint.java.lang.illegalstateexception : IllegalStateException;

        try
        {
            exitValue();
            return true;
        }
        catch (IllegalStateException)
            return false;
    }
}

/// `ProcessBuilder.start`'s process: Java's Unix `ProcessImpl` over `flint.os.spawn.ChildProcess`.
package(flint.java) final class ProcessImpl : Process
{
    import flint.os.spawn : ChildProcess;

    private ChildProcess child_;
    private OutputStream stdin_;
    private InputStream stdout_;
    private InputStream stderr_;

    /// Wrap `child` and the streams over its pipes (`ProcessBuilder.start` builds them, so this class instantiates
    /// no template).
    this(ChildProcess child, OutputStream stdin, InputStream stdout, InputStream stderr) pure nothrow @nogc
    {
        child_ = child;
        stdin_ = stdin;
        stdout_ = stdout;
        stderr_ = stderr;
    }

    override OutputStream getOutputStream()
    {
        return stdin_;
    }

    override InputStream getInputStream()
    {
        return stdout_;
    }

    override InputStream getErrorStream()
    {
        return stderr_;
    }

    override int waitFor()
    {
        if (child_.hasExited())
            return child_.exitValue();
        for (;;)
        {
            throwIfInterrupted();
            if (child_.waitFor(slice))
                return child_.exitValue();
        }
    }

    override bool waitFor(long timeout, TimeUnit unit)
    {
        import flint.java.lang.system : System;
        import flint.java.util.concurrent : toNanos;

        long remainingNanos = unit.toNanos(timeout);
        if (child_.hasExited())
            return true;
        if (timeout <= 0)
            return false;
        const deadline = System.nanoTime() + remainingNanos;
        do
        {
            throwIfInterrupted();
            if (child_.waitFor(remainingNanos < slice ? remainingNanos : slice))
                return true;
            remainingNanos = deadline - System.nanoTime();
        }
        while (remainingNanos > 0);
        return child_.hasExited();
    }

    override int exitValue()
    {
        import flint.java.lang.illegalstateexception : IllegalStateException;

        if (!child_.hasExited())
            throw new IllegalStateException("process hasn't exited");
        return child_.exitValue();
    }

    override void destroy()
    {
        terminate(false);
    }

    override Process destroyForcibly()
    {
        terminate(true);
        return this;
    }

    override bool supportsNormalTermination()
    {
        return true;
    }

    override bool isAlive()
    {
        return !child_.hasExited();
    }

    override long pid()
    {
        return child_.pid;
    }

    override string toString()
    {
        char[96] text;
        size_t length;
        void put(scope const(char)[] part) pure nothrow @nogc
        {
            text[length .. length + part.length] = part;
            length += part.length;
        }

        char[20] digits;
        put("Process[pid=");
        put(decimal(child_.pid, digits));
        put(", exitValue=");
        put(child_.hasExited() ? decimal(child_.exitValue(), digits) : "\"not exited\"");
        put("]");
        return text[0 .. length].idup;
    }

    // Signal the child unless it was reaped, then close the three streams, as Java's ProcessImpl.destroy does.
    private void terminate(bool force)
    {
        import flint.java.io.ioexception : IOException;

        child_.terminate(force);
        try
            stdin_.close();
        catch (IOException)
        {
        }
        try
            stdout_.close();
        catch (IOException)
        {
        }
        try
            stderr_.close();
        catch (IOException)
        {
        }
    }

    private enum long slice = 10_000_000;
}

/// ProcessBuilder.NullInputStream: a stream with nothing in it, for a stream that is not a pipe.
package(flint.java) final class NullInputStream : InputStream
{
    override int read()
    {
        return -1;
    }

    override int available()
    {
        return 0;
    }
}

/// ProcessBuilder.NullOutputStream: a stream that refuses every write, for a standard input that is not a pipe.
package(flint.java) final class NullOutputStream : OutputStream
{
    override void write(int b)
    {
        import flint.java.io.ioexception : IOException;

        throw new IOException("Stream closed");
    }
}

private void throwIfInterrupted()
{
    import flint.java.lang.interruptedexception : InterruptedException;
    import flint.java.lang.thread : Thread;

    if (Thread.interrupted())
        throw new InterruptedException();
}

private noreturn throwUnsupported(string member, Object process)
{
    pragma(inline, false);
    import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;

    char[256] text;
    size_t length;
    void put(scope const(char)[] part) pure nothrow @nogc
    {
        const take = part.length < text.length - length ? part.length : text.length - length;
        text[length .. length + take] = part[0 .. take];
        length += take;
    }

    put("class ");
    put(typeid(process).name);
    put(".");
    put(member);
    put(" not supported");
    throw new UnsupportedOperationException(text[0 .. length].idup);
}

// The decimal text of `value` in `digits`.
private const(char)[] decimal(long value, return ref char[20] digits) pure nothrow @nogc
{
    size_t start = digits.length;
    ulong magnitude = value < 0 ? -cast(ulong) value : value;
    do
    {
        digits[--start] = cast(char)('0' + magnitude % 10);
        magnitude /= 10;
    }
    while (magnitude);
    if (value < 0)
        digits[--start] = '-';
    return digits[start .. $];
}

// Sleep `millis` milliseconds, throwing InterruptedException when the thread is interrupted before or after.
private void pause(long millis)
{
    import flint.java.nativethreadlifecycle : InterruptWait, nativeThreadSleep;

    throwIfInterrupted();
    nativeThreadSleep(InterruptWait.init, millis * 1_000_000);
    throwIfInterrupted();
}
