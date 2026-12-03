/// Java SE 21 `java.io.DataInput`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : DataInput` keeps working.
module flint.java.io.datainput;

import flint.engine.aot.name : CanonicalName;

@safe:

/// Java's `DataInput`: a portable source of primitive Java values.
@CanonicalName("flint.java.io.DataInput")
interface DataInput
{
    /// Read `b.length` bytes or fail at the end of the stream.
    void readFully(scope ubyte[] b);

    /// Read `len` bytes from `off` or fail at the end of the stream.
    void readFully(scope ubyte[] b, int off, int len);

    /// Skip `n` bytes, returning the count actually skipped.
    int skipBytes(int n);

    /// Read a boolean.
    bool readBoolean();

    /// Read a signed byte.
    byte readByte();

    /// Read an unsigned byte as 0..255.
    int readUnsignedByte();

    /// Read a signed short.
    short readShort();

    /// Read an unsigned short as 0..65535.
    int readUnsignedShort();

    /// Read a UTF-16 code unit.
    wchar readChar();

    /// Read an int.
    int readInt();

    /// Read a long.
    long readLong();

    /// Read a float.
    float readFloat();

    /// Read a double.
    double readDouble();

    /// Read modified UTF-8 with a two-byte length prefix.
    string readUTF();
}
