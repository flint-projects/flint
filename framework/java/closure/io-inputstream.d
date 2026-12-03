module app;

import flint.java.io.inputstream : InputStream;

@safe:

private final class Source : InputStream
{
    int left;

    this(int left)
    {
        this.left = left;
    }

    override int read()
    {
        return left-- > 0 ? left & 0xff : -1;
    }
}

int main(string[] args)
{
    ubyte[4] buffer;
    InputStream input = new Source(cast(int) args.length + 2);
    return input.read(buffer[]) & 127;
}
