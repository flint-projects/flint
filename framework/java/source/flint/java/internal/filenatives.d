/++
The `java.io` file natives of the compiled JDK (ADR-038 engines): what `FileInputStream`, `FileOutputStream`,
`RandomAccessFile` and `FileDescriptor` declare `native` (`io_util.c`, `io_util_md.c`, `FileInputStream.c`,
`RandomAccessFile.c`, `FileDescriptor_md.c`), over `flint.os.file`, on the descriptor number the Java object's
`FileDescriptor` holds.

Each failure is the JDK's, class and message, so the binding rows' `throws` and the compiled tree's boundary (CL60)
hand compiled code the compiled class:
- a closed descriptor (-1): `IOException` "Stream Closed";
- an open that fails: `FileNotFoundException` "`path` (`reason`)", the reason as `strerror` words it
  ("No such file or directory", "Is a directory", "Permission denied"); a NUL in the path: "Invalid file path";
- a failed call: `IOException` with the system's reason, or the JDK's fallback when there is none
  (`JNU_ThrowIOExceptionWithLastError`: "Read error", "Write error", "Seek failed", "Seek error",
  "GetLength failed", "setLength failed", "close failed");
- `RandomAccessFile.seek0` with a negative position: "Negative seek offset"; `FileDescriptor.sync0`:
  `SyncFailedException` "sync failed";
- `readBytes`/`writeBytes` with a range outside the array: `IndexOutOfBoundsException` with no message, as
  `io_util.c` throws it.

