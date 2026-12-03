/// Java SE 21 `java.lang.InstantiationException`. The package module `flint.java.lang` re-exports it, so
/// `import flint.java.lang : InstantiationException` keeps working.
module flint.java.lang.instantiationexception;

import flint.engine.aot.name : CanonicalName, typeNameOf;
import flint.java.lang.runtimeexception : CanonicalRuntimeName, JavaExceptionConstructors, RuntimeException;

@safe:

/// Thrown when an instance of an abstract class or an interface would be created.
@CanonicalName("flint.java.lang.InstantiationException")
class InstantiationException : RuntimeException
{
    mixin JavaExceptionConstructors;
    mixin CanonicalRuntimeName;
}
