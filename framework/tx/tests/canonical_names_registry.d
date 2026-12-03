/++
In an application the generated registry installs the canonical-name lists of every package it links
(aot-contract.md, `RegistryInstallation`), so `canonicalClassName` answers Java's name for a class that moved into a
leaf module, as rollback rules need (`rollbackFor: [classOf!IOException]` names `flint.java.io.IOException`). These
tests link flint:java and no generated registry, so they install flint:java's list the same way, with no
definitions.
+/
module canonical_names_registry;

import flint.engine.aot.name : CanonicalEntry;
import flint.engine.aot.registry : AotRegistry, RegistryInstallation, installRegistry;
import flint.java.internal.canonical_names : canonicalNames;

@safe:

private void populateNothing(scope AotRegistry) @safe
{
}

private static immutable RegistryInstallation installation = RegistryInstallation(&populateNothing, () {
    immutable(CanonicalEntry)[] entries;
    foreach (pair; canonicalNames)
        entries ~= CanonicalEntry(pair[0], pair[1]);
    return entries;
}());

shared static this()
{
    installRegistry(&installation);
}
