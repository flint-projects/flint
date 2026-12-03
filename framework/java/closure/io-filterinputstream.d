module app;

import flint.java.io.filterinputstream : FilterInputStream;

@safe:

// The probe imports only its leaf: the base types come from the class itself.
static if (is(FilterInputStream Parents1 == super))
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

private final class Filter : FilterInputStream
{
    this(InputStream input)
    {
        super(input);
    }
}

int main(string[] args)
{
    return new Filter(new Source(cast(int) args.length)).read() & 127;
}
