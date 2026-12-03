module app;

import flint.java.io.dataoutput : DataOutput;

@safe:

private final class Probe : DataOutput
{
    int total;

    void write(int b)
    {
        total += b;
    }

    void write(scope const(ubyte)[] b)
    {
        total += cast(int) b.length;
    }

    void write(scope const(ubyte)[] b, int off, int len)
    {
        total += cast(int) b[off .. off + len].length;
    }

    void writeBoolean(bool v)
    {
        total += v;
    }

    void writeByte(int v)
    {
        total += v;
    }

    void writeShort(int v)
    {
        total += v;
    }

    void writeChar(int v)
    {
        total += v;
    }

    void writeInt(int v)
    {
        total += v;
    }

    void writeLong(long v)
    {
        total += cast(int) v;
    }

    void writeFloat(float v)
    {
        total += cast(int) v;
    }

    void writeDouble(double v)
    {
        total += cast(int) v;
    }

    void writeBytes(scope const(char)[] s)
    {
        total += cast(int) s.length;
    }

    void writeChars(scope const(char)[] s)
    {
        total += cast(int) s.length;
    }

    void writeUTF(scope const(char)[] s)
    {
        total += cast(int) s.length;
    }
}

int main(string[] args)
{
    auto probe = new Probe;
    DataOutput output = probe;
    output.writeInt(cast(int) args.length);
    return probe.total & 127;
}
