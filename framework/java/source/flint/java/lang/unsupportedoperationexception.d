// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// Java SE 21 `java.lang.UnsupportedOperationException`, implemented from the public contract. The package module
/// `flint.java.lang` re-exports it, so `import flint.java.lang : UnsupportedOperationException` keeps working.
module flint.java.lang.unsupportedoperationexception;

import flint.engine.aot.name : CanonicalName, typeNameOf;
import flint.java.lang.runtimeexception : CanonicalRuntimeName, JavaExceptionConstructors, RuntimeException;

@safe:

/// Thrown when an operation is not supported, such as a write to an unmodifiable collection.
@CanonicalName("flint.java.lang.UnsupportedOperationException")
class UnsupportedOperationException : RuntimeException
{
    mixin JavaExceptionConstructors;
    mixin CanonicalRuntimeName;
}
