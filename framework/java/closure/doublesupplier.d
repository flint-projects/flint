module app;

import flint.java.util.function_.doublesupplier : DoubleSupplier;

@safe:

int main(string[] args)
{
    const value = cast(double) args.length;
    auto supplier = DoubleSupplier.of(() => value);
    auto operation = supplier.asDelegate();
    return (cast(int) operation()) & 127;
}
