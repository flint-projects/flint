/++
`sun.util.calendar.CalendarUtils`'s arithmetic, which the compiled `java.util` and `java.sql` calendars call (ADR-038
engines; engine bindings `sun.util.calendar.CalendarUtils#floorDivide(int,int)` and its siblings): floor division and
modulus as the JDK spells them, and the Gregorian and Julian leap-year rules.

Each function is Java's to the bit, including `int` and `long` wrap-around, and `pure nothrow @nogc`. The D names
carry a `calendar` prefix, so no compiled class's own member of the Java name hides them. Every JDK caller
divides by a nonzero constant (7, 12, 28, 367, 1461, 36524, 146097, a day in milliseconds); a zero divisor is outside
the contract, as it is for D's own `/`.
+/
module flint.engine.aot.calendar;

@safe:

/// `CalendarUtils.isGregorianLeapYear(year)`: divisible by 4, and not by 100 unless by 400.
bool isGregorianLeapYear(int gregorianYear) pure nothrow @nogc
{
    return gregorianYear % 4 == 0 && (gregorianYear % 100 != 0 || gregorianYear % 400 == 0);
}

/// `CalendarUtils.isJulianLeapYear(year)`: divisible by 4 (the year normalized, so 1 BCE is 0).
bool isJulianLeapYear(int normalizedJulianYear) pure nothrow @nogc
{
    return normalizedJulianYear % 4 == 0;
}

/// `CalendarUtils.floorDivide(long, long)`: the quotient rounded toward negative infinity for a positive `d`.
long calendarFloorDivideLong(long n, long d) pure nothrow @nogc
in (d != 0, "CalendarUtils divides by a nonzero constant")
{
    return n >= 0 ? n / d : (n + 1) / d - 1;
}

/// `CalendarUtils.floorDivide(int, int)`.
int calendarFloorDivide(int n, int d) pure nothrow @nogc
in (d != 0, "CalendarUtils divides by a nonzero constant")
{
    return n >= 0 ? n / d : (n + 1) / d - 1;
}

/// `CalendarUtils.floorDivide(int, int, int[] r)`: the floor quotient, with the remainder in `r[0]`.
int calendarFloorDivideRemainder(int n, int d, scope int[] r) pure nothrow @nogc
in (d != 0, "CalendarUtils divides by a nonzero constant")
{
    if (n >= 0)
    {
        r[0] = n % d;
        return n / d;
    }
    const q = (n + 1) / d - 1;
    r[0] = n - q * d;
    return q;
}

/// `CalendarUtils.mod(long, long)`: `x - y * floorDivide(x, y)`.
long calendarModLong(long x, long y) pure nothrow @nogc
{
    return x - y * calendarFloorDivideLong(x, y);
}

/// `CalendarUtils.mod(int, int)`.
int calendarMod(int x, int y) pure nothrow @nogc
{
    return x - y * calendarFloorDivide(x, y);
}

/// `CalendarUtils.amod(int, int)`: `mod`, with `y` in place of 0 (1-based: months 1 to 12).
int calendarAmod(int x, int y) pure nothrow @nogc
{
    const z = calendarMod(x, y);
    return z == 0 ? y : z;
}

/// `CalendarUtils.amod(long, long)`.
long calendarAmodLong(long x, long y) pure nothrow @nogc
{
    const z = calendarModLong(x, y);
    return z == 0 ? y : z;
}

unittest
{
    // Temurin 21's CalendarUtils on the boundaries the calendars use.
    assert(isGregorianLeapYear(2000) && isGregorianLeapYear(2024) && !isGregorianLeapYear(1900));
    assert(!isGregorianLeapYear(2023) && isGregorianLeapYear(0) && isGregorianLeapYear(-4) && !isGregorianLeapYear(-100));
    assert(isJulianLeapYear(1900) && isJulianLeapYear(-4) && !isJulianLeapYear(-1));
    assert(calendarFloorDivide(7, 7) == 1 && calendarFloorDivide(6, 7) == 0 && calendarFloorDivide(0, 7) == 0);
    assert(calendarFloorDivide(-1, 7) == -1 && calendarFloorDivide(-7, 7) == -1 && calendarFloorDivide(-8, 7) == -2);
    assert(calendarFloorDivideLong(-1, 86_400_000L) == -1 && calendarFloorDivideLong(long.max, 146_097L) == long.max / 146_097L);
    assert(calendarFloorDivideLong(long.min, 7) == (long.min + 1) / 7 - 1);
    assert(calendarMod(-1, 12) == 11 && calendarMod(13, 12) == 1 && calendarMod(-12, 12) == 0 && calendarModLong(-1, 7) == 6);
    assert(calendarAmod(12, 12) == 12 && calendarAmod(0, 12) == 12 && calendarAmod(-1, 12) == 11 && calendarAmodLong(14, 7) == 7);
}

unittest
{
    // The remainder form writes r[0] for both signs, and only r[0].
    int[2] r = [99, 99];
    assert(calendarFloorDivideRemainder(25, 12, r[]) == 2 && r[0] == 1 && r[1] == 99);
    assert(calendarFloorDivideRemainder(-1, 12, r[]) == -1 && r[0] == 11);
    assert(calendarFloorDivideRemainder(-24, 12, r[]) == -2 && r[0] == 0);
    assert(calendarFloorDivideRemainder(int.min, 12, r[]) == (int.min + 1) / 12 - 1 && r[0] == 4);
}

unittest
{
    // Java's int arithmetic wraps; so does D's: mod near the range ends matches Temurin's.
    assert(calendarMod(int.min, 7) == 5);
    assert(calendarMod(int.max, 7) == 1);
    assert(calendarModLong(long.min, 146_097L) == long.min - 146_097L * ((long.min + 1) / 146_097L - 1));
}
