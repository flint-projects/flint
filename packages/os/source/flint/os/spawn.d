/++
Child processes for `flint:java`'s `ProcessBuilder` and `Process`: `posix_spawn` with pipes, inherited streams or
descriptors the caller opened, then reaping and signalling through a pidfd where Linux has one. The C pieces are in
`flint.os.sys.spawn`.

`spawnChild` searches the program on this process's `PATH` when its name has no `/`, as Java's launcher does; the
child gets an empty signal mask, SIGPIPE at its default, and on glibc every descriptor from 3 up closed. A
`ChildProcess` reaps its child once, whichever thread asks first, and keeps the exit value; Java's exit value is the
code, or 128 plus the signal that ended the child. POSIX only for now.
+/
module flint.os.spawn;

@safe:

version (Posix)  : import core.atomic : atomicLoad, atomicStore, cas;
import flint.os.sys.spawn : ChildDescriptors, Launch, PipeEnds;

/// Where one of a child's standard streams goes.
enum ChildStream : ubyte
{
    /// A pipe whose other end the parent keeps (`ChildProcess.takeInput`, `takeOutput`, `takeError`).
    pipe,
    /// The parent's own stream.
    inherit,
    /// A copy of the parent's descriptor in `SpawnRequest.descriptors`, which the caller opened and closes.
    descriptor,
}

/// What `spawnChild` starts.
struct SpawnRequest
{
    /// The program and its arguments; the program is searched on `PATH` when it has no `/`.
    const(char)[][] command;
    /// `NAME=value` entries, used when `inheritEnvironment` is false.
    const(char)[][] environment;
    /// Whether the child gets this process's environment.
    bool inheritEnvironment = true;
    /// The child's working directory; empty for this process's.
    const(char)[] directory;
    /// Standard input, output and error.
    ChildStream[3] streams;
    /// The parent descriptors for `ChildStream.descriptor` streams.
    int[3] descriptors = [-1, -1, -1];
    /// Send standard error where standard output goes (Java's `redirectErrorStream`).
    bool errorToOutput;
}

/// A started child: its pid, the parent's ends of its pipes until taken, and its exit once reaped.
final class ChildProcess
{
    private int pid_;
    private int exitFd_ = -1;
    private int[3] pipes_ = [-1, -1, -1];
    private shared uint state_;
    private int exitValue_;

    private enum : uint
    {
        running,
        reaping,
        exited,
    }

    private this(int pid, int exitFd, int[3] pipes) pure nothrow @nogc
    {
        pid_ = pid;
        exitFd_ = exitFd;
        pipes_ = pipes;
    }

    /// The child's process id.
    long pid() const pure nothrow @nogc
    {
        return pid_;
    }

    /// The parent's write end of the child's standard input, or -1; the caller owns it from now on.
    int takeInput() nothrow @nogc
    {
        return take(0);
    }

    /// The parent's read end of the child's standard output, or -1; the caller owns it from now on.
    int takeOutput() nothrow @nogc
    {
        return take(1);
    }

    /// The parent's read end of the child's standard error, or -1; the caller owns it from now on.
    int takeError() nothrow @nogc
    {
        return take(2);
    }

    /// Whether the child has exited, reaping it if it just did.
    bool hasExited() nothrow @nogc
    {
        return tryReap();
    }

    /// Java's exit value; meaningful once `hasExited`.
    int exitValue() nothrow @nogc
    {
        return atomicLoad(state_) == exited ? exitValue_ : -1;
    }

    /// Wait at most `timeoutNanos` (`long.max`: without limit) for the child to exit; whether it has.
    bool waitFor(long timeoutNanos) nothrow @nogc
    {
        import flint.conc.parklock : monotonicNow;
        import flint.os.sys.spawn : awaitExitDescriptor;

        const started = monotonicNow();
        long step = 1_000_000;
        for (;;)
        {
            if (tryReap())
                return true;
            const left = timeoutNanos == long.max ? long.max : timeoutNanos - (monotonicNow() - started);
            if (left <= 0)
                return false;
            if (exitFd_ >= 0)
            {
                const millis = left >= int.max * 1_000_000L ? -1 : cast(int)((left + 999_999) / 1_000_000);
                awaitExitDescriptor(exitFd_, millis);
            }
            else
            {
                import flint.conc.park : park;

                // Woken early only when another thread reaps the child.
                park(state_, running, left < step ? left : step);
                if (step < 10_000_000)
                    step *= 2;
            }
        }
    }

