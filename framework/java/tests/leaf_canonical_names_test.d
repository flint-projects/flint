/// The java.lang, java.util and java.io types that moved out of their package modules into leaves keep their names:
/// in typeNameOf (descriptors, generated tables), in Java's toString, and through the package modules' re-exports.
module leaf_canonical_names_test;

import flint.engine.aot.name : shortTypeNameOf, typeNameOf;

// Java-style imports through the package modules keep working.
import flint.java.io : EOFException, File, FileNotFoundException, InputStream, IOException, UncheckedIOException;
import flint.java.lang : ArithmeticException, ClassCastException, Comparable, Iterable,
    NumberFormatException, javaToString, valueOf;
import flint.java.util : ArrayList, ConcurrentModificationException, HashMap, Iterator,
    LinkedHashMap, List, Map, NoSuchElementException, Optional, Set;

@safe:

@("moved templates keep the package module's name in typeNameOf, at any depth")
unittest
{
    static assert(typeNameOf!(List!int) == "flint.java.util.List!int");
    static assert(typeNameOf!(ArrayList!string) == "flint.java.util.ArrayList!string");
    static assert(typeNameOf!(Optional!int) == "flint.java.util.Optional!int");
    static assert(typeNameOf!(Map!(string, int)) == "flint.java.util.Map!(string, int)");
    // The compiler spells a nested instance by its template alone, as before the move.
    static assert(typeNameOf!(LinkedHashMap!(string, List!int)) == "flint.java.util.LinkedHashMap!(string, List!int)");
    static assert(typeNameOf!(Iterable!int) == "flint.java.lang.Iterable!int");
    static assert(typeNameOf!(Comparable!int) == "flint.java.lang.Comparable!int");
    static assert(typeNameOf!(List!int[]) == "flint.java.util.List!int[]");
    static assert(shortTypeNameOf!(List!int) == "List!int");
    static assert(typeNameOf!(Iterator!int) == "flint.java.util.Iterator!int");
    static assert(typeNameOf!(Set!int) == "flint.java.util.Set!int");
    static assert(typeNameOf!(HashMap!(int, int)) == "flint.java.util.HashMap!(int, int)");
}

@("moved classes keep the package module's name in typeNameOf and in Java's toString")
unittest
{
    static assert(typeNameOf!IOException == "flint.java.io.IOException");
    static assert(typeNameOf!File == "flint.java.io.File" && typeNameOf!InputStream == "flint.java.io.InputStream");
    static assert(typeNameOf!ClassCastException == "flint.java.lang.ClassCastException");
    static assert(typeNameOf!NoSuchElementException == "flint.java.util.NoSuchElementException");
    assert(javaToString(new IOException("x")) == "flint.java.io.IOException: x");
    assert(javaToString(new EOFException) == "flint.java.io.EOFException");
    assert(javaToString(new FileNotFoundException("f")) == "flint.java.io.FileNotFoundException: f");
    assert(new UncheckedIOException(new IOException("inner")).getMessage() == "flint.java.io.IOException: inner");
    assert(javaToString(new ClassCastException("c")) == "flint.java.lang.ClassCastException: c");
    assert(javaToString(new ArithmeticException) == "flint.java.lang.ArithmeticException");
    assert(javaToString(NumberFormatException.forInputString(
            "q")) == "flint.java.lang.NumberFormatException: For input string: \"q\"");
    assert(javaToString(new NoSuchElementException("n")) == "flint.java.util.NoSuchElementException: n");
    assert(javaToString(new ConcurrentModificationException) == "flint.java.util.ConcurrentModificationException");
}

@("an IOException subclass declared elsewhere keeps its own name")
unittest
{
    static class LocalFailure : IOException
    {
        this() pure nothrow
        {
            super("local");
        }
    }

    assert(javaToString(new LocalFailure) == typeid(LocalFailure).name ~ ": local");
}

@("String.valueOf's former std.conv shapes (arrays, text enums) still answer as before")
unittest
{
    enum Kind : string
    {
        a = "x"
    }

    assert(valueOf([1, 2]) == "[1, 2]");
    assert(valueOf(Kind.a) == "x");
}
