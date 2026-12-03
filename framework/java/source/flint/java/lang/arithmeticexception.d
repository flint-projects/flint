/// Java SE 21 `java.lang.ArithmeticException`. The package module `flint.java.lang` re-exports it, so
/// `import flint.java.lang : ArithmeticException` keeps working.
module flint.java.lang.arithmeticexception;

import flint.engine.aot.name : CanonicalName, typeNameOf;
import flint.java.lang.runtimeexception : CanonicalRuntimeName, JavaExceptionConstructors, RuntimeException;

@safe:

/// Thrown on an exceptional arithmetic condition, such as integer division by zero.
@CanonicalName("flint.java.lang.ArithmeticException")
class ArithmeticException : RuntimeException
{
    mixin JavaExceptionConstructors;
    mixin CanonicalRuntimeName;
}
