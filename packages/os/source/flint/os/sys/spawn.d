/++
`posix_spawn` and child reaping behind `flint.os.spawn`: pipes and descriptor moves in the parent, the file actions,
attributes and C vectors for the spawn, and `waitid`, `poll` and signals on a pidfd for the child's exit.
+/
module flint.os.sys.spawn;

@safe:

version (Posix)
{
    import core.stdc.errno : EINTR, ENOMEM, errno;
    import core.stdc.stdlib : free, malloc;
    import core.stdc.string : memcpy;
    import core.sys.posix.fcntl : fcntl;
    import core.sys.posix.signal : SIGKILL, SIGTERM, kill, siginfo_t;
    import core.sys.posix.spawn : posix_spawn_file_actions_adddup2,
        posix_spawn_file_actions_destroy, posix_spawn_file_actions_init,
        posix_spawn_file_actions_t, posix_spawnattr_destroy, posix_spawnattr_init,
        posix_spawnattr_setflags,
        posix_spawnattr_setsigdefault, posix_spawnattr_setsigmask,
        posix_spawnattr_t, posix_spawnp, POSIX_SPAWN_SETSIGDEF, POSIX_SPAWN_SETSIGMASK;
    import core.sys.posix.sys.wait : idtype_t, WEXITED, WNOHANG, waitid;
    import core.sys.posix.unistd : close, environ;

    // F_DUPFD_CLOEXEC, which druntime omits.
    version (OSX)
        private enum int F_DUPFD_CLOEXEC = 67;
    else
        private enum int F_DUPFD_CLOEXEC = 1030;

    private extern (C) @system nothrow @nogc
    {
        // glibc 2.29 and macOS 10.15.
        int posix_spawn_file_actions_addchdir_np(posix_spawn_file_actions_t*, const(char)*);
    }

    version (CRuntime_Glibc)
    {
        // glibc 2.34: the child closes every descriptor from 3 up, as Java's process launcher does.
        private extern (C) @system nothrow @nogc int posix_spawn_file_actions_addclosefrom_np(
                posix_spawn_file_actions_t*, int);
    }

    version (linux)
    {
        import core.sys.linux.unistd : syscall;
        import core.sys.posix.fcntl : O_CLOEXEC;
        import core.sys.posix.unistd : pipe2;

        // The same numbers on every Linux architecture (the unified syscall table).
        private enum long pidfdOpenNumber = 434;
        private enum long pidfdSendSignalNumber = 424;
    }

package(flint.os):

    /// A pipe's two ends, close-on-exec, each moved above the standard descriptors.
    struct PipeEnds
    {
        int reader = -1;
        int writer = -1;
    }

    /// Open a close-on-exec pipe whose ends are both 3 or above, so a child's dup2 onto 0, 1 or 2 always copies.
    // SAFETY: pipe2 writes two descriptors into the local array; the ends are moved or closed here only.
    int openPipe(out PipeEnds ends) @trusted nothrow @nogc
    {
        int[2] raw;
        version (linux)
            const opened = pipe2(raw, O_CLOEXEC);
        else
        {
            import core.sys.posix.unistd : pipe;

            const opened = pipe(raw);
            if (opened == 0)
                foreach (fd; raw)
                    fcntl(fd, core.sys.posix.fcntl.F_SETFD, core.sys.posix.fcntl.FD_CLOEXEC);
        }
        if (opened != 0)
            return errno;
        ends.reader = aboveStandard(raw[0]);
        ends.writer = aboveStandard(raw[1]);
        if (ends.reader < 0 || ends.writer < 0)
        {
            const failure = errno;
            closeDescriptor(ends.reader);
            closeDescriptor(ends.writer);
            ends = PipeEnds.init;
            return failure;
        }
        return 0;
    }

    /// `fd` itself when it is 3 or above; otherwise a close-on-exec copy at 3 or above, closing `fd`.
    // SAFETY: fcntl and close act on the caller's own descriptor only.
    int aboveStandard(int fd) @trusted nothrow @nogc
    {
        if (fd < 0 || fd > 2)
            return fd;
        const moved = fcntl(fd, F_DUPFD_CLOEXEC, 3);
        close(fd);
        return moved;
    }

    /// Close `fd` when it is open (-1 is ignored), retrying neither EINTR nor anything else, as Linux wants.
    // SAFETY: closes only the caller's own descriptor.
    void closeDescriptor(int fd) @trusted nothrow @nogc
    {
        if (fd >= 0)
            close(fd);
    }

    /// A NUL-terminated C vector of `items` in one malloc block (pointers first, then the bytes), or null when
    /// memory is exhausted or an item holds a NUL byte. The caller frees it.
    // SAFETY: the block is sized for every pointer plus every item and its NUL; each copy stays inside it.
    const(char*)* cVector(scope const(char[])[] items) @trusted nothrow @nogc
    {
        size_t bytes = (items.length + 1) * (char*).sizeof;
        foreach (item; items)
        {
            foreach (c; item)
                if (c == '\0')
                    return null;
            bytes += item.length + 1;
        }
        auto block = cast(char**) malloc(bytes);
        if (block is null)
            return null;
        auto text = cast(char*)(block + items.length + 1);
        foreach (index, item; items)
        {
            block[index] = text;
            memcpy(text, item.ptr, item.length);
            text[item.length] = '\0';
            text += item.length + 1;
        }
        block[items.length] = null;
        return cast(const(char*)*) block;
    }

    /// Free what `cVector` returned.
    // SAFETY: frees only a block cVector allocated (or null).
    void freeVector(const(char*)* vector) @trusted nothrow @nogc
    {
        free(cast(void*) vector);
    }

    /// The child's standard descriptors: the parent descriptor each gets a copy of, or -1 to keep the parent's.
    struct ChildDescriptors
    {
        int[3] sources = [-1, -1, -1];
        /// Copy the child's descriptor 1 onto 2 after the others (`redirectErrorStream`).
        bool errorToOutput;
    }

    /// The C vectors a spawn reads: argv, envp (null: this process's environment) and the directory (null: this
    /// process's).
    struct Launch
    {
        const(char*)* argv;
        const(char*)* envp;
        const(char)* directory;
    }

    /// What `spawn` did: 0 and the child's pid, or the error number.
    struct Spawned
    {
        int error;
        int pid;
    }

    /// posix_spawnp the launch's `argv[0]` with its vectors and directory, the descriptors given, every other descriptor closed, an empty signal mask and SIGPIPE at its
    /// default.
    // SAFETY: the file actions and attributes are local and destroyed on every path; posix_spawnp copies what it
    // needs from the caller's NUL-terminated vectors before it returns.
    Spawned spawn(ref const Launch launch, ref const ChildDescriptors fds) @trusted nothrow @nogc
    {
        import core.sys.posix.signal : SIGPIPE, sigaddset, sigemptyset, sigset_t;

        posix_spawn_file_actions_t actions;
        if (posix_spawn_file_actions_init(&actions) != 0)
            return Spawned(ENOMEM);
        scope (exit)
            posix_spawn_file_actions_destroy(&actions);
        posix_spawnattr_t attributes;
        if (posix_spawnattr_init(&attributes) != 0)
            return Spawned(ENOMEM);
        scope (exit)
            posix_spawnattr_destroy(&attributes);
        int code;
        foreach (target, source; fds.sources)
            if (code == 0 && source >= 0)
                code = posix_spawn_file_actions_adddup2(&actions, source, cast(int) target);
        if (code == 0 && fds.errorToOutput)
            code = posix_spawn_file_actions_adddup2(&actions, 1, 2);
        version (CRuntime_Glibc)
            if (code == 0)
                code = posix_spawn_file_actions_addclosefrom_np(&actions, 3);
        if (code == 0 && launch.directory !is null)
            code = posix_spawn_file_actions_addchdir_np(&actions, launch.directory);
        sigset_t empty, defaults;
        sigemptyset(&empty);
        sigemptyset(&defaults);
        sigaddset(&defaults, SIGPIPE);
        if (code == 0)
            code = posix_spawnattr_setsigmask(&attributes, &empty);
        if (code == 0)
            code = posix_spawnattr_setsigdefault(&attributes, &defaults);
        enum short flags = POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF;
        if (code == 0)
            code = posix_spawnattr_setflags(&attributes, flags);
        if (code != 0)
            return Spawned(code);
        Spawned spawned;
        const envp = launch.envp is null ? environ : launch.envp;
        spawned.error = posix_spawnp(&spawned.pid, launch.argv[0], &actions, &attributes,
                cast(char**) launch.argv, cast(char**) envp);
        return spawned;
    }

    /// A descriptor that becomes readable once the unreaped child `pid` exits, or -1 where the kernel has none.
    // SAFETY: pidfd_open takes two integers and returns a new close-on-exec descriptor owned by the caller.
    int openExitDescriptor(int pid) @trusted nothrow @nogc
    {
        version (linux)
        {
            const descriptor = syscall(pidfdOpenNumber, pid, 0U);
            return descriptor < 0 ? -1 : cast(int) descriptor;
        }
        else
            return -1;
    }

    /// Wait at most `timeoutMillis` (-1: without limit) for `exitFd` to become readable; whether it did.
    // SAFETY: poll reads one local pollfd.
    bool awaitExitDescriptor(int exitFd, int timeoutMillis) @trusted nothrow @nogc
    {
        import core.sys.posix.poll : POLLIN, poll, pollfd;

        pollfd entry = pollfd(exitFd, POLLIN, 0);
        const ready = poll(&entry, 1, timeoutMillis);
        return ready > 0;
    }

    /// Reap `pid` without waiting. 1 with Java's exit value (the code, or 128 plus the signal) when it had exited,
    /// 0 while it runs, -1 when it is not this process's child (already reaped).
    // SAFETY: waitid writes one local siginfo_t.
    int reapNow(int pid, out int exitValue) @trusted nothrow @nogc
    {
        enum CLD_EXITED = 1;
        siginfo_t info;
        int result;
        do
            result = waitid(idtype_t.P_PID, pid, &info, WEXITED | WNOHANG);
        while (result != 0 && errno == EINTR);
        if (result != 0)
            return -1;
        if (info.si_pid == 0)
            return 0;
        exitValue = info.si_code == CLD_EXITED ? info.si_status : 0x80 + info.si_status;
        return 1;
    }

    /// Send SIGTERM, or SIGKILL when `force`, through `exitFd` when there is one (no pid reuse), else to `pid`.
    // SAFETY: pidfd_send_signal and kill take integers and a null siginfo.
    void signalChild(int pid, int exitFd, bool force) @trusted nothrow @nogc
    {
        const signal = force ? SIGKILL : SIGTERM;
        version (linux)
        {
            if (exitFd >= 0 && syscall(pidfdSendSignalNumber, exitFd, signal, null, 0U) == 0)
                return;
        }
        kill(pid, signal);
    }

    /// The C library's text for an error number, as Java's process launcher prints it.
    // SAFETY: strerror returns a NUL-terminated message (a static one for a known number, a thread-local buffer
    // otherwise on glibc); it is copied out before anything else can reuse it.
    string errorText(int code) @trusted nothrow
    {
        import core.stdc.string : strerror, strlen;

        const text = strerror(code);
        return text is null ? "" : text[0 .. strlen(text)].idup;
    }
}
