// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// Java's integer division and remainder (JLS 15.17.2-3) for porter-translated bodies (rulebook B20): a zero
/// divisor throws `ArithmeticException("/ by zero")`, and `MIN_VALUE / -1` wraps to `MIN_VALUE`, where D traps on
/// both.
module flint.java.internal.division;

import flint.java.lang.arithmeticexception : ArithmeticException;

@safe:

/// `a / b` on int.
int idiv(int a, int b) pure
{
    if (b == 0)
        divideByZero();
    return b == -1 ? -a : a / b;
}

/// `a % b` on int.
int irem(int a, int b) pure
{
    if (b == 0)
        divideByZero();
    return b == -1 ? 0 : a % b;
}

/// `a / b` on long.
long ldiv(long a, long b) pure
{
    if (b == 0)
        divideByZero();
    return b == -1 ? -a : a / b;
}

/// `a % b` on long.
long lrem(long a, long b) pure
{
    if (b == 0)
        divideByZero();
    return b == -1 ? 0 : a % b;
}

pragma(inline, false) private noreturn divideByZero() pure
{
    throw new ArithmeticException("/ by zero");
}

///
unittest
{
    import std.exception : collectException;

    assert(idiv(7, -2) == -3 && irem(7, -2) == 1 && irem(-7, 2) == -1);
    assert(idiv(int.min, -1) == int.min && irem(int.min, -1) == 0);
    assert(ldiv(long.min, -1) == long.min && lrem(long.min, -1) == 0);
    auto thrown = collectException(idiv(1, 0));
    assert(thrown !is null && typeid(thrown) is typeid(ArithmeticException) && thrown.msg == "/ by zero");
    assert(typeid(collectException(lrem(1, 0))) is typeid(ArithmeticException));
}
