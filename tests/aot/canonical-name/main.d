/// Generated definitions and the runtime's typeNameOf agree on the canonical names of moved types.
module canonical_name_test;

import aot_context : AotContext;
import flint.engine.aot.name : typeNameOf;
import flint.engine.aot.registry : canonicalClassName, installedRegistry;
import moved : Box, DerivedService, MovedService, Payload;

@safe:

void main()
{
}

unittest
{
    static assert(typeNameOf!MovedService == "moved.MovedService" && typeNameOf!Payload == "moved.Payload");
    static assert(typeNameOf!DerivedService == "moved.internal.leaf.DerivedService");
    // A moved template's instances spell the template by its canonical name; the argument keeps its spelling.
    static assert(typeNameOf!(Box!Payload) == "moved.Box!(Payload)");
    static assert(typeNameOf!(Box!(Box!int)) == "moved.Box!(Box!int)");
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
    // At run time the registry installed the closure's list: classes answer their canonical names, nested ones
    // included, and a subclass that declares none keeps typeid(T).name.
    assert(canonicalClassName(typeid(MovedService)) == "moved.MovedService");
    assert(canonicalClassName(typeid(MovedService.Detail)) == "moved.MovedService.Detail");
    assert(canonicalClassName(typeid(DerivedService)) == typeid(DerivedService).name);
}
