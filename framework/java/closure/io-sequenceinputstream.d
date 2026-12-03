module app;

import flint.java.io.sequenceinputstream : SequenceInputStream;

@safe:

// The probe imports only its leaf: the base types come from the class itself.
static if (is(SequenceInputStream Parents1 == super))
    alias InputStream = Parents1[0];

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
    auto input = new SequenceInputStream(new Source(1), new Source(cast(int) args.length));
    return input.read() & 127;
}
