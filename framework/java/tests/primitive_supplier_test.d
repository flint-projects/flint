module flint.java.primitive_supplier_test;

import flint.java.util.function_ : FacadeDoubleSupplier = DoubleSupplier,
    FacadeIntSupplier = IntSupplier, FacadeLongSupplier = LongSupplier;
import flint.java.util.function_.doublesupplier : DoubleSupplier;
import flint.java.util.function_.intsupplier : IntSupplier;
import flint.java.util.function_.longsupplier : LongSupplier;

@safe:

unittest
{
    static assert(is(FacadeDoubleSupplier == DoubleSupplier));
    static assert(is(FacadeIntSupplier == IntSupplier));
    static assert(is(FacadeLongSupplier == LongSupplier));

    double fraction = 0.25;
    auto doubles = DoubleSupplier.of(() => fraction);
    auto readDouble = doubles.asDelegate();
    assert(readDouble() == 0.25);
    fraction = 0.5;
    assert(doubles.getAsDouble() == 0.5 && readDouble() == 0.5);

    int integer = int.min;
    auto ints = IntSupplier.of(() => integer);
    auto readInt = ints.asDelegate();
    assert(readInt() == int.min);
    integer = -7;
    assert(ints.getAsInt() == -7 && readInt() == -7);

    long wide = (1L << 40) + 13;
    auto longs = LongSupplier.of(() => wide);
    auto readLong = longs.asDelegate();
    assert(readLong() == (1L << 40) + 13);
    wide = long.min;
    assert(longs.getAsLong() == long.min && readLong() == long.min);
}
