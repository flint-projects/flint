/++
The registry loader and a proxied definition's descriptor (Flint AOT contract 4.12.1): generated code binds the
descriptor its module registers; a hand-written definition may leave it null, and the loader resolves it once every
module has registered, so a descriptor registered after the bean still reaches the proxy.
+/
module flint.context.proxy_descriptor_test;

import flint.beans.factory : BeanDefinitionStoreException;
import flint.context.annotation : AnnotationConfigApplicationContext;
import flint.engine.aot.bean : AotBeanDefinition = BeanDefinition, BeanFactory;
import flint.engine.aot.descriptor : Descriptor, descriptorOf;
import flint.engine.aot.name : typeNameOf;
import flint.engine.aot.registry : AotRegistry;

@safe:

private class Service
{
    Descriptor proxiedWith;
}

private Object createService(BeanFactory)
{
    return new Service;
}

/// Stands in for a generated proxy factory: records the descriptor the container passes.
private Object proxyService(Object target, BeanFactory, Descriptor descriptor)
{
    (cast(Service) target).proxiedWith = descriptor;
    return target;
}

private AotBeanDefinition serviceRecord()
{
    AotBeanDefinition definition;
    definition.name = "service";
    definition.type = typeNameOf!Service;
    definition.types = [typeNameOf!Service];
    definition.create = &createService;
    definition.proxy = &proxyService;
    return definition;
}

private Descriptor registered;

private Object createPlain(BeanFactory)
{
    return new Plain;
}

private final class Plain
{
}

private AotBeanDefinition plainRecord(string name)
{
    AotBeanDefinition definition;
    definition.name = name;
    definition.type = typeNameOf!Plain;
    definition.types = [typeNameOf!Plain];
    definition.create = &createPlain;
    return definition;
}

private void beanModule(scope AotRegistry registry)
{
    registry.bean(plainRecord("first"));
    registry.bean(serviceRecord());
    registry.bean(plainRecord("last"));
}

private void descriptorModule(scope AotRegistry registry)
{
    registry.descriptor(registered);
}

private void populateDescriptorSecond(scope AotRegistry registry)
{
    registry.begin(3, 2);
    beanModule(registry);
    descriptorModule(registry);
    registry.end();
}

private void populateWithoutDescriptor(scope AotRegistry registry)
{
    registry.begin(3, 1);
    beanModule(registry);
    registry.end();
}

unittest
{
    // The descriptor's module registers after the bean's: resolved at the end of loading, and the proxy receives the
    // registered instance.
    registered = descriptorOf!Service();
    auto context = new AnnotationConfigApplicationContext;
    context.loadAotRegistry(&populateDescriptorSecond);
    context.refresh();
    auto service = cast(Service) context.getBean("service");
    assert(service !is null && service.proxiedWith is registered);
    // Registered in place: definition order is Spring's, the proxied bean between its neighbours.
    string[] order;
    foreach (name; context.getBeanDefinitionNames())
        if (name == "first" || name == "service" || name == "last")
            order ~= name;
    assert(order == ["first", "service", "last"]);
    context.close();
}

unittest
{
    // No module describes the class: loading fails at the end of registration, not on the proxy path.
    auto context = new AnnotationConfigApplicationContext;
    bool threw;
    try
        context.loadAotRegistry(&populateWithoutDescriptor);
    catch (BeanDefinitionStoreException e)
        threw = e.getMessage() == "Flint AOT proxied bean 'service' has no registered descriptor for "
            ~ typeNameOf!Service ~ "; rebuild with flint build";
    assert(threw);
}
