module app;

import flint.java.lang.comparable : Comparable;

@safe:

private final class Probe : Comparable!Probe
{
    int value;

    this(int value)
    {
        this.value = value;
    }

    int compareTo(Probe other)
    {
        return value - other.value;
    }
}

int main(string[] args)
{
    Comparable!Probe left = new Probe(cast(int) args.length);
    return left.compareTo(new Probe(1)) & 127;
}
