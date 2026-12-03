/++
The file-descriptor engine: open, read, write, position, length and close of a native file, with the semantics the
JDK's `java.io` natives give them (`io_util.c`, `io_util_md.c`, `RandomAccessFile.c`, `FileInputStream.c`).
`flint:java`'s `FileDescriptor`, `FileInputStream`, `FileOutputStream` and `RandomAccessFile` are thin facades over it
(engine bindings `os.file.*`, docs/spring/phase2/jdk-engines.md).

Every call is synchronous, `nothrow @nogc`, and reports failure as the platform error number in `FileOutcome.error`;
`fileErrorText` gives the text Java puts in the exception message (`strerror`, glibc wording on every target, so the
messages match the JDK on Linux). The caller owns the descriptor and closes it once.
+/
module flint.os.file;

@safe:

version (linux)
    version = NativeFiles;
else version (OSX)
    version = NativeFiles;

version (NativeFiles) import flint.os.sys.files : NativeResult, closeDescriptor, isRegularMode,
    isStreamMode, lockRange, openFlags,
    openPath, queuedBytes, readDescriptor, readDescriptorAt, seekDescriptor, statDescriptor,
    syncDescriptor, truncateDescriptor, writeDescriptor, writeDescriptorAt;

/// How a file is opened: the modes of Java's file streams and `RandomAccessFile`.
enum FileOpenMode : ubyte
{
    /// Read only (`FileInputStream`, `RandomAccessFile` "r").
    read,
    /// Write, created and truncated (`FileOutputStream`).
    write,
    /// Write at the end, created when missing (`FileOutputStream` with `append`).
    append,
    /// Read and write, created when missing (`RandomAccessFile` "rw").
    readWrite,
    /// Read and write with synchronous content and metadata updates ("rws").
    readWriteSync,
    /// Read and write with synchronous content updates ("rwd").
    readWriteDataSync,
}

/// The descriptor value of a closed or never-opened file, as Java's `FileDescriptor.fd` is -1.
enum int closedFile = -1;

/// The result of one native file call: `value`, or a nonzero platform error number in `error`.
struct FileOutcome
{
    /// The call's result: a descriptor, a byte count (0 at the end of a read), a position or a length.
    long value;
    /// The platform error number, 0 on success.
    int error;

    /// Whether the call failed.
    bool failed() const pure nothrow @nogc
    {
        return error != 0;
    }
}

/// The standard input, output and error descriptors (Java's `FileDescriptor.in`, `out` and `err`).
enum int standardInput = 0, standardOutput = 1, standardError = 2;

/// Open `path` (UTF-8, no NUL) in `mode`. As the JDK does, trailing slashes are removed and a directory is refused
/// with EISDIR, whatever the mode. `value` is the new descriptor.
FileOutcome openFile(scope const(char)[] path, FileOpenMode mode) nothrow @nogc
{
    version (NativeFiles)
        return outcome(openPath(path, openFlags[mode]));
    else
        return unsupported();
}

/// Read at most `buffer.length` bytes at the current position. `value` is the count, 0 at the end of the file.
FileOutcome readFile(int descriptor, scope ubyte[] buffer) nothrow @nogc
{
    version (NativeFiles)
        return outcome(readDescriptor(descriptor, buffer[0 .. capped(buffer.length)]));
    else
        return unsupported();
}

/// Write every byte of `bytes` at the current position (at the end for an append descriptor), repeating short
/// writes as the JDK's `writeBytes` does. `value` is the count written; on failure, the count before it.
FileOutcome writeFile(int descriptor, scope const(ubyte)[] bytes) nothrow @nogc
{
    version (NativeFiles)
    {
        size_t written;
        while (written < bytes.length)
        {
            const step = writeDescriptor(descriptor, bytes[written .. written + capped(bytes.length - written)]);
            if (step.error != 0)
                return FileOutcome(written, step.error);
            written += step.value;
        }
        return FileOutcome(written);
    }
    else
        return unsupported();
}

/// Read at most `buffer.length` bytes at `position` without moving the file position (`FileChannel.read(dst, pos)`).
FileOutcome readFileAt(int descriptor, scope ubyte[] buffer, long position) nothrow @nogc
{
    version (NativeFiles)
        return outcome(readDescriptorAt(descriptor, buffer[0 .. capped(buffer.length)], position));
    else
        return unsupported();
}

