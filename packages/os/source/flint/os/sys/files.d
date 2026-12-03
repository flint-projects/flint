/++
POSIX descriptor calls behind `flint.os.file`. Every function takes a descriptor the caller owns and borrowed
buffers that no call retains, restarts on EINTR where POSIX allows, and returns a `NativeResult`: the call's value,
or -1 and the platform error number. Nothing here throws.
+/
module flint.os.sys.files;

@safe:

version (linux)
    version = NativeFiles;
else version (OSX)
    version = NativeFiles;

/// One system call's result: `value`, or -1 with the platform error number in `error`.
package(flint.os) struct NativeResult
{
    /// The call's value (a descriptor, count, position or mode), -1 on failure.
    long value;
    /// The platform error number, 0 on success.
    int error;
}

version (NativeFiles)
{
    import core.stdc.errno : EINTR, EINVAL, ENAMETOOLONG, EISDIR, errno;
    import core.stdc.stdio : SEEK_CUR, SEEK_END, SEEK_SET;
    import core.sys.posix.fcntl : O_APPEND, O_CLOEXEC, O_CREAT, O_DSYNC, O_RDONLY, O_RDWR, O_SYNC,
        O_TRUNC, O_WRONLY, open;
    import core.sys.posix.sys.ioctl : FIONREAD, ioctl;
    import core.sys.posix.sys.stat : S_IFCHR, S_IFDIR, S_IFIFO, S_IFMT, S_IFREG, S_IFSOCK, fstat, stat_t;
    import core.sys.posix.sys.types : off_t, ssize_t;
    import core.sys.posix.unistd : close, dup2, fsync, ftruncate, lseek, pread, pwrite, read, write;

    // PATH_MAX counts the terminator on both supported POSIX targets.
    version (OSX)
        private enum nativePathCapacity = 1024;
    else
        private enum nativePathCapacity = 4096;

    /// `open(2)` flags for each `FileOpenMode`, in its declaration order.
    package(flint.os) immutable int[6] openFlags = [
        O_RDONLY, O_WRONLY | O_CREAT | O_TRUNC, O_WRONLY | O_CREAT | O_APPEND, O_RDWR | O_CREAT,
        O_RDWR | O_CREAT | O_SYNC, O_RDWR | O_CREAT | O_DSYNC,
    ];

    /// Open `path` as Java's `fileOpen` does: trailing slashes removed, a directory refused with EISDIR. An empty
    /// path goes to the kernel, which answers ENOENT.
    package(flint.os) NativeResult openPath(scope const(char)[] path, int flags) nothrow @nogc
    {
        size_t length = path.length;
        while (length > 1 && path[length - 1] == '/')
            --length;
        if (length >= nativePathCapacity)
            return NativeResult(-1, ENAMETOOLONG);
        char[nativePathCapacity] native = void;
        foreach (i, c; path[0 .. length])
        {
            if (c == '\0')
                return NativeResult(-1, EINVAL);
            native[i] = c;
        }
        native[length] = '\0';
        const opened = openTerminated(native[0 .. length + 1], flags | O_CLOEXEC);
        if (opened.error != 0)
            return opened;
        const descriptor = cast(int) opened.value;
        const facts = statDescriptor(descriptor);
        if (facts.error != 0 || (facts.value & S_IFMT) == S_IFDIR)
        {
            closeQuietly(descriptor);
            return NativeResult(-1, facts.error != 0 ? facts.error : EISDIR);
        }
        return opened;
    }

    // SAFETY: The slice ends in NUL (checked); open reads it synchronously and keeps no reference.
    private NativeResult openTerminated(scope const(char)[] path, int flags) @trusted nothrow @nogc
    {
        if (path.length == 0 || path[$ - 1] != '\0')
            return NativeResult(-1, EINVAL);
        enum int mode666 = 6 * 64 + 6 * 8 + 6;
        int descriptor;
        do
            descriptor = open(path.ptr, flags, mode666);
        while (descriptor < 0 && errno == EINTR);
        return descriptor < 0 ? NativeResult(-1, errno) : NativeResult(descriptor);
    }

    /// `fstat(2)`: `value` is the mode bits.
    package(flint.os) NativeResult statDescriptor(int descriptor) nothrow @nogc
    {
        return statDescriptor(descriptor, false);
    }

    /// `fstat(2)`: `value` is `st_size` when `size` is set, else the mode bits.
    // SAFETY: fstat writes only the local stat_t; the descriptor is a plain integer.
    package(flint.os) NativeResult statDescriptor(int descriptor, bool size) @trusted nothrow @nogc
    {
        stat_t facts;
        int result;
        do
            result = fstat(descriptor, &facts);
        while (result < 0 && errno == EINTR);
        if (result < 0)
            return NativeResult(-1, errno);
        return NativeResult(size ? facts.st_size : facts.st_mode);
    }

    /// `read(2)` into the borrowed buffer.
    // SAFETY: read writes at most buffer.length bytes into the borrowed, live slice and keeps no reference.
    package(flint.os) NativeResult readDescriptor(int descriptor, scope ubyte[] buffer) @trusted nothrow @nogc
    {
        ssize_t count;
        do
            count = read(descriptor, buffer.ptr, buffer.length);
        while (count < 0 && errno == EINTR);
        return count < 0 ? NativeResult(-1, errno) : NativeResult(count);
    }

    /// `write(2)` from the borrowed bytes; `value` is the count the one call wrote.
    // SAFETY: write reads at most bytes.length bytes from the borrowed, live slice and keeps no reference.
    package(flint.os) NativeResult writeDescriptor(int descriptor, scope const(ubyte)[] bytes) @trusted nothrow @nogc
    {
        ssize_t count;
        do
            count = write(descriptor, bytes.ptr, bytes.length);
        while (count < 0 && errno == EINTR);
        return count < 0 ? NativeResult(-1, errno) : NativeResult(count);
    }

    /// `pread(2)` at offset `at`.
    // SAFETY: pread writes at most buffer.length bytes into the borrowed, live slice and keeps no reference.
    package(flint.os) NativeResult readDescriptorAt(int fd, scope ubyte[] buffer, long at) @trusted nothrow @nogc
    {
        ssize_t count;
        do
            count = pread(fd, buffer.ptr, buffer.length, cast(off_t) at);
        while (count < 0 && errno == EINTR);
        return count < 0 ? NativeResult(-1, errno) : NativeResult(count);
    }

    /// `pwrite(2)` at offset `at`.
    // SAFETY: pwrite reads at most bytes.length bytes from the borrowed, live slice and keeps no reference.
    package(flint.os) NativeResult writeDescriptorAt(int fd, scope const(ubyte)[] bytes, long at) @trusted nothrow @nogc
    {
        ssize_t count;
        do
            count = pwrite(fd, bytes.ptr, bytes.length, cast(off_t) at);
        while (count < 0 && errno == EINTR);
        return count < 0 ? NativeResult(-1, errno) : NativeResult(count);
    }

    /// `lseek(2)`; `whence` is 0 (set), 1 (current) or 2 (end). `value` is the new position.
    package(flint.os) NativeResult seekDescriptor(int descriptor, long offset, int whence) nothrow @nogc
    {
        static immutable int[3] whences = [SEEK_SET, SEEK_CUR, SEEK_END];
        if (whence < 0 || whence > 2)
            return NativeResult(-1, EINVAL);
        const position = lseek(descriptor, cast(off_t) offset, whences[whence]);
        return position < 0 ? NativeResult(-1, lastError()) : NativeResult(position);
    }

    /// `ftruncate(2)`.
    package(flint.os) NativeResult truncateDescriptor(int descriptor, long length) nothrow @nogc
    {
        int result;
        do
            result = ftruncate(descriptor, cast(off_t) length);
        while (result < 0 && lastError() == EINTR);
        return result < 0 ? NativeResult(-1, lastError()) : NativeResult(0);
    }

    /// `fsync(2)`.
    package(flint.os) NativeResult syncDescriptor(int descriptor) nothrow @nogc
    {
        return fsync(descriptor) < 0 ? NativeResult(-1, lastError()) : NativeResult(0);
    }

    /// The readable byte count of a character device, pipe or socket (FIONREAD).
    // SAFETY: ioctl(FIONREAD) writes one int into the local; nothing else is passed.
    package(flint.os) NativeResult queuedBytes(int descriptor) @trusted nothrow @nogc
    {
        int count;
        int result;
        do
            result = ioctl(descriptor, FIONREAD, &count);
        while (result < 0 && errno == EINTR);
        return result < 0 ? NativeResult(-1, errno) : NativeResult(count);
    }

    /// `fcntl` record lock over `[position, position + size)` (`size` 0: to the end of the file, as Java's
    /// `Long.MAX_VALUE`); `readLock` takes a shared (read) lock, `wait` blocks (F_SETLKW), `release` unlocks.
    // SAFETY: fcntl reads the local flock record synchronously and keeps no reference.
    package(flint.os) NativeResult lockRange(int descriptor, long position, long size, bool readLock,
            bool wait, bool release) @trusted nothrow @nogc
    {
        import core.sys.posix.fcntl : F_RDLCK, F_SETLK, F_SETLKW, F_UNLCK, F_WRLCK, fcntl, flock;

        flock record;
        record.l_whence = SEEK_SET;
        record.l_start = cast(off_t) position;
        record.l_len = cast(off_t) size;
        record.l_type = release ? F_UNLCK : readLock ? F_RDLCK : F_WRLCK;
        const result = fcntl(descriptor, wait ? F_SETLKW : F_SETLK, &record);
        return result < 0 ? NativeResult(-1, errno) : NativeResult(0);
    }

    /// Whether `mode` names a character device, FIFO or socket, where FIONREAD answers `available`.
    package(flint.os) bool isStreamMode(long mode) pure nothrow @nogc
    {
        const kind = mode & S_IFMT;
        return kind == S_IFCHR || kind == S_IFIFO || kind == S_IFSOCK;
    }

    /// Whether `mode` names a regular file.
    package(flint.os) bool isRegularMode(long mode) pure nothrow @nogc
    {
        return (mode & S_IFMT) == S_IFREG;
    }

    /// Close `descriptor`. Java's `fileDescriptorClose`: 0, 1 and 2 are redirected to /dev/null instead, so a later
    /// open can't take their numbers; EINTR from close counts as closed.
    package(flint.os) NativeResult closeDescriptor(int descriptor) nothrow @nogc
    {
        if (descriptor >= 0 && descriptor <= 2)
        {
            static immutable char[10] devNull = "/dev/null\0";
            const sink = openTerminated(devNull[], O_WRONLY | O_CLOEXEC);
            if (sink.error != 0)
                return sink;
            const duplicated = dup2(cast(int) sink.value, descriptor);
            const duplicateError = duplicated < 0 ? lastError() : 0;
            closeQuietly(cast(int) sink.value);
            return duplicated < 0 ? NativeResult(-1, duplicateError) : NativeResult(0);
        }
        if (close(descriptor) < 0 && lastError() != EINTR)
            return NativeResult(-1, lastError());
        return NativeResult(0);
    }

    // Close a descriptor on an error path, where a second failure has nothing to add.
    private void closeQuietly(int descriptor) nothrow @nogc
    {
        cast(void) close(descriptor);
    }

    // SAFETY: errno is the calling thread's own variable; reading it has no memory effect.
    private int lastError() @trusted nothrow @nogc
    {
        return errno;
    }

    version (unittest)
    {
        // SAFETY: test helper; the path is copied into a local NUL-terminated buffer that unlink only reads.
        package(flint.os) void removeTestPath(scope const(char)[] path) @trusted nothrow @nogc
        {
            import core.sys.posix.unistd : unlink;

            char[nativePathCapacity] native = void;
            if (path.length >= native.length)
                return;
            native[0 .. path.length] = path;
            native[path.length] = '\0';
            cast(void) unlink(native.ptr);
        }

        // SAFETY: test helper; pipe writes two ints into the caller's fixed-size array.
        package(flint.os) int makeTestPipe(ref int[2] ends) @trusted nothrow @nogc
        {
            import core.sys.posix.unistd : pipe;

            return pipe(ends);
        }

        // SAFETY: test helper; the forked child opens its own descriptor, tries the lock and leaves with the result.
        @trusted package(flint.os) int childHoldsLock(scope const(char)[] path, long position, long size)
        {
            import core.sys.posix.sys.wait : WEXITSTATUS, waitpid;
            import core.sys.posix.unistd : _exit, fork;
            import flint.os.file : FileOpenMode, LockResult, closedFile, lockFile, openFile;

            const child = fork();
            if (child == 0)
            {
                const fd = openFile(path, FileOpenMode.readWrite);
                _exit(fd.failed ? 99 : cast(int) lockFile(cast(int) fd.value, position, size, false, false).value);
            }
            int raw;
            waitpid(child, &raw, 0);
            return WEXITSTATUS(raw);
        }

        @("native file wrappers reject unterminated paths and unknown seek origins")
        unittest
        {
            assert(openTerminated("", O_RDONLY) == NativeResult(-1, EINVAL));
            immutable char[1] unterminated = ['x'];
            assert(openTerminated(unterminated[], O_RDONLY) == NativeResult(-1, EINVAL));
            assert(seekDescriptor(0, 0, 3) == NativeResult(-1, EINVAL));
        }

        @("native file wrappers report a closed descriptor as EBADF")
        unittest
        {
            import core.stdc.errno : EBADF;

            ubyte[4] buffer;
            const failed = NativeResult(-1, EBADF);
            assert(readDescriptor(-1, buffer[]) == failed);
            assert(writeDescriptor(-1, buffer[]) == failed);
            assert(readDescriptorAt(-1, buffer[], 0) == failed);
            assert(writeDescriptorAt(-1, buffer[], 0) == failed);
            assert(statDescriptor(-1) == failed);
            assert(queuedBytes(-1) == failed);
            assert(closeDescriptor(-1) == failed);
            assert(syncDescriptor(-1) == failed);
            assert(truncateDescriptor(-1, 0) == failed);
            assert(seekDescriptor(-1, 0, 0) == failed);
        }
    }
}
