/** constantInstance for a class whose constructor isn't visible to engine-aot (Java's package-private constructors). */
module flint.engine.aot.constant_instance_test;

import flint.engine.aot.sys.constant : constantInstance;

@safe:

private final class Address
{
    immutable string host;
    immutable ubyte[4] octets;

    private this(string host, ubyte[4] octets) pure nothrow
    {
        this.host = host;
        this.octets = octets;
    }

    // The factory keeps the constructor private, as Java's package-private Inet4Address(String, int) is.
    private static Address loopback() pure nothrow
    {
        return new Address("localhost", [127, 0, 0, 1]);
    }

    static Address loopbackAddress() nothrow @nogc
    {
        return constantInstance!loopback();
    }
}

@("constantInstance reaches a private constructor through a private factory")
unittest
{
    const first = Address.loopbackAddress();
    assert(first is Address.loopbackAddress());
    assert(first.host == "localhost" && first.octets == [127, 0, 0, 1]);
}