/// Write `bytes` at `position` without moving the file position. `value` is the count written by the one call.
FileOutcome writeFileAt(int descriptor, scope const(ubyte)[] bytes, long position) nothrow @nogc
{
    version (NativeFiles)
        return outcome(writeDescriptorAt(descriptor, bytes[0 .. capped(bytes.length)], position));
    else
        return unsupported();
}

/// The current file position.
FileOutcome filePosition(int descriptor) nothrow @nogc
{
    return seek(descriptor, 0, 1);
}

/// Move to the absolute `position`. A negative position is the caller's to refuse (Java: "Negative seek offset").
FileOutcome seekFile(int descriptor, long position) nothrow @nogc
{
    return seek(descriptor, position, 0);
}

/// Move by `delta` from the current position, as `FileInputStream.skip0`. `value` is the distance moved.
FileOutcome skipFile(int descriptor, long delta) nothrow @nogc
{
    const current = seek(descriptor, 0, 1);
    if (current.failed)
        return current;
    const end = seek(descriptor, delta, 1);
    if (end.failed)
        return end;
    return FileOutcome(end.value - current.value);
}

/// The file's length in bytes (`fstat` size).
FileOutcome fileLength(int descriptor) nothrow @nogc
{
    version (NativeFiles)
        return outcome(statDescriptor(descriptor, true));
    else
        return unsupported();
}

/// Truncate or extend the file to `length`, as `RandomAccessFile.setLength0`: the position is kept, or moved to the
/// new end when it was beyond it.
FileOutcome setFileLength(int descriptor, long length) nothrow @nogc
{
    version (NativeFiles)
    {
        const current = seek(descriptor, 0, 1);
        if (current.failed)
            return current;
        const truncated = truncateDescriptor(descriptor, length);
        if (truncated.error != 0)
            return outcome(truncated);
        const moved = current.value > length ? seek(descriptor, 0, 2) : seek(descriptor, current.value, 0);
        return moved.failed ? moved : FileOutcome(0);
    }
    else
        return unsupported();
}

/// How many bytes can be read without blocking, as the JDK's `handleAvailable`: FIONREAD for a character device,
/// pipe or socket, else the distance from the position to the end. May be negative or exceed `int.max`; Java's
/// `available` clamps it.
FileOutcome fileAvailable(int descriptor) nothrow @nogc
{
    version (NativeFiles)
    {
        long size = -1;
        const mode = statDescriptor(descriptor);
        if (mode.error == 0 && isStreamMode(mode.value))
        {
            const queued = queuedBytes(descriptor);
            if (queued.error == 0)
                return FileOutcome(queued.value);
        }
        else if (mode.error == 0 && isRegularMode(mode.value))
            size = statDescriptor(descriptor, true).value;
        const current = seek(descriptor, 0, 1);
        if (current.failed)
            return current;
        if (size < current.value)
        {
            const end = seek(descriptor, 0, 2);
            if (end.failed)
                return end;
            size = end.value;
            const back = seek(descriptor, current.value, 0);
            if (back.failed)
                return back;
        }
        return FileOutcome(size - current.value);
    }
    else
        return unsupported();
}

/// Force the file's content and metadata to the device (`fsync`).
FileOutcome syncFile(int descriptor) nothrow @nogc
{
    version (NativeFiles)
        return outcome(syncDescriptor(descriptor));
    else
        return unsupported();
}

/// Close `descriptor`. As the JDK does, the standard descriptors 0, 1 and 2 are redirected to /dev/null instead of
/// closed, and EINTR counts as closed.
FileOutcome closeFile(int descriptor) nothrow @nogc
{
    version (NativeFiles)
        return outcome(closeDescriptor(descriptor));
    else
        return unsupported();
}

/// The outcome of a lock attempt: taken, held by another process (only without waiting), or interrupted.
enum LockResult : ubyte
{
    /// The lock is held.
    locked,
    /// Another process holds a conflicting lock (`tryLock`).
    unavailable,
    /// A signal interrupted the wait.
    interrupted,
}

/++
Lock `[position, position + size)` of the file, as the JDK's `UnixFileDispatcherImpl.lock0`: `size == long.max`
locks to the end of the file whatever its length; `readLock` takes a shared (read) lock; `wait` blocks until the
lock is free.
`value` is a `LockResult`; any other failure is an error (Java: "Lock failed").
+/
FileOutcome lockFile(int descriptor, long position, long size, bool readLock, bool wait) nothrow @nogc
{
    version (NativeFiles)
    {
        import core.stdc.errno : EACCES, EAGAIN, EINTR;

        const result = lockRange(descriptor, position, size == long.max ? 0 : size, readLock, wait, false);
        if (result.error == 0)
            return FileOutcome(LockResult.locked);
        if (!wait && (result.error == EAGAIN || result.error == EACCES))
            return FileOutcome(LockResult.unavailable);
        if (result.error == EINTR)
            return FileOutcome(LockResult.interrupted);
        return outcome(result);
    }
    else
        return unsupported();
}

