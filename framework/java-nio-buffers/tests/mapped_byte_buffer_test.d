// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
MappedByteBuffer over a recording MappedMemory: offsets reach the memory relative to the storage's start, views keep
the memory and the as*Buffer views pin it. The real mapping is checked against Temurin in flint:java-nio-channels-file
(file_channel_open_map_test.d).
+/
module mapped_byte_buffer_test;

import flint.java.nio.bytebuffer : ByteBuffer;
import flint.java.nio.mappedbytebuffer : MappedByteBuffer, MappedMemory, newMappedByteBuffer;

@safe:

private final class Recorder : MappedMemory
{
    string calls;
    bool pinned;

    bool isLoaded(size_t offset, size_t length)
    {
        calls ~= "isLoaded " ~ number(offset) ~ " " ~ number(length) ~ ";";
        return false;
    }

    void load(size_t offset, size_t length)
    {
        calls ~= "load " ~ number(offset) ~ " " ~ number(length) ~ ";";
    }

    void force(size_t offset, size_t length)
    {
        calls ~= "force " ~ number(offset) ~ " " ~ number(length) ~ ";";
    }

    void pin() pure nothrow @nogc
    {
        pinned = true;
    }
}

private string number(size_t value) pure nothrow
{
    char[20] digits;
    size_t at = digits.length;
    do
    {
        digits[--at] = cast(char)('0' + value % 10);
        value /= 10;
    }
    while (value != 0);
    return digits[at .. $].idup;
}

@("memory operations get offsets from the storage's start, after Java's checks")
unittest
{
    import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;

    auto memory = new Recorder;
    auto storage = new byte[32];
    auto buffer = newMappedByteBuffer(storage, 8, 16, false, memory);
    assert(!buffer.isLoaded());
    assert(buffer.load() is buffer && buffer.force() is buffer && buffer.force(2, 3) is buffer);
    assert(memory.calls == "isLoaded 8 16;load 8 16;force 8 16;force 10 3;");
    bool threw;
    try
        buffer.force(15, 2);
    catch (IndexOutOfBoundsException e)
        threw = e.msg == "Range [15, 15 + 2) out of bounds for length 16";
    assert(threw);
}

@("views share the storage and the memory; as*Buffer views pin it")
unittest
{
    auto memory = new Recorder;
    auto storage = new byte[16];
    auto buffer = newMappedByteBuffer(storage, 4, 8, false, memory);
    buffer.put(cast(byte) 7).put(cast(byte) 9);
    auto slice = buffer.slice();
    assert(storage[4] == 7 && storage[5] == 9);
    assert(slice.toString() == "java.nio.DirectByteBuffer[pos=0 lim=6 cap=6]");
    slice.put(0, cast(byte) 1);
    assert(storage[6] == 1);
    assert(slice.force(1, 2) is slice && memory.calls == "force 7 2;");
    auto view = buffer.duplicate().asReadOnlyBuffer();
    assert(view.isReadOnly() && view.isDirect() && !view.hasArray());
    assert(view.toString() == "java.nio.DirectByteBufferR[pos=2 lim=8 cap=8]");
    assert(cast(MappedByteBuffer) view !is null);
    assert(!memory.pinned);
    cast(void) buffer.asIntBuffer();
    assert(memory.pinned);
}

@("an empty mapping is loaded and checks nothing")
unittest
{
    auto buffer = newMappedByteBuffer(null, 0, 0, true, null);
    assert(buffer.isLoaded() && buffer.force(5, 10) is buffer && buffer.load() is buffer);
    assert(buffer.toString() == "java.nio.DirectByteBufferR[pos=0 lim=0 cap=0]");
    assert(buffer.alignmentOffset(3, 4096) == 3);
}