    /// Ask the child to end (SIGTERM), or end it (SIGKILL) when `force`. Nothing once it has been reaped.
    void terminate(bool force) nothrow @nogc
    {
        import flint.os.sys.spawn : signalChild;

        if (atomicLoad(state_) != exited)
            signalChild(pid_, exitFd_, force);
    }

    /// Close the exit descriptor and every pipe end not taken. The child is not reaped.
    ~this() nothrow @nogc
    {
        import flint.os.sys.spawn : closeDescriptor;

        closeDescriptor(exitFd_);
        foreach (fd; pipes_)
            closeDescriptor(fd);
    }

    private int take(size_t index) nothrow @nogc
    {
        const fd = pipes_[index];
        pipes_[index] = -1;
        return fd;
    }

    // Reap once: the thread that wins `reaping` asks the kernel, the others wait for its answer.
    private bool tryReap() nothrow @nogc
    {
        import flint.conc.park : park, wakeAll;
        import flint.os.sys.spawn : reapNow;

        for (;;)
        {
            const seen = atomicLoad(state_);
            if (seen == exited)
                return true;
            if (seen == reaping)
            {
                park(state_, reaping, 1_000_000);
                continue;
            }
            if (!cas(&state_, running, reaping))
                continue;
            const reaped = reapNow(pid_, exitValue_);
            // Not this process's child any more: something else reaped it (SIGCHLD ignored, or a waitpid(-1)).
            if (reaped == -1)
                exitValue_ = 0;
            atomicStore(state_, reaped != 0 ? exited : running);
            wakeAll(state_);
            return reaped != 0;
        }
    }
}

/// Start `request`. Returns 0 and the child, or the error number (`errorText` gives its text): the program's,
/// the directory's, or a pipe's.
int spawnChild(ref const SpawnRequest request, out ChildProcess child) nothrow
{
    import flint.os.sys.spawn : closeDescriptor, cVector, freeVector, openExitDescriptor, spawn;

    enum EINVAL = 22, ENOMEM = 12;
    if (request.command.length == 0)
        return EINVAL;
    auto argv = cVector(request.command);
    scope (exit)
        freeVector(argv);
    auto envp = request.inheritEnvironment ? null : cVector(request.environment);
    scope (exit)
        freeVector(envp);
    const(char[])[1] directoryItem = [request.directory];
    auto directory = request.directory.length == 0 ? null : cVector(directoryItem[]);
    scope (exit)
        freeVector(directory);
    if (argv is null || (!request.inheritEnvironment && envp is null)
            || (request.directory.length != 0 && directory is null))
        return ENOMEM;

    PipeEnds[3] pipes;
    scope (exit)
        foreach (ends; pipes)
        {
            closeDescriptor(ends.reader);
            closeDescriptor(ends.writer);
        }
    ChildDescriptors fds;
    if (const failure = childDescriptors(request, pipes, fds))
        return failure;
    const launch = Launch(argv, envp, directory is null ? null : directory[0]);
    const spawned = spawn(launch, fds);
    if (spawned.error != 0)
        return spawned.error;
    int[3] kept = [-1, -1, -1];
    foreach (index, ref ends; pipes)
    {
        // The parent keeps the end the child does not use.
        if (index == 0)
            swapOut(kept[0], ends.writer);
        else
            swapOut(kept[index], ends.reader);
    }
    child = new ChildProcess(spawned.pid, openExitDescriptor(spawned.pid), kept);
    return 0;
}

// The descriptors the child copies onto 0, 1 and 2, opening the pipes the request asks for. 0, or the error number.
private int childDescriptors(ref const SpawnRequest req, ref PipeEnds[3] pipes, out ChildDescriptors fds) nothrow @nogc
{
    import flint.os.sys.spawn : openPipe;

    fds.errorToOutput = req.errorToOutput;
    foreach (index, kind; req.streams)
    {
        if (index == 2 && req.errorToOutput)
            continue;
        final switch (kind)
        {
        case ChildStream.pipe:
            if (const failure = openPipe(pipes[index]))
                return failure;
            fds.sources[index] = index == 0 ? pipes[index].reader : pipes[index].writer;
            break;
        case ChildStream.inherit:
            break;
        case ChildStream.descriptor:
            fds.sources[index] = req.descriptors[index];
            break;
        }
    }
    return 0;
}

/// The C library's text for an error number, as Java's process launcher prints it ("error=2, " then this).
string errorText(int code) nothrow
{
    import flint.os.sys.spawn : text = errorText;

    return text(code);
}

private void swapOut(ref int target, ref int source) pure nothrow @nogc
{
    target = source;
    source = -1;
}
