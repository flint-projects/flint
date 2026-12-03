/++
Test support: the canonical names of the moved JDK classes these tests throw, installed as an application's generated
registry installs them (Flint AOT lists every `@CanonicalName` class in the closure). Handler and argument rows name
`IllegalArgumentException` by its canonical name, Java's `getName()`, while its `typeid` name is its leaf module's
(882669d8c9); without the table `canonicalClassName` answers the leaf name and no handler matches.
+/
module flint.test.canonical_names;

import flint.engine.aot.name : CanonicalEntry, typeNameOf;
import flint.engine.aot.registry : RegistryInstallation, installRegistry;
import flint.java.io : FileNotFoundException, IOException;
import flint.java.lang : AssertionError, Error_, IllegalArgumentException, IllegalStateException,
    NullPointerException, RuntimeException, UnsupportedOperationException;

@safe:

private alias Moved = imported!"std.meta".AliasSeq!(AssertionError, Error_, FileNotFoundException,
        IllegalArgumentException,
        IllegalStateException, IOException, NullPointerException, RuntimeException, UnsupportedOperationException);

shared static this()
{
    CanonicalEntry[] entries;
    static foreach (T; Moved)
    {
        static if (__traits(fullyQualifiedName, T) != typeNameOf!T)
            entries ~= CanonicalEntry(__traits(fullyQualifiedName, T), typeNameOf!T);
    }
    // Sorted by D name, as the generator emits them.
    foreach (i; 1 .. entries.length)
        for (auto j = i; j > 0 && entries[j].name < entries[j - 1].name; --j)
        {
            const swap = entries[j];
            entries[j] = entries[j - 1];
            entries[j - 1] = swap;
        }
    installRegistry(new immutable RegistryInstallation(null, entries.idup));
}