/// Release the lock on `[position, position + size)` (`release0`; `size == long.max`: to the end).
FileOutcome unlockFile(int descriptor, long position, long size) nothrow @nogc
{
    version (NativeFiles)
        return outcome(lockRange(descriptor, position, size == long.max ? 0 : size, false, false, true));
    else
        return unsupported();
}

/++
The `strerror` text Java puts in an I/O exception's message for `error` (`JNU_ThrowIOExceptionWithLastError`,
`FileNotFoundException`'s reason), in glibc's wording on every target. An unlisted number gives glibc's
"Unknown error <n>", written into `scratch`.
+/
const(char)[] fileErrorText(int error, return ref char[24] scratch) pure nothrow @nogc
{
    foreach (entry; errorTexts)
        if (entry.number == error)
            return entry.text;
    return unknownError(error, scratch);
}

private struct ErrorText
{
    int number;
    string text;
}

private immutable ErrorText[] errorTexts = () {
    import core.stdc.errno : E2BIG, EACCES, EAGAIN, EBADF, EBUSY, EDQUOT, EEXIST, EFAULT, EFBIG,
        EINTR, EINVAL, EIO, EISDIR, ELOOP, EMFILE, ENAMETOOLONG, ENFILE, ENODEV, ENOENT, ENOMEM,
        ENOSPC, ENOSYS, ENOTDIR, ENOTSUP, ENXIO, EOVERFLOW, EPERM, EPIPE, EROFS, ESPIPE, ETXTBSY, EXDEV;

    return [
        ErrorText(EPERM, "Operation not permitted"), ErrorText(ENOENT, "No such file or directory"),
        ErrorText(EINTR, "Interrupted system call"), ErrorText(EIO, "Input/output error"),
        ErrorText(ENXIO, "No such device or address"), ErrorText(E2BIG, "Argument list too long"),
        ErrorText(EBADF, "Bad file descriptor"), ErrorText(EAGAIN, "Resource temporarily unavailable"),
        ErrorText(ENOMEM, "Cannot allocate memory"), ErrorText(EACCES, "Permission denied"),
        ErrorText(EFAULT, "Bad address"), ErrorText(EBUSY, "Device or resource busy"),
        ErrorText(EEXIST, "File exists"), ErrorText(EXDEV, "Invalid cross-device link"),
        ErrorText(ENODEV, "No such device"), ErrorText(ENOTDIR, "Not a directory"),
        ErrorText(EISDIR, "Is a directory"), ErrorText(EINVAL, "Invalid argument"),
        ErrorText(ENFILE, "Too many open files in system"), ErrorText(EMFILE, "Too many open files"),
        ErrorText(ETXTBSY, "Text file busy"), ErrorText(EFBIG, "File too large"),
        ErrorText(ENOSPC, "No space left on device"), ErrorText(ESPIPE, "Illegal seek"),
        ErrorText(EROFS, "Read-only file system"), ErrorText(EPIPE, "Broken pipe"),
        ErrorText(ENAMETOOLONG, "File name too long"), ErrorText(ENOSYS,
                "Function not implemented"), ErrorText(ELOOP,
                "Too many levels of symbolic links"),
        ErrorText(EOVERFLOW, "Value too large for defined data type"),
        ErrorText(EDQUOT, "Disk quota exceeded"), ErrorText(ENOTSUP, "Operation not supported"),
    ];
}();

private const(char)[] unknownError(int error, return ref char[24] scratch) pure nothrow @nogc
{
    enum prefix = "Unknown error ";
    scratch[0 .. prefix.length] = prefix;
    char[12] digits;
    size_t at = digits.length;
    long value = error < 0 ? -cast(long) error : error;
    do
    {
        digits[--at] = cast(char)('0' + value % 10);
        value /= 10;
    }
    while (value != 0);
    if (error < 0)
        digits[--at] = '-';
    const count = digits.length - at;
    scratch[prefix.length .. prefix.length + count] = digits[at .. $];
    return scratch[0 .. prefix.length + count];
}

