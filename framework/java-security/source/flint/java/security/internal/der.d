// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
The engine binding of `sun.security.util.DerValue`, `DerInputStream`, `DerOutputStream`, `ObjectIdentifier` and
`HexDumpEncoder`: the DER reads and writes and the hex dumps that ported bodies (`PolicyQualifierInfo`) and SunJCE's
parameter engines make.

Reading follows `DerValue`'s rules exactly, so a malformed encoding fails with the same exception type and message as
on the JDK: tags up to 30, BER's long-form lengths of at most four bytes, `EOFException` for missing content, and
`IOException` otherwise. `new DerValue(byte[])` and `new DerInputStream(byte[])` allow BER, as Java's do, indefinite
lengths included: a value's contents then end at its end-of-contents octets, where Java converts the value to a
definite length first (a malformed indefinite value fails with an `IOException`, whatever the converter's message).
An object identifier is checked and printed as `ObjectIdentifier` does it, with arcs of any size.

`hexDumpBuffer` and `hexDump` are `sun.security.util.HexDumpEncoder`'s `encodeBuffer` and `encode`: lines of a
four-digit offset, sixteen upper-case byte pairs (two extra spaces after the eighth) and the bytes as text, a byte
below `' '` or above `'z'` printing as `'.'`; `encodeBuffer` ends every line with the line separator, `encode` leaves
the last partial line without its text column. They are in this module to keep one module record (ADR-036 probes
link every reachable module's record).

DER is an encoding, not a cryptographic algorithm: the pinned OpenSSL's ASN.1 parser classifies malformed input
differently from `DerValue`, so the reader is this module's code (AGENTS.md's crypto rule concerns algorithms). The
readers are `pure nothrow @nogc` and report a `DerError`; `throwDer` builds Java's exception at the boundary.
+/
module flint.java.security.internal.der;

import flint.java.io.eofexception : EOFException;
import flint.java.io.ioexception : IOException;
import flint.java.lang.system : System;

@safe:

/// The ASN.1 universal tags `DerValue` names.
enum byte tagInteger = 0x02, tagOctetString = 0x04, tagNull = 0x05, tagObjectId = 0x06, tagSequence = 0x30;

/// Why a read failed: each is one exception and message of `DerValue`.
enum DerError : ubyte
{
    none,
    tooShort, /// IOException "Too short"
    tagOver30, /// IOException "Tag number over 30 at <offset> is not supported"
    indefinite, /// IOException "Indefinite length encoding not supported"
    indefinitePrimitive, /// IOException "... not supported with non-constructed data"
    invalidLenByte, /// IOException "Invalid lenByte"
    notEnoughLengthBytes, /// IOException "Not enough length bytes"
    invalidLength, /// IOException "Invalid length bytes"
    notEnoughContent, /// EOFException "not enough content"
    extraData, /// IOException "extra data at the end"
    notOctetString, /// IOException "DerValue.getOctetString, not an Octet String: <tag>"
    notOctetStringInput, /// IOException "DER input not an octet string"
    nestedLimit, /// IOException "Nested OctetString limit reached (30)."
    notInteger, /// IOException "DerValue.getBigIntegerInternal, not expected <tag>"
    zeroLengthInteger, /// IOException "Invalid encoding: zero length Int value"
    integerBelow, /// IOException "Integer below minimum valid value"
    integerAbove, /// IOException "Integer exceeds maximum valid value"
    notOid, /// IOException "DerValue.getOID, not an OID <tag>"
    oidTooLong, /// IOException "ObjectIdentifier encoded length exceeds restriction ..."
    oidNotEnded, /// IOException "ObjectIdentifier() -- Invalid DER encoding, not ended"
    oidExtraOctet, /// IOException "ObjectIdentifier() -- Invalid DER encoding, useless extra octet detected"
}

/// One value: its tag and contents. `offset` is where its tag sits in the outermost encoding, `length` the bytes
/// of tag, length and contents.
struct DerValue
{
    byte tag; /// The identifier octet.
    const(byte)[] content; /// The contents octets.
    size_t offset; /// The tag's index in the encoding the read started from.
    size_t length; /// The encoded size: tag, length octets and contents.

    /// `DerValue.isConstructed()`.
    bool isConstructed() const pure nothrow @nogc
    {
        return (tag & 0x20) == 0x20;
    }

    /// `DerValue.data`: a stream over the contents.
    DerInput data() const pure nothrow @nogc
    {
        return DerInput(content, 0, offset + length - content.length);
    }
}

/// `DerInputStream` over a buffer, BER allowed: `new DerInputStream(byte[])` and `DerValue.data`.
struct DerInput
{
    const(byte)[] data; /// The bytes the stream reads.
    size_t pos; /// The read position in `data`.
    size_t base; /// `data[0]`'s index in the outermost encoding, for messages.

pure nothrow @nogc:

    /// `available()`: the unread bytes.
    size_t available() const
    {
        return data.length - pos;
    }

    /// `toByteArray()`: the unread bytes (a slice; callers copy).
    const(byte)[] rest() const return
    {
        return data[pos .. $];
    }

    /// `getDerValue()`: the next value, with the position moved past it.
    DerError next(out DerValue value)
    {
        const error = parse(data[pos .. $], base + pos, true, value, 0);
        if (error == DerError.none)
            pos += value.length;
        return error;
    }

    /// `getOctetString()`: the next value, which must be a primitive OCTET STRING.
    DerError octetString(out DerValue value)
    {
        if (const error = next(value))
            return error;
        return value.tag == tagOctetString ? DerError.none : DerError.notOctetStringInput;
    }
}

/// `new DerValue(encoding)`: the one value `encoding` holds, BER allowed, with nothing after it.
DerError readDer(const(byte)[] encoding, out DerValue value) pure nothrow @nogc
{
    return parse(encoding, 0, false, value, 0);
}

// DerValue(buf, offset, len, allowBER = true, allowMore).
private nothrow @nogc pure DerError parse(const(byte)[] buf, size_t offset, bool more, out DerValue value, int depth)
{
    if (buf.length < 2)
        return DerError.tooShort;
    const tag = buf[0];
    if ((tag & 0x1f) == 0x1f)
        return DerError.tagOver30;
    if (cast(ubyte) buf[1] == 0x80)
        return indefinite(buf, offset, more, value, depth);
    size_t pos;
    long length;
    if (const error = definiteLength(buf, pos, length))
        return error;
    if (cast(long) buf.length - length < cast(long) pos)
        return DerError.notEnoughContent;
    if (cast(long) buf.length - length > cast(long) pos && !more)
        return DerError.extraData;
    value = DerValue(tag, buf[pos .. pos + cast(size_t) length], offset, pos + cast(size_t) length);
    return DerError.none;
}

// The length octets after the tag: the contents' length, and `pos` at the contents.
private DerError definiteLength(scope const(byte)[] buf, out size_t pos, out long length) pure nothrow @nogc
{
    const lenByte = cast(ubyte) buf[1];
    pos = 2;
    if ((lenByte & 0x80) == 0)
    {
        length = lenByte;
        return DerError.none;
    }
    const count = lenByte & 0x7f;
    if (count > 4)
        return DerError.invalidLenByte;
    if (buf.length < 2 + count)
        return DerError.notEnoughLengthBytes;
    uint bits;
    foreach (i; 0 .. count)
        bits = (bits << 8) | cast(ubyte) buf[pos++];
    if (cast(int) bits < 0)
        return DerError.invalidLength;
    length = bits;
    return DerError.none;
}

// BER's indefinite length: the contents are the values up to the end-of-contents octets (00 00), read as Java's
// DerIndefLenConverter reads them, nested indefinite values included.
private nothrow @nogc pure DerError indefinite(const(byte)[] buf, size_t offset, bool more, out DerValue value,
        int depth)
{
    if ((buf[0] & 0x20) == 0)
        return DerError.indefinitePrimitive;
    if (depth > 64)
        return DerError.indefinite;
    size_t pos = 2;
    while (buf.length < pos + 2 || buf[pos] != 0 || buf[pos + 1] != 0)
    {
        DerValue inner;
        if (buf.length < pos + 2 || parse(buf[pos .. $], offset + pos, true, inner, depth + 1) != DerError.none)
            return DerError.indefinite;
        pos += inner.length;
    }
    if (buf.length > pos + 2 && !more)
        return DerError.extraData;
    value = DerValue(buf[0], buf[2 .. pos], offset, pos + 2);
    return DerError.none;
}

/// `DerValue.getOctetString()`: the contents of a primitive OCTET STRING, or the concatenated contents of a
/// constructed (BER) one. `nested` counts the enclosing constructed strings.
DerError octetString(ref const DerValue value, ref byte[] result, int nested = 0) pure nothrow
{
    enum maxNest = 30;
    if (++nested > maxNest)
        return DerError.nestedLimit;
    if (value.tag != tagOctetString && value.tag != (tagOctetString | 0x20))
        return DerError.notOctetString;
    if (!value.isConstructed())
    {
        result ~= value.content;
        return DerError.none;
    }
    auto input = value.data();
    while (input.available() > 0)
    {
        DerValue inner;
        if (const error = input.next(inner))
            return error;
        if (const error = octetString(inner, result, nested))
            return error;
    }
    return DerError.none;
}

/// `DerValue.getInteger()`: an INTEGER that fits Java's int.
DerError integer(ref const DerValue value, out int result) pure nothrow @nogc
{
    if (value.tag != tagInteger)
        return DerError.notInteger;
    const(byte)[] bytes = value.content;
    if (bytes.length == 0)
        return DerError.zeroLengthInteger;
    const negative = bytes[0] < 0;
    // Redundant sign octets (BER allows them) don't change the value.
    while (bytes.length > 1 && bytes[0] == (negative ? -1 : 0) && (bytes[1] < 0) == negative)
        bytes = bytes[1 .. $];
    if (bytes.length > 4)
        return negative ? DerError.integerBelow : DerError.integerAbove;
    int accumulated = negative ? -1 : 0;
    foreach (b; bytes)
        accumulated = (accumulated << 8) | cast(ubyte) b;
    result = accumulated;
    return DerError.none;
}

/// `DerValue.getOID()`: an OBJECT IDENTIFIER's contents, checked as `new ObjectIdentifier(byte[])` checks them.
DerError oid(ref const DerValue value, out const(byte)[] encoding) pure nothrow @nogc
{
    if (value.tag != tagObjectId)
        return DerError.notOid;
    const bytes = value.content;
    if (bytes.length > 4096)
        return DerError.oidTooLong;
    if (bytes.length == 0 || (bytes[$ - 1] & 0x80) != 0)
        return DerError.oidNotEnded;
    foreach (i, b; bytes)
        if (b == cast(byte) 0x80 && (i == 0 || (bytes[i - 1] & 0x80) == 0))
            return DerError.oidExtraOctet;
    encoding = bytes;
    return DerError.none;
}

/// `ObjectIdentifier.toString()` of checked contents: the dotted arcs, the first two joined as X.690 packs them.
string oidString(scope const(byte)[] encoding) pure nothrow
{
    char[] text;
    size_t from;
    foreach (i, b; encoding)
    {
        if (b & 0x80)
            continue;
        const section = encoding[from .. i + 1];
        if (section.length > 4)
        {
            // Too large for an int: decimal digits of the base-128 number, as Java's BigInteger prints them.
            auto digits = decimal(section);
            if (from == 0)
                text ~= "2." ~ subtract80(digits);
            else
                text ~= digits;
        }
        else
        {
            int arc;
            foreach (part; section)
                arc = (arc << 7) | (part & 0x7f);
            if (from == 0)
                text ~= arc < 80 ? number(arc / 40) ~ "." ~ number(arc % 40) : "2." ~ number(arc - 80);
            else
                text ~= number(arc);
        }
        from = i + 1;
        if (i + 1 < encoding.length)
            text ~= '.';
    }
    return text.idup;
}

// Java's decimal text of an int.
private string number(int value) pure nothrow
{
    char[11] buffer;
    size_t start = buffer.length;
    long magnitude = value < 0 ? -cast(long) value : value;
    do
    {
        buffer[--start] = cast(char)('0' + magnitude % 10);
        magnitude /= 10;
    }
    while (magnitude != 0);
    if (value < 0)
        buffer[--start] = '-';
    return buffer[start .. $].idup;
}

// The decimal digits of a base-128 big-endian number (high bits of each octet ignored).
private char[] decimal(scope const(byte)[] section) pure nothrow
{
    auto digits = new ubyte[section.length * 3 + 1]; // little-endian decimal digits
    size_t used = 1;
    foreach (part; section)
    {
        uint carry = part & 0x7f;
        foreach (ref digit; digits[0 .. used])
        {
            const value = digit * 128 + carry;
            digit = cast(ubyte)(value % 10);
            carry = value / 10;
        }
        while (carry != 0)
        {
            digits[used++] = cast(ubyte)(carry % 10);
            carry /= 10;
        }
    }
    while (used > 1 && digits[used - 1] == 0)
        used--;
    auto text = new char[used];
    foreach (i; 0 .. used)
        text[i] = cast(char)('0' + digits[used - 1 - i]);
    return text;
}

// A decimal number of more than four base-128 octets minus 80 (never below zero).
private char[] subtract80(char[] digits) pure nothrow
{
    int borrow = 80;
    foreach_reverse (ref c; digits)
    {
        int value = c - '0' - borrow % 10;
        borrow /= 10;
        if (value < 0)
        {
            value += 10;
            borrow++;
        }
        c = cast(char)('0' + value);
        if (borrow == 0)
            break;
    }
    size_t start;
    while (start + 1 < digits.length && digits[start] == '0')
        start++;
    return digits[start .. $];
}

// DerValue's message of each error; a few get the tag, offset or length appended by throwDer.
private immutable string[DerError.max + 1] messages = [
    null, "Too short", "Tag number over 30 at ", "Indefinite length encoding not supported",
    "Indefinite length encoding not supported with non-constructed data", "Invalid lenByte",
    "Not enough length bytes", "Invalid length bytes", "not enough content", "extra data at the end",
    "DerValue.getOctetString, not an Octet String: ", "DER input not an octet string",
    "Nested OctetString limit reached (30).", "DerValue.getBigIntegerInternal, not expected ",
    "Invalid encoding: zero length Int value", "Integer below minimum valid value",
    "Integer exceeds maximum valid value", "DerValue.getOID, not an OID ",
    "ObjectIdentifier encoded length exceeds restriction in ObjectIdentifier.MAXIMUM_OID_SIZE: ",
    "ObjectIdentifier() -- Invalid DER encoding, not ended",
    "ObjectIdentifier() -- Invalid DER encoding, useless extra octet detected",
];

/// Throw Java's exception for a failed read: `EOFException` for missing content, else `IOException`. `value` names
/// the tag in the tag messages, `offset` where a read started.
noreturn throwDer(DerError error, ref const DerValue value, size_t offset = 0)
in (error != DerError.none)
{
    string message = messages[error];
    switch (error)
    {
    case DerError.tagOver30:
        message ~= number(cast(int) offset) ~ " is not supported";
        break;
    case DerError.notOctetString, DerError.notInteger, DerError.notOid:
        message ~= number(value.tag);
        break;
    case DerError.oidTooLong:
        message ~= number(cast(int) value.content.length) ~ " (MAXIMUM_OID_SIZE = 4096)";
        break;
    default:
        break;
    }
    if (error == DerError.notEnoughContent)
        throw new EOFException(message);
    throw new IOException(message);
}

/// A checked OBJECT IDENTIFIER: `sun.security.util.ObjectIdentifier`.
struct ObjectId
{
    const(byte)[] encoding; /// The contents octets, checked by `oid`.
}

/// `new DerValue(encoding)`, throwing Java's exception: the binding of `DerValue#<init>(byte[])`. A null slice reads
/// as an empty one ("Too short"); callers check Java's null first (R8).
DerValue derValueOf(const(byte)[] encoding)
{
    DerValue value;
    if (const error = readDer(encoding, value))
        throwDer(error, value);
    return value;
}

/// `new DerInputStream(data)`: the binding of `DerInputStream#<init>(byte[])`.
DerInput derInputOf(const(byte)[] data) pure nothrow @nogc
{
    return DerInput(data, 0, 0);
}

/// `DerInputStream.getDerValue()`, throwing Java's exception.
DerValue nextDerValue(ref DerInput input)
{
    const at = input.base + input.pos;
    DerValue value;
    if (const error = input.next(value))
        throwDer(error, value, at);
    return value;
}

/// `DerInputStream.available()`.
int derAvailable(ref const DerInput input) pure nothrow @nogc
{
    return cast(int) input.available();
}

/// `DerInputStream.toByteArray()`: a copy of the unread bytes.
byte[] derRest(ref const DerInput input) pure nothrow
{
    return input.rest().dup;
}

/// `DerInputStream.getOctetString()`, throwing Java's exception.
byte[] derInputOctetString(ref DerInput input)
{
    const at = input.base + input.pos;
    DerValue value;
    if (const error = input.octetString(value))
        throwDer(error, value, at);
    return derOctetString(value);
}

/// `DerValue.getOctetString()`, throwing Java's exception.
byte[] derOctetString(const DerValue value)
{
    byte[] result;
    if (const error = octetString(value, result))
        throwDer(error, value);
    return result;
}

/// `DerValue.getInteger()`, throwing Java's exception.
int derInt(const DerValue value)
{
    int result;
    if (const error = integer(value, result))
        throwDer(error, value);
    return result;
}

/// `DerValue.getOID()`, throwing Java's exception.
ObjectId derOid(const DerValue value)
{
    const(byte)[] encoding;
    if (const error = oid(value, encoding))
        throwDer(error, value);
    return ObjectId(encoding);
}

/// `ObjectIdentifier.toString()`.
string oidToString(ObjectId id) pure nothrow
{
    return oidString(id.encoding);
}

/// `DerOutputStream.write(tag, content)`: a value with `DerOutputStream.putLength`'s length octets.
byte[] derValue(byte tag, scope const(byte)[] content) pure nothrow
{
    const size = content.length;
    const lengthOctets = size < 128 ? 0 : size < 1 << 8 ? 1 : size < 1 << 16 ? 2 : size < 1 << 24 ? 3 : 4;
    auto result = new byte[2 + lengthOctets + size];
    result[0] = tag;
    if (lengthOctets == 0)
        result[1] = cast(byte) size;
    else
    {
        result[1] = cast(byte)(0x80 | lengthOctets);
        foreach (i; 0 .. lengthOctets)
            result[2 + i] = cast(byte)(size >> (8 * (lengthOctets - 1 - i)));
    }
    result[2 + lengthOctets .. $] = content[];
    return result;
}

/// `DerOutputStream.putInteger(int)`: the shortest two's complement contents.
byte[] derInteger(int value) pure nothrow
{
    byte[4] bytes = [
        cast(byte)(value >> 24), cast(byte)(value >> 16), cast(byte)(value >> 8), cast(byte) value
    ];
    size_t start;
    while (start < 3 && (bytes[start] == 0 || bytes[start] == -1) && (bytes[start + 1] < 0) == (bytes[start] == -1))
        start++;
    return derValue(tagInteger, bytes[start .. $]);
}

@("der: values, octet strings, integers and object identifiers as DerValue reads them")
unittest
{
    DerValue value;
    assert(readDer([4, 2, 1, 2], value) == DerError.none && value.tag == 4 && value.content == [
        1, 2
    ]);
    assert(readDer([4], value) == DerError.tooShort);
    assert(readDer([0x1f, 0], value) == DerError.tagOver30);
    assert(readDer([4, 3, 1, 2], value) == DerError.notEnoughContent);
    assert(readDer([4, 1, 1, 2], value) == DerError.extraData);
    assert(readDer([4, cast(byte) 0x85, 0, 0, 0, 0, 1], value) == DerError.invalidLenByte);
    assert(readDer([4, cast(byte) 0x82, 0], value) == DerError.notEnoughLengthBytes);
    assert(readDer([4, cast(byte) 0x84, cast(byte) 0x80, 0, 0, 0], value) == DerError.invalidLength);
    assert(readDer([4, cast(byte) 0x80, 0, 0], value) == DerError.indefinitePrimitive);
    assert(readDer([0x30, cast(byte) 0x80, 0, 0], value) == DerError.none && value.content.length == 0);
    assert(readDer([0x30, cast(byte) 0x80, 0x30, cast(byte) 0x80, 6, 1, 0x2a, 0, 0, 0, 0], value) == DerError.none
            && value.length == 11 && value.content.length == 7);
    assert(readDer([0x30, cast(byte) 0x80, 6, 1, 0x2a], value) == DerError.indefinite);
    assert(readDer([0x30, cast(byte) 0x80, 0, 0, 5], value) == DerError.extraData);
    // BER: a redundant long-form length.
    assert(readDer([4, cast(byte) 0x81, 1, 9], value) == DerError.none && value.content == [9]);
}

@("der: OCTET STRING and INTEGER contents as DerValue reads them")
unittest
{
    DerValue value;
    byte[] bytes;
    assert(readDer([0x24, 6, 4, 1, 1, 4, 1, 2], value) == DerError.none);
    assert(octetString(value, bytes) == DerError.none && bytes == [1, 2]);
    assert(readDer([5, 0], value) == DerError.none && octetString(value, bytes) == DerError.notOctetString);

    int number;
    assert(readDer([2, 1, cast(byte) 0x80], value) == DerError.none && integer(value,
            number) == DerError.none && number == -128);
    assert(readDer([2, 5, 0, 0x7f, -1, -1, -1], value) == DerError.none && integer(value,
            number) == DerError.none && number == int.max);
    assert(readDer([2, 5, 0, cast(byte) 0x80, 0, 0, 0], value) == DerError.none && integer(value,
            number) == DerError.integerAbove);
    assert(readDer([2, 5, -1, 0x7f, -1, -1, -1], value) == DerError.none && integer(value,
            number) == DerError.integerBelow);
    assert(readDer([2, 0], value) == DerError.none && integer(value, number) == DerError.zeroLengthInteger);
}

@("der: object identifiers, checked and printed as ObjectIdentifier does")
unittest
{
    DerValue value;
    const(byte)[] encoding;
    assert(readDer([6, 8, 0x2b, 6, 1, 5, 5, 7, 2, 1], value) == DerError.none);
    assert(oid(value, encoding) == DerError.none && oidString(encoding) == "1.3.6.1.5.5.7.2.1");
    assert(readDer([6, 1, cast(byte) 0x81], value) == DerError.none && oid(value, encoding) == DerError.oidNotEnded);
    assert(readDer([6, 2, 0x2b, cast(byte) 0x80], value) == DerError.none && oid(value, encoding) == DerError
            .oidNotEnded);
    assert(readDer([6, 2, cast(byte) 0x80, 1], value) == DerError.none && oid(value, encoding) == DerError
            .oidExtraOctet);
    // Large arcs, as Temurin's ObjectIdentifier prints them.
    assert(oidString([cast(byte) 0x81, cast(byte) 0x80, 0x00]) == "2.16304");
    assert(oidString([cast(byte) 0x8f, -1, -1, -1, 0x7f, 1]) == "2.4294967215.1");
    assert(oidString([0x2a, cast(byte) 0x9f, -1, -1, -1, 0x7f]) == "1.2.8589934591");
    assert(oidString([cast(byte) 0x81, cast(byte) 0x80, cast(byte) 0x80, cast(byte) 0x80, 0x50]) == "2.268435456");
    assert(oidString([0x7f]) == "2.47" && oidString([0x27]) == "0.39");
}

@("der: DerOutputStream's values and integers")
unittest
{
    assert(derValue(tagOctetString, [1, 2]) == [4, 2, 1, 2]);
    assert(derValue(tagSequence, new byte[200])[0 .. 3] == [0x30, cast(byte) 0x81, cast(byte) 200]);
    assert(derValue(tagSequence, new byte[300])[0 .. 4] == [0x30, cast(byte) 0x82, 1, 44]);
    assert(derInteger(12) == [2, 1, 12] && derInteger(128) == [2, 2, 0, cast(byte) 0x80]);
    assert(derInteger(-1) == [2, 1, -1] && derInteger(-129) == [2, 2, -1, 0x7f] && derInteger(0) == [
        2, 1, 0
    ]);
    assert(derInteger(int.min) == [2, 4, cast(byte) 0x80, 0, 0, 0]);
}

@("der: the throwing forms the engine bindings name, with Java's exceptions")
unittest
{
    import std.exception : collectException;

    DerValue value;
    const(byte)[] encoding;
    assert(readDer([cast(byte) 0x85, 0], value) == DerError.none);
    assert(collectException!IOException(throwDer(oid(value, encoding), value))
            .msg == "DerValue.getOID, not an OID -123");
    assert(typeid(collectException(throwDer(DerError.notEnoughContent, value))) is typeid(EOFException));

    auto stream = derInputOf([0x30, 3, 6, 1, 0x2a, 4, 1, 9]);
    auto sequence = nextDerValue(stream);
    auto items = sequence.data();
    assert(oidToString(derOid(nextDerValue(items))) == "1.2" && derAvailable(items) == 0);
    assert(derRest(stream) == [4, 1, 9] && derInputOctetString(stream) == [9] && derAvailable(stream) == 0);
    assert(derInt(derValueOf([2, 1, 5])) == 5 && derOctetString(derValueOf([4, 1, 3])) == [3]);
    assert(collectException!IOException(derValueOf(null)).msg == "Too short");
    assert(collectException!IOException(nextDerValue(stream)).msg == "Too short");
    assert(collectException!IOException(derInt(derValueOf([4, 0])))
            .msg == "DerValue.getBigIntegerInternal, not expected 4");

    int number;
    auto input = DerInput([4, 1, 7, 2, 1, 16], 0, 0);
    assert(input.octetString(value) == DerError.none && value.content == [7] && input.available() == 3);
    assert(input.next(value) == DerError.none && integer(value, number) == DerError.none && number == 16);
    assert(input.available() == 0 && input.next(value) == DerError.tooShort);
}

/// `new HexDumpEncoder().encodeBuffer(bytes)`.
string hexDumpBuffer(scope const(byte)[] bytes) pure nothrow
{
    return dump(bytes, true);
}

/// `new HexDumpEncoder().encode(bytes)`.
string hexDump(scope const(byte)[] bytes) pure nothrow
{
    return dump(bytes, false);
}

private string dump(scope const(byte)[] bytes, bool buffer) pure nothrow
{
    enum separator = System.lineSeparator();
    // A full line is 4 + 2 + 16 * 3 + 2 + 1 + 16 characters and the separator.
    auto text = new char[(bytes.length / 16 + 1) * (73 + separator.length)];
    size_t length;
    void put(char c) pure nothrow @nogc
    {
        text[length++] = c;
    }

    void hex(ubyte value) pure nothrow @nogc
    {
        enum digits = "0123456789ABCDEF";
        put(digits[value >> 4]);
        put(digits[value & 0xf]);
    }

    for (size_t offset = 0; offset < bytes.length; offset += 16)
    {
        const line = bytes[offset .. offset + 16 > bytes.length ? bytes.length : offset + 16];
        hex(cast(ubyte)(offset >> 8));
        hex(cast(ubyte) offset);
        put(':');
        put(' ');
        foreach (i, value; line)
        {
            hex(cast(ubyte) value);
            put(' ');
            if (i == 7)
            {
                put(' ');
                put(' ');
            }
        }
        if (!buffer && line.length < 16)
            break; // encode: the last partial line has no suffix
        foreach (i; line.length .. 16)
        {
            put(' ');
            put(' ');
            put(' ');
            if (i == 7)
            {
                put(' ');
                put(' ');
            }
        }
        put(' ');
        foreach (value; line)
            put(value < ' ' || value > 'z' ? '.' : cast(char) value);
        foreach (c; separator)
            put(c);
    }
    return text[0 .. length].idup;
}

@("hexdump: HexDumpEncoder's lines, as Temurin 21.0.13 prints them")
unittest
{
    byte[16] iv;
    foreach (i, ref value; iv)
        value = cast(byte)(i * 17);
    assert(hexDumpBuffer(iv) == "0000: 00 11 22 33 44 55 66 77   88 99 AA BB CC DD EE FF  ..\"3DUfw........\n");
    byte[12] zeros;
    assert(hexDumpBuffer(zeros) == "0000: 00 00 00 00 00 00 00 00   00 00 00 00              ............\n");
    assert(hexDump(zeros) == "0000: 00 00 00 00 00 00 00 00   00 00 00 00 ");
    assert(hexDumpBuffer(null) == "" && hexDump(null) == "");
    byte[17] seventeen = 'z';
    seventeen[16] = '{';
    enum full = "0000: 7A 7A 7A 7A 7A 7A 7A 7A   7A 7A 7A 7A 7A 7A 7A 7A  zzzzzzzzzzzzzzzz\n";
    assert(hexDumpBuffer(seventeen) == full ~ "0010: 7B                                                 .\n");
    assert(hexDump(seventeen) == full ~ "0010: 7B ");
    // The offset keeps four digits: line 4,097 of a 70,000-byte dump starts at 0x10010.
    auto big = new byte[70_000];
    auto text = hexDumpBuffer(big);
    assert(text[4097 * 74 .. 4097 * 74 + 6] == "0010: ");
}
