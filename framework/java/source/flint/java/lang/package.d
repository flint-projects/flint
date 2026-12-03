/++
`java.lang` as Spring's APIs expose it (rulebook R8 and R11).

$(UL
    $(LI The exception hierarchy keeps Java's names and shape, with `RuntimeException : Exception` (R8). Java's
        checked `Exception` is D's `Exception`; `throws` clauses are dropped (deviation D-8). Each exception keeps
        Java's `getMessage`, `getCause`, `initCause` and the four-argument constructor whose
        `writableStackTrace = false` skips stack-trace capture, which framework control-flow exceptions use
        (ADR-030 section 4).)
    $(LI `mixin JavaObject;` maps `equals`, `hashCode` and `compareTo` onto D's `opEquals`, `toHash` and `opCmp`
        (R11). Free functions `equals` and `hashCode` give every class Java's identity defaults through UFCS.)
    $(LI `Runnable`, `Comparable`, `Iterable` and `AutoCloseable`, and the parsing statics of `Integer`, `Long`,
        `Boolean` and `Double` that Spring's converters call.)
)
+/
module flint.java.lang;

public import flint.java.lang.appendable : Appendable;
public import flint.java.lang.arithmeticexception : ArithmeticException;
public import flint.java.lang.autocloseable : AutoCloseable;
public import flint.java.lang.boolean : Boolean;
public import flint.java.lang.charsequence : CharSequence;
public import flint.java.lang.classcastexception : ClassCastException;
public import flint.java.lang.comparable : Comparable;
public import flint.java.lang.double_ : Double;
public import flint.java.lang.error : AssertionError, Error_;
public import flint.java.lang.float_ : Float;
public import flint.java.lang.illegalmonitorstateexception : IllegalMonitorStateException;
public import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
public import flint.java.lang.instantiationexception : InstantiationException;
public import flint.java.lang.integer : Integer;
public import flint.java.lang.interruptedexception : InterruptedException;
public import flint.java.lang.iterable : Iterable;
public import flint.java.lang.long_ : Long;
public import flint.java.lang.nullpointerexception : NullPointerException;
public import flint.java.lang.numberformatexception : NumberFormatException;
public import flint.java.lang.javaobject : JavaObject;
public import flint.java.lang.objectmethods : equals, hashCode, javaEquals, javaHashCode;
public import flint.java.lang.runnable : Runnable;
public import flint.java.lang.runtime : Runtime;
public import flint.java.lang.runtimeexception : IllegalArgumentException, IllegalStateException,
    JavaExceptionConstructors, RuntimeException, javaToString;
public import flint.java.lang.string : String, decimal, doubleToString, floatToString, stringHashCode, valueOf;
public import flint.java.lang.stringbuffer : StringBuffer;
public import flint.java.lang.system : System;
public import flint.java.lang.thread : Thread;
public import flint.java.lang.throwable : addSuppressed, collateralNext, getSuppressed;
public import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
public import flint.java.lang.inheritablethreadlocal : InheritableThreadLocal;
public import flint.java.lang.threadlocal : ThreadLocal;

public import flint.java.classref : ClassRef, classOf; // a leaf, so annotation-only clients skip this module

@safe:
package(flint) import flint.java.lang.character.decimaldigits : javaDecimalDigit;

/++
`std.conv`'s text for a value no Flint path formats (`flint.java.lang.string.valueOf`'s last resort: pointers,
non-string arrays, non-integral enums). It stays here because the closure baseline admits `std.conv` in this module
only (rule 5 debt); `valueOf` reaches it through a static import in that branch alone.
+/
package(flint.java.lang) string conventionalText(T)(T value)
{
    import std.conv : to;

    return value.to!string;
}