private FileOutcome seek(int descriptor, long offset, int whence) nothrow @nogc
{
    version (NativeFiles)
        return outcome(seekDescriptor(descriptor, offset, whence));
    else
        return unsupported();
}

// One read or write moves at most int.max bytes, as Java's arrays and POSIX's SSIZE_MAX allow.
private size_t capped(size_t length) pure nothrow @nogc
{
    return length > int.max ? int.max : length;
}

version (NativeFiles)
{
    private FileOutcome outcome(NativeResult result) pure nothrow @nogc
    {
        return FileOutcome(result.value, result.error);
    }
}
else
{
    private FileOutcome unsupported() nothrow @nogc
    {
        import core.stdc.errno : ENOSYS;

        return FileOutcome(-1, ENOSYS);
    }
}
version (NativeFiles) version (unittest)
{
    import flint.os.sys.files : makeTestPipe, removeTestPath;

    private struct TempFile
    {
        char[64] storage;
        size_t length;

        const(char)[] path() const return
        {
            return storage[0 .. length];
        }
    }

    // A path under /tmp unique to this process and test tag; the test removes it.
    private TempFile tempPath(string tag) nothrow @nogc
    {
        import core.sys.posix.unistd : getpid;

        TempFile file;
        enum prefix = "/tmp/flint-os-file-";
        file.storage[0 .. prefix.length] = prefix;
        size_t at = prefix.length;
        file.storage[at .. at + tag.length] = tag;
        at += tag.length;
        file.storage[at++] = '-';
        char[24] scratch;
        foreach (c; unknownError(getpid(), scratch)["Unknown error ".length .. $])
            file.storage[at++] = c;
        file.length = at;
        return file;
    }

    private void removePath(scope const(char)[] path) nothrow @nogc
    {
        removeTestPath(path);
    }
}

version (NativeFiles) @("files are created, written, positioned, read back, extended and truncated")
unittest
{
    const temp = tempPath("rw");
    scope (exit)
        removePath(temp.path);
    const opened = openFile(temp.path, FileOpenMode.readWrite);
    assert(!opened.failed && opened.value >= 0);
    const fd = cast(int) opened.value;
    scope (exit)
        assert(!closeFile(fd).failed);

    immutable ubyte[5] hello = ['h', 'e', 'l', 'l', 'o'];
    assert(writeFile(fd, hello[]).value == 5);
    assert(filePosition(fd).value == 5);
    assert(fileLength(fd).value == 5);
    assert(seekFile(fd, 1).value == 1);
    ubyte[8] buffer;
    assert(readFile(fd, buffer[0 .. 3]).value == 3 && buffer[0 .. 3] == "ell");
    assert(fileAvailable(fd).value == 1);
    assert(readFile(fd, buffer[]).value == 1);
    assert(readFile(fd, buffer[]).value == 0, "the end of the file reads 0 bytes");
    assert(fileAvailable(fd).value == 0);

    // Positional calls leave the position alone.
    assert(readFileAt(fd, buffer[0 .. 2], 3).value == 2 && buffer[0 .. 2] == "lo");
    assert(writeFileAt(fd, hello[0 .. 1], 7).value == 1);
    assert(filePosition(fd).value == 5 && fileLength(fd).value == 8);

    // A seek past the end then a read reaches the end; available is negative there, Java clamps it.
    assert(seekFile(fd, 20).value == 20);
    assert(readFile(fd, buffer[]).value == 0);
    assert(fileAvailable(fd).value == -12);

    // setLength keeps a position inside the new length and moves one beyond it to the new end.
    assert(seekFile(fd, 2).value == 2);
    assert(!setFileLength(fd, 4).failed && filePosition(fd).value == 2 && fileLength(fd).value == 4);
    assert(seekFile(fd, 4).value == 4);
    assert(!setFileLength(fd, 1).failed && filePosition(fd).value == 1 && fileLength(fd).value == 1);
    assert(!setFileLength(fd, 10).failed && filePosition(fd).value == 1 && fileLength(fd).value == 10);
    assert(skipFile(fd, 3).value == 3 && filePosition(fd).value == 4);
    assert(skipFile(fd, -2).value == -2 && filePosition(fd).value == 2);
    assert(!syncFile(fd).failed);
}

