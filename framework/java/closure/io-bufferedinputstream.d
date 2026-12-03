module app;

import flint.java.io.bufferedinputstream : BufferedInputStream;

@safe:

// The probe imports only its leaf: the base types come from the class itself.
static if (is(BufferedInputStream Parents1 == super))
    alias FilterInputStream = Parents1[0];
static if (is(FilterInputStream Parents2 == super))
    alias InputStream = Parents2[0];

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
    auto input = new BufferedInputStream(new Source(cast(int) args.length + 4));
    return input.read() & 127;
}
