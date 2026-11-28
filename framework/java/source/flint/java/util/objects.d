/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.objects;

import flint.java.lang : NullPointerException, javaEquals, javaHashCode, valueOf;

@safe:

// ---------------------------------------------------------------------------------------------------------------
// Objects

/// Java's `Objects`: null-safe helpers.
struct Objects
{
    /// Whether `a` and `b` are both null or equal.
    static bool equals(A, B)(A a, B b)
    {
        static if ((is(A == class) || is(A == interface)) && (is(B == class) || is(B == interface)))
            return javaEquals(cast(Object) a, cast(Object) b);
        else
            return a == b;
    }

    /// `hashCode()` of `o`, or 0 for null.
    static int hashCode(T)(T o)
    {
        return javaHashCode(o);
    }

    /// Java's `Objects.hash(values...)`: `31 * h + hashCode(v)` over the values, starting from 1.
    static int hash(Args...)(Args values)
    {
        int h = 1;
        foreach (v; values)
            h = 31 * h + javaHashCode(v);
        return h;
    }

    /// `o`; throws `NullPointerException` with `message` when it is null.
    static T requireNonNull(T)(T o, string message = null)
    {
        if (isNull(o))
            throw new NullPointerException(message);
        return o;
    }

    /// `o`, or `defaultObject` when `o` is null.
    static T requireNonNullElse(T)(T o, T defaultObject)
    {
        return isNull(o) ? requireNonNull(defaultObject, "defaultObj") : o;
    }

    /// Whether `o` is null.
    static bool isNull(T)(T o)
    {
        static if (is(T == class) || is(T == interface) || is(T == E[], E) || is(T : const(char)[]) || is(T == U*, U))
            return o is null;
        else
            return false;
    }

    /// Whether `o` is not null.
    static bool nonNull(T)(T o)
    {
        return !isNull(o);
    }

    /// `String.valueOf(o)`, or `nullDefault` when `o` is null.
    static string toString(T)(T o, string nullDefault = "null")
    {
        return isNull(o) ? nullDefault : valueOf(o);
    }
}