The descriptor and the open mode come from the binding: the JDK's natives read them from the Java object (`fd.fd`,
`fd.append`). Reads and writes go straight between the caller's array and the descriptor: no buffer is allocated
(the JDK copies through a stack or malloc'ed buffer; D slices need no copy). A failure allocates its exception.
+/
module flint.java.internal.filenatives;

import flint.java.io.filenotfoundexception : FileNotFoundException;
import flint.java.io.ioexception : IOException;
import flint.java.io.syncfailedexception : SyncFailedException;
import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
import flint.os.file : closedFile, closeFile, fileAvailable, fileErrorText, fileLength, FileOpenMode, FileOutcome,
    filePosition, openFile, readFile, seekFile, setFileLength, skipFile, syncFile, writeFile;

@safe:

/// `FileInputStream.open0`, `FileOutputStream.open0(path, append)`, `RandomAccessFile.open0(path, mode)`: the new
/// descriptor, or `FileNotFoundException`. `mode` is `flint.os.file.FileOpenMode`.
int javaFileOpen(string path, FileOpenMode mode)
{
    foreach (c; path)
        if (c == '\0')
            throw new FileNotFoundException("Invalid file path");
    const outcome = openFile(path, mode);
    if (outcome.failed)
        notFound(path, outcome.error);
    return cast(int) outcome.value;
}

/// `FileOutputStream.open0(path, append)`'s open mode.
FileOpenMode outputMode(bool append) pure nothrow @nogc
{
    return append ? FileOpenMode.append : FileOpenMode.write;
}

/// `RandomAccessFile.open0(path, mode)`'s open mode from the Java mode bits (`O_RDONLY` 1, `O_RDWR` 2, `O_SYNC` 4,
/// `O_DSYNC` 8, as `RandomAccessFile`'s constructor computes them from "r", "rw", "rws", "rwd").
FileOpenMode randomAccessMode(int mode) pure nothrow @nogc
{
    if ((mode & 2) == 0)
        return FileOpenMode.read;
    if (mode & 4)
        return FileOpenMode.readWriteSync;
    if (mode & 8)
        return FileOpenMode.readWriteDataSync;
    return FileOpenMode.readWrite;
}

/// `FileInputStream.read0()`, `RandomAccessFile.read0()`: the next byte (0 to 255), or -1 at the end.
int javaFileRead(int fd)
{
    ubyte[1] one;
    const outcome = readFile(open(fd), one[]);
    if (outcome.failed)
        lastError(outcome.error, "Read error");
    return outcome.value == 0 ? -1 : one[0];
}

/// `FileInputStream.readBytes(b, off, len)`, `RandomAccessFile.readBytes0(b, off, len)`: the bytes read into
/// `b[off .. off + len]`, or -1 at the end; 0 for `len == 0`.
int javaFileReadBytes(int fd, scope byte[] b, int off, int len)
{
    checkRange(b.length, off, len);
    if (len == 0)
        return 0;
    const outcome = readFile(open(fd), cast(ubyte[]) b[off .. off + len]);
    if (outcome.failed)
        lastError(outcome.error, "Read error");
    return outcome.value == 0 ? -1 : cast(int) outcome.value;
}

/// `FileOutputStream.write(b, append)`, `RandomAccessFile.write0(b)`: write the low byte of `b`. Appending is the
/// descriptor's own mode (`O_APPEND`), as on Linux.
void javaFileWrite(int fd, int b)
{
    ubyte[1] one = [cast(ubyte) b];
    const outcome = writeFile(open(fd), one[]);
    if (outcome.failed)
        lastError(outcome.error, "Write error");
}

/// `FileOutputStream.writeBytes(b, off, len, append)`, `RandomAccessFile.writeBytes0(b, off, len)`: write all of
/// `b[off .. off + len]`, repeating short writes.
void javaFileWriteBytes(int fd, scope const(byte)[] b, int off, int len)
{
    checkRange(b.length, off, len);
    if (len == 0)
        return;
    const outcome = writeFile(open(fd), cast(const(ubyte)[]) b[off .. off + len]);
    if (outcome.failed)
        lastError(outcome.error, "Write error");
}

/// `FileInputStream.position0()`, `RandomAccessFile.getFilePointer()`: the current position.
long javaFilePosition(int fd)
{
    const outcome = filePosition(open(fd));
    if (outcome.failed)
        lastError(outcome.error, "Seek failed");
    return outcome.value;
}

/// `RandomAccessFile.seek0(pos)`.
void javaFileSeek(int fd, long pos)
{
    const descriptor = open(fd);
    if (pos < 0)
        throw new IOException("Negative seek offset");
    const outcome = seekFile(descriptor, pos);
    if (outcome.failed)
        lastError(outcome.error, "Seek failed");
}

/// `FileInputStream.length0()`, `RandomAccessFile.length0()`: the file's length.
long javaFileLength(int fd)
{
    const outcome = fileLength(open(fd));
    if (outcome.failed)
        lastError(outcome.error, "GetLength failed");
    return outcome.value;
}

/// `RandomAccessFile.setLength0(newLength)`: truncate or extend; the position is kept, or moved to the new end.
void javaFileSetLength(int fd, long newLength)
{
    const outcome = setFileLength(open(fd), newLength);
    if (outcome.failed)
        lastError(outcome.error, "setLength failed");
}

/// `FileInputStream.skip0(n)`: the distance moved, which may pass the end.
long javaFileSkip(int fd, long n)
{
    const outcome = skipFile(open(fd), n);
    if (outcome.failed)
        lastError(outcome.error, "Seek error");
    return outcome.value;
}

/// `FileInputStream.available0()`: the bytes readable without blocking, clamped to 0 .. `int.max` as the JDK does.
int javaFileAvailable(int fd)
{
    const outcome = fileAvailable(open(fd));
    if (outcome.failed)
        lastError(outcome.error, null);
    return outcome.value < 0 ? 0 : outcome.value > int.max ? int.max : cast(int) outcome.value;
}

/// `FileDescriptor.sync0()`: force the file to the device, or `SyncFailedException` "sync failed".
void javaFileSync(int fd)
{
    if (syncFile(fd).failed)
        throw new SyncFailedException("sync failed");
}

/// `FileDescriptor.close0()`: close `fd` (the standard descriptors are redirected to /dev/null instead); a closed
/// descriptor (-1) is a no-op. The caller sets its `fd` field to -1 first, as the JDK's `fileDescriptorClose` does.
void javaFileClose(int fd)
{
    if (fd == closedFile)
        return;
    const outcome = closeFile(fd);
    if (outcome.failed)
        lastError(outcome.error, "close failed");
}

// The descriptor of an open stream, or "Stream Closed".
private int open(int fd)
{
    if (fd == closedFile)
        streamClosed();
    return fd;
}

// io_util.c's range check: a range outside the array is IndexOutOfBoundsException with no message.
private void checkRange(size_t length, int off, int len)
{
    if (off < 0 || len < 0 || cast(long) off + len > cast(long) length)
        outOfBounds();
}

pragma(inline, false) private noreturn streamClosed() pure
{
    throw new IOException("Stream Closed");
}

pragma(inline, false) private noreturn outOfBounds() pure
{
    throw new IndexOutOfBoundsException;
}

// JNU_ThrowIOExceptionWithLastError: the system's reason, or `fallback` when the call left no error number.
pragma(inline, false) private noreturn lastError(int error, string fallback)
{
    char[24] scratch;
    throw new IOException(error != 0 ? fileErrorText(error, scratch).idup : fallback);
}

pragma(inline, false) private noreturn notFound(string path, int error)
{
    char[24] scratch;
    throw new FileNotFoundException((path ~ " (" ~ fileErrorText(error, scratch) ~ ")").idup);
}

@system unittest
{
    // Temurin 21's messages for every failing shape the natives have, and a round trip through all of them, on a
    // scratch file in the working directory (the oracle's sandbox, or the package directory under dub test).
    import core.stdc.stdio : remove;

    void throws(E)(scope void delegate() call, string message)
    {
        try
            call();
        catch (E e)
        {
            assert(typeid(e) is typeid(E), typeid(e).name);
            assert(e.msg == message, e.msg);
            return;
        }
        assert(false, "nothing thrown: " ~ message);
    }

    enum dir = ".";
    enum path = "flint-filenatives-test.tmp";
    scope (exit)
        remove(path.ptr);
    throws!FileNotFoundException(() { javaFileOpen("flint-filenatives-missing/x", FileOpenMode.read); },
            "flint-filenatives-missing/x (No such file or directory)");
    throws!FileNotFoundException(() { javaFileOpen(dir, FileOpenMode.read); }, dir ~ " (Is a directory)");
    throws!FileNotFoundException(() { javaFileOpen("a\0b", FileOpenMode.read); }, "Invalid file path");
    throws!IOException(() { javaFileRead(-1); }, "Stream Closed");
    throws!IOException(() { javaFileWrite(-1, 1); }, "Stream Closed");
    throws!IOException(() { javaFileLength(-1); }, "Stream Closed");
    throws!IOException(() { javaFileSeek(-1, 0); }, "Stream Closed");
    throws!IOException(() { javaFileAvailable(-1); }, "Stream Closed");

    auto fd = javaFileOpen(path, FileOpenMode.readWrite);
    scope (exit)
        javaFileClose(fd);
    byte[] text = [1, 2, 3, 4, 5, 6];
    javaFileWriteBytes(fd, text, 1, 4);
    javaFileWrite(fd, 0x1FF); // the low byte
    assert(javaFileLength(fd) == 5 && javaFilePosition(fd) == 5);
    throws!IOException(() { javaFileSeek(fd, -1); }, "Negative seek offset");
    javaFileSeek(fd, 0);
    assert(javaFileAvailable(fd) == 5);
    assert(javaFileRead(fd) == 2);
    byte[8] into;
    assert(javaFileReadBytes(fd, into[], 2, 6) == 4 && into[2 .. 6] == [3, 4, 5, -1]);
    assert(javaFileReadBytes(fd, into[], 0, 1) == -1 && javaFileRead(fd) == -1);
    assert(javaFileReadBytes(fd, into[], 8, 0) == 0);
    throws!IndexOutOfBoundsException(() { javaFileReadBytes(fd, into[], 4, 5); }, null);
    throws!IndexOutOfBoundsException(() { javaFileWriteBytes(fd, text, -1, 1); }, null);
    javaFileSeek(fd, 1);
    assert(javaFileSkip(fd, 2) == 2 && javaFilePosition(fd) == 3);
    javaFileSetLength(fd, 2);
    assert(javaFileLength(fd) == 2 && javaFilePosition(fd) == 2, "the position moves to the new end");
    javaFileSetLength(fd, 10);
    assert(javaFileLength(fd) == 10 && javaFilePosition(fd) == 2);
    javaFileSync(fd);
    javaFileClose(-1); // a closed descriptor: nothing to do
    assert(outputMode(true) == FileOpenMode.append && outputMode(false) == FileOpenMode.write);
    assert(randomAccessMode(1) == FileOpenMode.read && randomAccessMode(2) == FileOpenMode.readWrite);
    assert(randomAccessMode(2 | 4) == FileOpenMode.readWriteSync && randomAccessMode(2 | 8) == FileOpenMode.readWriteDataSync);
}