version (NativeFiles) @("write truncates, append appends, and read refuses to write")
unittest
{
    import core.stdc.errno : EBADF;

    const temp = tempPath("modes");
    scope (exit)
        removePath(temp.path);
    immutable ubyte[3] abc = ['a', 'b', 'c'];
    foreach (round; 0 .. 2)
    {
        const fd = cast(int) openFile(temp.path, FileOpenMode.write).value;
        assert(writeFile(fd, abc[]).value == 3);
        assert(!closeFile(fd).failed);
    }
    const appending = cast(int) openFile(temp.path, FileOpenMode.append).value;
    assert(seekFile(appending, 0).value == 0);
    assert(writeFile(appending, abc[0 .. 1]).value == 1, "append writes at the end whatever the position");
    assert(!closeFile(appending).failed);

    const reading = cast(int) openFile(temp.path, FileOpenMode.read).value;
    scope (exit)
        assert(!closeFile(reading).failed);
    ubyte[8] buffer;
    assert(readFile(reading, buffer[]).value == 4 && buffer[0 .. 4] == "abca");
    const refused = writeFile(reading, abc[]);
    assert(refused.failed && refused.error == EBADF && refused.value == 0);
    char[24] scratch;
    assert(fileErrorText(refused.error, scratch) == "Bad file descriptor");
}

version (NativeFiles) @("opening refuses a missing file, a directory, an empty path and a NUL")
unittest
{
    import core.stdc.errno : EINVAL, EISDIR, ENOENT;

    char[24] scratch;
    const missing = openFile("/tmp/flint-os-file-missing/none", FileOpenMode.read);
    assert(missing.failed && missing.error == ENOENT && missing.value == closedFile);
    assert(fileErrorText(missing.error, scratch) == "No such file or directory");
    foreach (mode; [FileOpenMode.read, FileOpenMode.write, FileOpenMode.readWrite])
    {
        const directory = openFile("/tmp/", mode);
        assert(directory.failed && directory.error == EISDIR, "a directory is refused in every mode");
    }
    assert(fileErrorText(EISDIR, scratch) == "Is a directory");
    assert(openFile("", FileOpenMode.read).error == ENOENT, "an empty path is the kernel's to refuse");
    assert(openFile("/tmp/a\0b", FileOpenMode.read).error == EINVAL);
    assert(fileErrorText(-7, scratch) == "Unknown error -7");
    assert(fileErrorText(100_000, scratch) == "Unknown error 100000");
}

version (NativeFiles) @("trailing slashes are removed before opening, as the JDK does")
unittest
{
    const temp = tempPath("slash");
    scope (exit)
        removePath(temp.path);
    const fd = cast(int) openFile(temp.path, FileOpenMode.write).value;
    assert(!closeFile(fd).failed);
    char[80] withSlashes;
    withSlashes[0 .. temp.path.length] = temp.path;
    withSlashes[temp.path.length .. temp.path.length + 2] = "//";
    const again = openFile(withSlashes[0 .. temp.path.length + 2], FileOpenMode.read);
    assert(!again.failed);
    assert(!closeFile(cast(int) again.value).failed);
}

version (NativeFiles) @("available on a pipe counts the queued bytes")
unittest
{
    int[2] ends;
    assert(makeTestPipe(ends) == 0);
    scope (exit)
    {
        assert(!closeFile(ends[0]).failed);
        assert(!closeFile(ends[1]).failed);
    }
    immutable ubyte[4] data = [1, 2, 3, 4];
    assert(writeFile(ends[1], data[]).value == 4);
    assert(fileAvailable(ends[0]).value == 4);
    import core.stdc.errno : ESPIPE;

    assert(filePosition(ends[0]).error == ESPIPE);
}

version (NativeFiles) @("record locks are taken, refused across processes, and released")
unittest
{
    import core.stdc.errno : EBADF;
    import flint.os.sys.files : childHoldsLock;

    const temp = tempPath("lock");
    scope (exit)
        removePath(temp.path);
    const fd = cast(int) openFile(temp.path, FileOpenMode.readWrite).value;
    scope (exit)
        assert(!closeFile(fd).failed);
    assert(lockFile(fd, 0, long.max, false, false).value == LockResult.locked);
    // Another process can't take an overlapping write lock while this one holds it.
    assert(childHoldsLock(temp.path, 10, 5) == LockResult.unavailable);
    assert(!unlockFile(fd, 0, long.max).failed);
    assert(childHoldsLock(temp.path, 10, 5) == LockResult.locked);
    assert(lockFile(fd, 0, 4, true, true).value == LockResult.locked);
    assert(lockFile(-1, 0, 1, false, false).error == EBADF);
}
