module app;

import flint.java.text.collationkey : CollationKey;

@safe:

// A key comparing its source's length.
private final class LengthKey : CollationKey
{
    this(string source) pure nothrow @nogc
    {
        super(source);
    }

    override int compareTo(CollationKey target)
    {
        return cast(int) getSourceString().length - cast(int) target.getSourceString().length;
    }

    override byte[] toByteArray() const pure nothrow
    {
        return [cast(byte) getSourceString().length];
    }

    override bool equals(Object target)
    {
        auto other = cast(LengthKey) target;
        return other !is null && other.getSourceString().length == getSourceString().length;
    }

    override int hashCode()
    {
        return cast(int) getSourceString().length;
    }
}

int main(string[] args)
{
    auto a = new LengthKey(args.length > 1 ? args[1] : "a");
    auto b = new LengthKey(args.length > 2 ? args[2] : "bb");
    return (a.compareTo(b) + a.toByteArray().length + (a == b)) & 127;
}
