/++
The generated registry's entry points (AOT contract section 4.9, section 3).

The generated `flint_aot_registry` module installs its populator from a module constructor. The application
context calls `installedRegistry()` at refresh and runs it against its own `AotRegistry`.
+/
module flint.engine.aot.registry;

import core.atomic : atomicLoad, atomicStore;
import flint.engine.aot.name : CanonicalEntry;
import flint.engine.aot.bean : BeanDefinition;
import flint.engine.aot.descriptor : Descriptor;
import flint.engine.aot.event : EventListenerSpec;
import flint.engine.aot.mapping : ExceptionHandlerSpec, HandlerMapping;
import flint.engine.aot.query : DerivedQuery;

@safe:

/// The contract version this runtime implements. Contract 2 only added fields with defaults, so code generated
/// for contract 1 is accepted too.
enum uint aotContractVersion = 3;

/// The oldest contract version this runtime accepts.
enum uint oldestAotContractVersion = 1;

/// Thrown by `AotRegistry.begin` implementations when generated code targets another contract version.
class AotContractException : Exception
{
    /// An exception naming the mismatch.
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(message, file, line);
    }
}

/// Throw `AotContractException` unless `contractVersion` is this runtime's.
void checkContractVersion(uint contractVersion) pure
{
    import flint.engine.aot.text : decimal;

    if (contractVersion < oldestAotContractVersion || contractVersion > aotContractVersion)
        throw new AotContractException("generated code targets Flint AOT contract " ~ decimal(cast(
                ulong) contractVersion) ~ "; this runtime implements contract " ~ decimal(
                cast(ulong) aotContractVersion) ~ ". Rebuild with flint build.");
}

/// What generated modules register, in definition order. Methods are `scope`: generated code holds the
/// registry as `scope`, and an implementation never lets `this` escape through them.
interface AotRegistry
{
    /// Start; throws when `contractVersion` is not the runtime's.
    void begin(uint contractVersion, size_t modules) scope;
    /// Register a bean definition.
    void bean(BeanDefinition definition) scope;
    /// Register a type descriptor.
    void descriptor(Descriptor descriptor) scope;
    /// Register a request mapping.
    void mapping(HandlerMapping mapping) scope;
    /// Register an exception handler.
    void exceptionHandler(ExceptionHandlerSpec handler) scope;
    /// Register an event listener.
    void listener(EventListenerSpec listener) scope;
    /// Register a derived query.
    void query(DerivedQuery query) scope;
    /// The `@FlintBootApplication` class and its scanned packages.
    void application(string type, string[] scanPackages) scope;
    /// Finish; the runtime validates and indexes what was registered.
    void end() scope;
}

/// The generated registry's populate function.
alias RegistryPopulator = void function(scope AotRegistry registry) @safe;

/// What the generated registry installs: its populate function and the canonical names of the moved classes in the
/// application's closure (`@CanonicalName`), sorted by `CanonicalEntry.name`.
struct RegistryInstallation
{
    /// The populate function.
    RegistryPopulator populate;
    /// The moved classes, sorted by D name; empty when the closure moves none.
    immutable(CanonicalEntry)[] canonicalNames;
}

// One pointer, so a single acquire load sees the populate function and the names it was installed with.
private shared immutable(RegistryInstallation)* installed;

/// Install the generated registry: a static installation, from the generated module constructor.
void installRegistry(immutable(RegistryInstallation)* installation) nothrow @nogc
{
    atomicStore(installed, installation);
}

/// Install a populate function with no canonical names: hand-written registries and tests only. It allocates the
/// installation; generated registries install a static one.
void installRegistry(RegistryPopulator populate) nothrow
{
    installRegistry(new immutable RegistryInstallation(populate, null));
}

/// The installed registry; null when the program has none.
RegistryPopulator installedRegistry() nothrow @nogc
{
    auto installation = atomicLoad(installed);
    return installation is null ? null : installation.populate;
}

/++
The name Java code sees for `info`'s class (`getClass().getName()`, `Throwable.toString`, rollback rules): its
`@CanonicalName` when the installed registry lists it, else `info.name`. Before a registry is installed (static
constructors, a package's unit tests without one) every class answers `info.name`. `info` must not be null. No
allocation.
+/
string canonicalClassName(const TypeInfo_Class info) nothrow @nogc
{
    const name = info.name;
    const installation = atomicLoad(installed);
    if (installation is null)
        return name;
    const table = installation.canonicalNames;
    size_t low;
    size_t high = table.length;
    while (low < high)
    {
        const middle = (low + high) / 2;
        const entry = table[middle].name;
        if (entry < name)
            low = middle + 1;
        else if (entry > name)
            high = middle;
        else
            return table[middle].canonical;
    }
    return name;
}

version (unittest)
{
    private class CanonicalRuntimeSample
    {
        static class Nested
        {
        }
    }

    private class CanonicalRuntimeOther
    {
    }

    private void noPopulate(scope AotRegistry) @safe
    {
    }

    // Sorted by D name, as the generator emits it.
    private static immutable RegistryInstallation canonicalSample = RegistryInstallation(&noPopulate,
            [
                CanonicalEntry("flint.engine.aot.registry.CanonicalRuntimeSample",
                    "flint.java.lang.CanonicalRuntimeSample"),
                CanonicalEntry("flint.engine.aot.registry.CanonicalRuntimeSample.Nested",
                    "flint.java.lang.CanonicalRuntimeSample.Nested"),
    ]);
}

@("canonicalClassName: the installed table's canonical name, else typeid(T).name, also before installation")
unittest
{
    auto previous = atomicLoad(installed);
    scope (exit)
        atomicStore(installed, previous);
    atomicStore(installed, cast(immutable(RegistryInstallation)*) null);
    assert(canonicalClassName(typeid(CanonicalRuntimeSample)) == typeid(CanonicalRuntimeSample).name);
    installRegistry(&canonicalSample);
    assert(installedRegistry() is &noPopulate);
    // The generated entries spell typeid(T).name exactly, nested classes included.
    assert(typeid(CanonicalRuntimeSample).name == canonicalSample.canonicalNames[0].name);
    assert(typeid(CanonicalRuntimeSample.Nested).name == canonicalSample.canonicalNames[1].name);
    assert(canonicalClassName(typeid(CanonicalRuntimeSample)) == "flint.java.lang.CanonicalRuntimeSample");
    const nested = canonicalClassName(typeid(CanonicalRuntimeSample.Nested));
    assert(nested == "flint.java.lang.CanonicalRuntimeSample.Nested");
    assert(canonicalClassName(typeid(CanonicalRuntimeOther)) == typeid(CanonicalRuntimeOther).name);
}
