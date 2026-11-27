/// An inherited advised method records the ancestor that declares it, and that ancestor is described.
module external_ancestor_test;

import aot_context : AotContext;
import extbase.base : ExternalBase;
import flint.engine.aot.name : typeNameOf;
import flint.engine.aot.registry : installedRegistry;
import inherit.app : Inheritor;

@safe:

void main()
{
}

unittest
{
    auto context = new AotContext(null, null);
    installedRegistry()(context);
    context.refresh();
    scope (exit)
        context.close();
    auto bean = cast(Inheritor) context.getBean("inheritor");
    assert(bean !is null && typeid(bean) !is typeid(Inheritor), "the inheritor is not proxied");
    assert(bean.inheritedWork(1) == 2);
    bool sawInherited;
    bool describedBase;
    foreach (descriptor; context.descriptors)
    {
        describedBase |= descriptor.name == typeNameOf!ExternalBase;
        if (descriptor.name != typeNameOf!Inheritor)
            continue;
        foreach (ref method; descriptor.methods)
        {
            if (method.name != "inheritedWork")
                continue;
            sawInherited = true;
            assert(method.declaringIndex > 0, "the inherited method has no declaring class");
            assert(descriptor.supertypes[method.declaringIndex - 1] == typeNameOf!ExternalBase);
        }
    }
    assert(sawInherited, "the inherited advised method is not described");
    assert(describedBase, "the declaring ancestor has no descriptor");
}
