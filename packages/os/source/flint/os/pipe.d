/++
Anonymous pipes for `java.nio.channels.Pipe`: a close-on-exec pair whose ends sit above the standard descriptors,
and switching a descriptor between blocking and non-blocking mode (`configureBlocking`). Reads and writes go through
`flint.os.file`; a non-blocking end that would block reports `wouldBlock`.
+/
module flint.os.pipe;

@safe:

/// Open a pipe. 0 and its read and write ends, or the error number.
int openPipePair(out int reader, out int writer) nothrow @nogc
{
    import flint.os.sys.spawn : openPipe, PipeEnds;

    PipeEnds ends;
    const failure = openPipe(ends);
    reader = ends.reader;
    writer = ends.writer;
    return failure;
}

/// Put `fd` in blocking or non-blocking mode. 0, or the error number.
int setBlocking(int fd, bool blocking) nothrow @nogc
{
    import flint.os.sys.pipes : setDescriptorBlocking;

    return setDescriptorBlocking(fd, blocking);
}

/// Whether `error` (from `flint.os.file`'s outcome) means a non-blocking descriptor had nothing to do.
bool wouldBlock(int error) pure nothrow @nogc
{
    import core.stdc.errno : EAGAIN, EWOULDBLOCK;

    return error == EAGAIN || error == EWOULDBLOCK;
}

@("pipes: a pair carries bytes, and a non-blocking reader with nothing queued would block")
unittest
{
    import flint.os.file : closeFile, readFile, writeFile;

    int reader, writer;
    assert(openPipePair(reader, writer) == 0 && reader > 2 && writer > 2);
    scope (exit)
    {
        closeFile(reader);
        closeFile(writer);
    }
    assert(setBlocking(reader, false) == 0);
    ubyte[4] buffer;
    const empty = readFile(reader, buffer[]);
    assert(empty.failed && wouldBlock(empty.error));
    const ubyte[3] bytes = [1, 2, 3];
    assert(!writeFile(writer, bytes[]).failed);
    const got = readFile(reader, buffer[]);
    assert(!got.failed && got.value == 3 && buffer[0 .. 3] == bytes);
    assert(setBlocking(reader, true) == 0);
    assert(setBlocking(-1, true) != 0);
}
