/// Java SE 21 `java.io.DataOutput`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : DataOutput` keeps working.
module flint.java.io.dataoutput;

import flint.engine.aot.name : CanonicalName;

@safe:

/// Java's `DataOutput`: a portable sink of primitive Java values.
@CanonicalName("flint.java.io.DataOutput")
interface DataOutput
{
    /// Write one byte (the low 8 bits of `b`).
    void write(int b);

    /// Write every byte of `b`.
    void write(scope const(ubyte)[] b);

    /// Write `len` bytes of `b` from `off`.
    void write(scope const(ubyte)[] b, int off, int len);

    /// Write a boolean as one byte.
    void writeBoolean(bool v);

    /// Write a byte as one byte.
    void writeByte(int v);

    /// Write a short as two bytes, high byte first.
    void writeShort(int v);

    /// Write a char as two bytes, high byte first.
    void writeChar(int v);

    /// Write an int as four bytes, high byte first.
    void writeInt(int v);

    /// Write a long as eight bytes, high byte first.
    void writeLong(long v);

    /// Write a float as four bytes, high byte first.
    void writeFloat(float v);

    /// Write a double as eight bytes, high byte first.
    void writeDouble(double v);

    /// Write each UTF-16 code unit's low eight bits.
    void writeBytes(scope const(char)[] s);

    /// Write each UTF-16 code unit as two bytes, high byte first.
    void writeChars(scope const(char)[] s);

    /// Write `s` in modified UTF-8 with a two-byte length prefix.
    void writeUTF(scope const(char)[] s);
}
