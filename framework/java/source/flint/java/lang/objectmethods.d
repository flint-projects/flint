/++
Java's `Object` methods for any D value (R11): `equals` and `hashCode` through UFCS with Java's identity defaults,
and `javaEquals` and `javaHashCode` with `Objects.equals` and `hashCode()` semantics. The package module
`flint.java.lang` re-exports them.
+/
module flint.java.lang.objectmethods;

import flint.engine.aot.objects : objectEquals, objectToHash;
import flint.java.lang.boolean : Boolean;
import flint.java.lang.long_ : Long;
import flint.java.lang.string : stringHashCode;

@safe:

/// Java's `a.equals(b)` for any class or interface reference through UFCS: the class's `opEquals` (identity
/// unless overridden). Interfaces do not convert to `Object` implicitly in D, hence the template.
bool equals(A, B)(A a, B b)
        if ((is(A == class) || is(A == interface)) && (is(B == class) || is(B == interface)))
{
    return objectEquals(cast(Object) a, cast(Object) b);
}

/// Java's `o.hashCode()` for any class or interface reference through UFCS: its `toHash`, folded to an `int`.
int hashCode(T)(T o) nothrow if (is(T == class) || is(T == interface))
{
    return cast(int) objectToHash(cast(Object) o);
}

/++
Java's `a.equals(b)` where javac resolved `java.lang.Object#equals(Object)`: the engine binding translated bodies
call (api/port-plan/engine-bindings.json). A null receiver throws `NullPointerException`, as Java's call does; then
`objectEquals`, so a class's own `equals` (through `mixin JavaObject;`'s `opEquals`) decides. A distinct name, so a
class that declares `equals` doesn't shadow it.
+/
bool javaObjectEquals(A, B)(A self, B other)
        if ((is(A == class) || is(A == interface)) && (is(B == class) || is(B == interface) || is(B == typeof(null))))
{
    if (self is null)
        throwNullReceiver();
    static if (is(B == typeof(null)))
        return objectEquals(cast(Object) self, null);
    else
        return objectEquals(cast(Object) self, cast(Object) other);
}

/++
Java's `o.hashCode()` where javac resolved `java.lang.Object#hashCode()`: the engine binding translated bodies call.
A null receiver throws `NullPointerException`; otherwise the object's `toHash` (`mixin JavaObject;` maps it to the
class's `hashCode`), folded to an `int`.
+/
int javaObjectHashCode(T)(T self) if (is(T == class) || is(T == interface))
{
    if (self is null)
        throwNullReceiver();
    return cast(int) objectToHash(cast(Object) self);
}

// The cold half of the two bindings: Java's NullPointerException for a call through null.
private void throwNullReceiver()()
{
    import flint.java.lang.nullpointerexception : NullPointerException;

    throw new NullPointerException();
}

/// Java's `Objects.equals` semantics for any `T`: `objectEquals` for references, `==` for values.
bool javaEquals(T)(T a, T b)
{
    static if (is(T == class) || is(T == interface))
        return objectEquals(cast(Object) a, cast(Object) b);
    else
        return a == b;
}

/// Java's `hashCode()` of a value: `String.hashCode` for strings, the boxed type's rule for scalars,
/// `hashCode()` for classes that declare it, and `toHash` otherwise.
int javaHashCode(T)(T value)
{
    static if (is(T : const(char)[]))
        return stringHashCode(value);
    else static if (is(T == bool))
    {
        // A runtime call retains the Boolean leaf in probes that use the erased Formatter.
        enum trueHash = Boolean.hashCode(true);
        enum falseHash = Boolean.hashCode(false);
        return value ? trueHash : falseHash;
    }
    else static if (is(T == long) || is(T == ulong))
        return Long.hashCode(cast(long) value);
    else static if (__traits(isIntegral, T) || is(T == char) || is(T == wchar) || is(T == dchar))
        return cast(int) value;
    else static if (is(T == float))
        return floatHashBits(value);
    else static if (__traits(isFloating, T))
    {
        const bits = doubleBits(cast(double) value);
        return cast(int)(bits ^ (bits >>> 32));
    }
    else static if (is(T == class) || is(T == interface))
    {
        if (value is null)
            return 0;
        static if (__traits(hasMember, T, "hashCode") && is(typeof(value.hashCode()) : int))
            return value.hashCode();
        else
            return cast(int) objectToHash(cast(Object) value);
    }
    else static if (__traits(hasMember, T, "hashCode"))
        return value.hashCode();
    else
        return cast(int) hashOf(value);
}

private int floatHashBits(float value) pure nothrow @nogc
{
    if (value != value)
        return 0x7fc00000; // Java's canonical Float NaN
    union Bits
    {
        float f;
        int i;
    }

    Bits bits;
    bits.f = value;
    return bits.i;
}

private ulong doubleBits(double value) pure nothrow @nogc
{
    if (value != value)
        return 0x7ff8000000000000UL; // Java's canonical NaN
    union Bits
    {
        double d;
        ulong u;
    }

    Bits bits;
    bits.d = value;
    return bits.u;
}
