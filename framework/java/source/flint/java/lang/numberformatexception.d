/// Java SE 21 `java.lang.NumberFormatException`. The package module `flint.java.lang` re-exports it, so
/// `import flint.java.lang : NumberFormatException` keeps working.
module flint.java.lang.numberformatexception;

import flint.engine.aot.name : CanonicalName, typeNameOf;
import flint.java.lang.runtimeexception : CanonicalRuntimeName, IllegalArgumentException, JavaExceptionConstructors;

@safe:

/// Thrown when a string cannot be converted to a number.
@CanonicalName("flint.java.lang.NumberFormatException")
class NumberFormatException : IllegalArgumentException
{
    mixin JavaExceptionConstructors;
    mixin CanonicalRuntimeName;

    /// Java's message for unparsable input: `For input string: "s"`.
    static NumberFormatException forInputString(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        return new NumberFormatException("For input string: \"" ~ s ~ "\"", file, line);
    }
}
