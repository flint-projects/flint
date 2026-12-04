/*
 * Copyright (c) 2003, 2023, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/lang/ProcessBuilder.java and the Unix
// ProcessImpl.start
// Modified by the Flint authors: Redirect is a struct with static immutable constants (R15); the child starts through
// flint.os.spawn; no startPipeline, logging, start event or SecurityManager.
module flint.java.lang.processbuilder;

import flint.java.io.file : File;

@safe:

/++
Java's `ProcessBuilder`: a command, its environment, working directory and standard-stream redirects, and `start`.

Adapted: `Redirect` is a struct (R15) whose `PIPE`, `INHERIT` and `DISCARD` are static immutable values, so a
`Redirect` is never null and compares by value; a `null` String in the command is an empty argument (R26).
`command`, `environment` and `start` are `()` templates, so programs that never start a process link none of it.
`startPipeline` is not declared.
+/
final class ProcessBuilder
{
    // The command: its arguments until `command()` is asked for or a List is given, then that List (erased, so this
    // class instantiates no template) and a snapshot function over it.
    private string[] commandArgs_;
    private Object commandList_;
    private string[]delegate() @safe commandOf_;
    // The environment once asked for (a Map!(string, string), erased) and its NAME=value block for `start`.
    private Object environment_;
    private const(char)[][]delegate() @safe environmentOf_;
    private File directory_;
    private bool redirectErrorStream_;
    private Redirect[3] redirects_;

    /// A builder for `command`, which it keeps and does not copy. Throws `NullPointerException` for null.
    this()(imported!"flint.java.util.list".List!string command)
    {
        useList!()(command);
    }

    /// A builder for the program and arguments given, in a new list.
    this()(string[] command...)
    {
        commandArgs_ = command.dup;
    }

    /// Replace the command with `command`, kept as is. Throws `NullPointerException` for null.
    ProcessBuilder command()(imported!"flint.java.util.list".List!string command)
    {
        useList!()(command);
        return this;
    }

    /// Replace the command with the program and arguments given, in a new list.
    ProcessBuilder command()(string[] command...)
    {
        commandArgs_ = command.dup;
        commandList_ = null;
        commandOf_ = null;
        return this;
    }

    /// The command list itself; changing it changes what `start` runs.
    imported!"flint.java.util.list".List!string command()()
    {
        import flint.java.util.arraylist : ArrayList;
        import flint.java.util.list : List;

        if (commandList_ is null)
        {
            auto list = new ArrayList!string(cast(int) commandArgs_.length);
            foreach (argument; commandArgs_)
                list.add(argument);
            useList!()(list);
        }
        return cast(List!string) commandList_;
    }

    private void useList()(imported!"flint.java.util.list".List!string list)
    {
        if (list is null)
            throwNull!()();
        commandList_ = cast(Object) list;
        commandOf_ = () => list.toArray();
        commandArgs_ = null;
    }

    /++
    The child's environment: a modifiable copy of this process's on first use, which `start` passes in full. Until it
    is asked for, the child inherits this process's environment.
    +/
    imported!"flint.java.util.map".Map!(string, string) environment()()
    {
        import flint.engine.aot.host : environmentEntries;
        import flint.java.util.hashmap : HashMap;
        import flint.java.util.map : Map;

        if (environment_ is null)
        {
            auto copy = new HashMap!(string, string);
            foreach (entry; environmentEntries())
                copy.put(entry.name, entry.value);
            useEnvironment!()(copy);
        }
        return cast(Map!(string, string)) environment_;
    }

    /// Java's package-private `environment(String[])` for `Runtime.exec`: with `envp`, an environment of exactly its
    /// `NAME=value` entries (text after a NUL and entries without `=` past the first character are dropped); null
    /// keeps this process's.
    package(flint.java) ProcessBuilder environment()(string[] envp)
    {
        import flint.java.util.hashmap : HashMap;

        if (envp is null)
            return this;
        auto copy = new HashMap!(string, string);
        foreach (entry; envp)
        {
            foreach (i, c; entry)
                if (c == '\0')
                {
                    entry = entry[0 .. i];
                    break;
                }
            foreach (i, c; entry)
                if (i >= 1 && c == '=')
                {
                    copy.put(entry[0 .. i], entry[i + 1 .. $]);
                    break;
                }
        }
        useEnvironment!()(copy);
        return this;
    }

    private void useEnvironment()(imported!"flint.java.util.map".Map!(string, string) map)
    {
        environment_ = cast(Object) map;
        environmentOf_ = () => environmentBlock!()(map);
    }

    /// The working directory, or null for this process's.
    File directory() pure nothrow @nogc
    {
        return directory_;
    }

    /// Set the working directory; null for this process's.
    ProcessBuilder directory(File directory) pure nothrow @nogc
    {
        directory_ = directory;
        return this;
    }

    /// Where the child's standard input comes from. Throws `IllegalArgumentException` for a WRITE or APPEND redirect.
    ProcessBuilder redirectInput()(Redirect source)
    {
        if (source.type == Redirect.Type.WRITE || source.type == Redirect.Type.APPEND)
            throwArgument!()("Redirect invalid for reading: ", source);
        redirects_[0] = source;
        return this;
    }

    /// Where the child's standard output goes. Throws `IllegalArgumentException` for a READ redirect.
    ProcessBuilder redirectOutput()(Redirect destination)
    {
        if (destination.type == Redirect.Type.READ)
            throwArgument!()("Redirect invalid for writing: ", destination);
        redirects_[1] = destination;
        return this;
    }

    /// Where the child's standard error goes. Throws `IllegalArgumentException` for a READ redirect.
    ProcessBuilder redirectError()(Redirect destination)
    {
        if (destination.type == Redirect.Type.READ)
            throwArgument!()("Redirect invalid for writing: ", destination);
        redirects_[2] = destination;
        return this;
    }

    /// Read standard input from `file` (`Redirect.from`).
    ProcessBuilder redirectInput()(File file)
    {
        return redirectInput(Redirect.from(file));
    }

    /// Write standard output to `file` (`Redirect.to`).
    ProcessBuilder redirectOutput()(File file)
    {
        return redirectOutput(Redirect.to(file));
    }

    /// Write standard error to `file` (`Redirect.to`).
    ProcessBuilder redirectError()(File file)
    {
        return redirectError(Redirect.to(file));
    }

    /// The standard input's redirect.
    Redirect redirectInput() const pure nothrow @nogc
    {
        return redirects_[0];
    }

    /// The standard output's redirect.
    Redirect redirectOutput() const pure nothrow @nogc
    {
        return redirects_[1];
    }

    /// The standard error's redirect.
    Redirect redirectError() const pure nothrow @nogc
    {
        return redirects_[2];
    }

    /// Inherit all three standard streams.
    ProcessBuilder inheritIO() pure nothrow @nogc
    {
        redirects_[] = Redirect.INHERIT;
        return this;
    }

    /// Whether standard error goes where standard output goes.
    bool redirectErrorStream() const pure nothrow @nogc
    {
        return redirectErrorStream_;
    }

    /// Send standard error where standard output goes, or not.
    ProcessBuilder redirectErrorStream(bool redirectErrorStream) pure nothrow @nogc
    {
        redirectErrorStream_ = redirectErrorStream;
        return this;
    }

    /++
    Start the command. Throws `ArrayIndexOutOfBoundsException` for an empty command, `IOException` "invalid null
    character in command", and `IOException` "Cannot run program "<program>" (in directory "<dir>"): <cause>" when a
    redirect file can't be opened or the program can't start ("Exec failed, error: 2 (No such file or directory) ", as
    Java 21's posix_spawn launcher says).
    +/
    imported!"flint.java.lang.process".Process start()()
    {
        import flint.os.spawn : ChildProcess, errorText, spawnChild, SpawnRequest;

        const(char)[][] command;
        foreach (argument; commandOf_ !is null ? commandOf_() : commandArgs_)
            command ~= argument;
        if (command.length == 0)
            throwEmptyCommand!()();
        const program = command[0].idup;
        const dir = directory_ is null ? null : directory_.toString();
        foreach (argument; command)
            foreach (c; argument)
                if (c == '\0')
                    throwIo!()("invalid null character in command");

        SpawnRequest request;
        request.command = command;
        request.directory = dir;
        request.errorToOutput = redirectErrorStream_;
        if (environmentOf_ !is null)
        {
            request.inheritEnvironment = false;
            request.environment = environmentOf_();
        }
        auto files = RedirectFiles!()(program, dir);
        scope (exit)
            files.close();
        foreach (index, redirect; redirects_)
            files.plan(request, index, redirect);
        ChildProcess child;
        if (const failure = spawnChild(request, child))
            throwCannotRun!()(program, dir,
                    "Exec failed, error: " ~ decimal!()(failure) ~ " (" ~ errorText(failure) ~ ") ", null);
        return processOf!()(child);
    }

    // ProcessEnvironment.toEnvironmentBlock: NAME=value for every entry.
    private static const(char)[][] environmentBlock()(imported!"flint.java.util.map".Map!(string, string) map)
    {
        const(char)[][] block;
        foreach (name; map.keySet())
            block ~= name ~ "=" ~ map.get(name);
        return block;
    }

    /++
    Java's `ProcessBuilder.Redirect`: a child's standard stream source or destination (R15: a struct; `Redirect.init`
    is `PIPE`). Two redirects are equal when their types and files are.
    +/
    static struct Redirect
    {
        /// The kinds of redirect.
        enum Type
        {
            /// A pipe to the parent (`Process.getInputStream` and friends).
            PIPE,
            /// The parent's own stream.
            INHERIT,
            /// Read from a file.
            READ,
            /// Write to a file, truncating it.
            WRITE,
            /// Append to a file.
            APPEND,
        }

        private Type type_;
        private string path_;
        private bool discard_;

        /// A pipe to the parent: the default.
        static immutable Redirect PIPE = Redirect(Type.PIPE);
        /// The parent's own stream.
        static immutable Redirect INHERIT = Redirect(Type.INHERIT);
        /// Output thrown away: a WRITE to the null device.
        static immutable Redirect DISCARD = Redirect(Type.WRITE, "/dev/null", true);

        /// Read from `file`. Throws `NullPointerException` for null.
        static Redirect from()(File file)
        {
            return Redirect(Type.READ, pathOf!()(file));
        }

        /// Write to `file`, truncating it. Throws `NullPointerException` for null.
        static Redirect to()(File file)
        {
            return Redirect(Type.WRITE, pathOf!()(file));
        }

        /// Append to `file`. Throws `NullPointerException` for null.
        static Redirect appendTo()(File file)
        {
            return Redirect(Type.APPEND, pathOf!()(file));
        }

        /// The redirect's kind.
        Type type() const pure nothrow @nogc
        {
            return type_;
        }

        /// The file read or written, or null for PIPE and INHERIT; a new `File` per call.
        File file() const pure nothrow
        {
            return path_ is null ? null : new File(path_);
        }

        /// Java's `toString`: "PIPE", "INHERIT", "WRITE" for DISCARD, else "redirect to read from file "<path>"" and
        /// the like.
        string toString()() const pure nothrow
        {
            final switch (type_)
            {
            case Type.PIPE:
                return "PIPE";
            case Type.INHERIT:
                return "INHERIT";
            case Type.READ:
                return "redirect to read from file \"" ~ path_ ~ "\"";
            case Type.WRITE:
                return discard_ ? "WRITE" : "redirect to write to file \"" ~ path_ ~ "\"";
            case Type.APPEND:
                return "redirect to append to file \"" ~ path_ ~ "\"";
            }
        }

        /// Java's `hashCode`: the file's, or an identity-like value for PIPE and INHERIT.
        size_t toHash() const pure nothrow @nogc
        {
            size_t hash = type_;
            foreach (c; path_)
                hash = hash * 31 + c;
            return hash;
        }

        /// Equal when the types and files are (`File.equals` compares paths).
        bool opEquals(const Redirect other) const pure nothrow @nogc
        {
            return type_ == other.type_ && path_ == other.path_;
        }
    }
}

// The redirect files ProcessImpl.start opens in the parent (FileInputStream and FileOutputStream), closed once the
// child has its copies.
private struct RedirectFiles()
{
    import flint.java.io.closeable : Closeable;

    string program;
    string dir;
    Closeable[3] opened;

    void plan(ref imported!"flint.os.spawn".SpawnRequest request, size_t index, ProcessBuilder.Redirect redirect)
    {
        import flint.java.io.fileinputstream : FileInputStream;
        import flint.java.io.fileoutputstream : FileOutputStream;
        import flint.java.io.ioexception : IOException;
        import flint.os.spawn : ChildStream;

        alias Type = ProcessBuilder.Redirect.Type;
        if (redirect.type == Type.PIPE)
            return;
        if (redirect.type == Type.INHERIT)
        {
            request.streams[index] = ChildStream.inherit;
            return;
        }
        try
        {
            if (redirect.type == Type.READ)
            {
                auto stream = new FileInputStream(redirect.file());
                opened[index] = stream;
                request.descriptors[index] = stream.getFD().descriptor();
            }
            else
            {
                auto stream = new FileOutputStream(redirect.file(), redirect.type == Type.APPEND);
                opened[index] = stream;
                request.descriptors[index] = stream.getFD().descriptor();
            }
        }
        catch (IOException e)
            throwCannotRun!()(program, dir, e.msg, e);
        request.streams[index] = ChildStream.descriptor;
    }

    void close()
    {
        foreach (stream; opened)
            if (stream !is null)
            {
                try
                    stream.close();
                catch (Exception)
                {
                }
            }
    }
}

// ProcessImpl over `child`: buffered streams over its pipes, empty ones where a stream is not a pipe.
private imported!"flint.java.lang.process".Process processOf()(imported!"flint.os.spawn".ChildProcess child)
{
    import flint.java.io.bufferedinputstream : BufferedInputStream;
    import flint.java.io.bufferedoutputstream : BufferedOutputStream;
    import flint.java.io.filedescriptor : FileDescriptor;
    import flint.java.io.fileinputstream : FileInputStream;
    import flint.java.io.fileoutputstream : FileOutputStream;
    import flint.java.io.inputstream : InputStream;
    import flint.java.io.outputstream : OutputStream;
    import flint.java.lang.process : NullInputStream, NullOutputStream, ProcessImpl;

    const input = child.takeInput(), output = child.takeOutput(), error = child.takeError();
    OutputStream stdin = input < 0 ? new NullOutputStream : new BufferedOutputStream(
            new FileOutputStream(FileDescriptor.adopt!()(input)));
    InputStream stdout = output < 0 ? new NullInputStream : new BufferedInputStream(
            new FileInputStream(FileDescriptor.adopt!()(output)));
    InputStream stderr = error < 0 ? new NullInputStream : new BufferedInputStream(
            new FileInputStream(FileDescriptor.adopt!()(error)));
    return new ProcessImpl(child, stdin, stdout, stderr);
}

private string pathOf()(File file)
{
    if (file is null)
        throwNull!()();
    return file.toString();
}

private string decimal()(int value) pure nothrow
{
    import flint.java.lang.integer : Integer;

    return Integer.toString(value);
}

private noreturn throwNull()()
{
    pragma(inline, false);
    import flint.java.internal.nullcheck : throwNullPointerException;

    throwNullPointerException();
}

private noreturn throwArgument()(string prefix, ProcessBuilder.Redirect redirect)
{
    pragma(inline, false);
    import flint.java.lang.illegalargumentexception : IllegalArgumentException;

    throw new IllegalArgumentException(prefix ~ redirect.toString());
}

private noreturn throwEmptyCommand()()
{
    pragma(inline, false);
    import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;

    throw new ArrayIndexOutOfBoundsException("Index 0 out of bounds for length 0");
}

private noreturn throwIo()(string message)
{
    pragma(inline, false);
    import flint.java.io.ioexception : IOException;

    throw new IOException(message);
}

private noreturn throwCannotRun()(string program, string dir, string cause, Throwable error)
{
    pragma(inline, false);
    import flint.java.io.ioexception : IOException;

    const where = dir is null ? "" : " (in directory \"" ~ dir ~ "\")";
    throw new IOException("Cannot run program \"" ~ program ~ "\"" ~ where ~ ": " ~ cause, error);
}
