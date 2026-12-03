module app;

import flint.java.io.datainput : DataInput;

@safe:

private final class Probe : DataInput
{
    int next;

    void readFully(scope ubyte[] b)
    {
        b[] = 1;
    }

    void readFully(scope ubyte[] b, int off, int len)
    {
        b[off .. off + len] = 1;
    }

    int skipBytes(int n)
    {
        return n;
    }

    bool readBoolean()
    {
        return next++ > 0;
    }

    byte readByte()
    {
        return cast(byte) next++;
    }

    int readUnsignedByte()
    {
        return next++ & 0xff;
    }

    short readShort()
    {
        return cast(short) next++;
    }

    int readUnsignedShort()
    {
        return next++ & 0xffff;
    }

    wchar readChar()
    {
        return cast(wchar) next++;
    }

    int readInt()
    {
        return next++;
    }

    long readLong()
    {
        return next++;
    }

    float readFloat()
    {
        return next++;
    }

    double readDouble()
    {
        return next++;
    }

    string readUTF()
    {
        return null;
    }
}

int main(string[] args)
{
    DataInput input = new Probe;
    return (input.readInt() + cast(int) args.length) & 127;
}
