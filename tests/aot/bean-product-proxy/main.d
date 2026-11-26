/// The generated registry proxies each @Bean product through its declared type, and the proxy forwards to it.
module bean_product_proxy_test;

import aot_context : AotContext;
import flint.engine.aot.registry : installedRegistry;
import product.app : Counter, Greeter, PlainGreeter;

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
    // An interface product: the bean is the generated proxy implementing Greeter, forwarding to PlainGreeter.
    auto greeter = cast(Greeter) context.getBean("greeter");
    assert(greeter !is null && cast(PlainGreeter) greeter is null, "greeter is not a proxy");
    assert(greeter.greet("Ada") == "Hello, Ada");
    // A class product: the subclass proxy forwards to the Counter the factory made.
    auto counter = cast(Counter) context.getBean("counter");
    assert(counter !is null && typeid(counter) !is typeid(Counter), "counter is not a proxy");
    assert(counter.next() == 1 && counter.next() == 2);
}
