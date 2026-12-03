module app;

import flint.java.lang.objectmethods : equals, hashCode, javaHashCode;

@safe:

int main(string[] args)
{
    Object first = new Object;
    Object second = args.length > 1 ? new Object : first;
    const text = args.length > 1 ? args[1] : "x";
    return (first.equals(second) ? 1 : 2) + (first.hashCode() & 3) + (javaHashCode(text) & 3);
}
