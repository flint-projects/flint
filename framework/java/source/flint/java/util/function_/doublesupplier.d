module flint.java.util.function_.doublesupplier;

@safe:

/// Java's `DoubleSupplier` contract (R9).
interface DoubleSupplier
{
    /// Evaluate the supplier.
    double getAsDouble();

    /// Call the supplier through a D delegate.
    final double delegate() @safe asDelegate()
    {
        return &getAsDouble;
    }

    /// R9 adapter. The caller instantiates the factory and owns its runtime type data.
    static DoubleSupplier of()(double delegate() @safe callback)
    {
        return new DelegateSupplier!()(callback);
    }
}

private final class DelegateSupplier() : DoubleSupplier
{
    private double delegate() @safe callback;

    this(double delegate() @safe callback) pure nothrow @nogc
    {
        this.callback = callback;
    }

    double getAsDouble()
    {
        return callback();
    }
}
