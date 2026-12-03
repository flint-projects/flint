/// Java SE 21 `java.lang.ClassCastException`. The package module `flint.java.lang` re-exports it, so
/// `import flint.java.lang : ClassCastException` keeps working.
module flint.java.lang.classcastexception;

import flint.engine.aot.name : CanonicalName, typeNameOf;
import flint.java.lang.runtimeexception : CanonicalRuntimeName, JavaExceptionConstructors, RuntimeException;

@safe:

/// Thrown when a cast is not possible.
@CanonicalName("flint.java.lang.ClassCastException")
class ClassCastException : RuntimeException
{
    mixin JavaExceptionConstructors;
    mixin CanonicalRuntimeName;
}
