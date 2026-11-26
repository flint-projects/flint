/// Generated definitions and the runtime's typeNameOf agree on the canonical names of moved types.
module canonical_name_test;

import aot_context : AotContext;
import flint.engine.aot.name : typeNameOf;
import flint.engine.aot.registry : installedRegistry;
import moved : DerivedService, MovedService, Payload;

@safe:

void main()
{
}

unittest
{
    static assert(typeNameOf!MovedService == "moved.MovedService" && typeNameOf!Payload == "moved.Payload");
    static assert(typeNameOf!DerivedService == "moved.internal.leaf.DerivedService");
    auto context = new AotContext(null, null);
    installedRegistry()(context);
    context.refresh();
    scope (exit)
        context.close();
    // Looked up by the runtime's name for each type, which is the canonical one.
    assert(context.getBeansOfType(typeNameOf!MovedService).length == 2, "MovedService is not found by its name");
    assert(context.getBeansOfType(typeNameOf!DerivedService).length == 1);
    bool described;
    foreach (descriptor; context.descriptors)
        described |= descriptor.name == typeNameOf!Payload;
    assert(described, "no descriptor under the canonical name");
}
