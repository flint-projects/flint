module flint.context.aot_context_test;

import flint.context : ApplicationEvent;
import flint.context.annotation : AnnotationConfigApplicationContext;
import flint.context.event : ContextRefreshedEvent;
import flint.core.env : MapPropertySource, StandardEnvironment;
import flint.engine.aot.any : Any;
import flint.engine.aot.bean : BeanDefinition, BeanFactory;
import flint.engine.aot.condition : BeanSearch, ConditionContext;
import flint.engine.aot.event : EventListenerSpec;
import flint.engine.aot.name : typeNameOf;
import flint.engine.aot.registry : AotRegistry;
import flint.java.util : HashMap, Map;

@safe:

// ---- the application

private interface GreetingRepository
{
    string template_();
}

private final class JdbcGreetingRepository : GreetingRepository
{
    string template_()
    {
        return "Hello, %s!";
    }
}

private final class InMemoryGreetingRepository : GreetingRepository
{
    string template_()
    {
        return "Hi %s";
    }
}

private final class GreetingService
{
    GreetingRepository repository;
    int port;
    string[] seen;
    static bool destroyed;

    this(GreetingRepository repository)
    {
        this.repository = repository;
    }

    string greet(string name)
    {
        import std.format : format;

        return format(repository.template_(), name);
    }

    void onRefreshed(ContextRefreshedEvent)
    {
        seen ~= "refreshed:" ~ format(port);
    }

    private static string format(int value)
    {
        import std.conv : to;

        return value.to!string;
    }

    void onPayload(string payload)
    {
        seen ~= "payload:" ~ payload;
    }
}

// ---- what Flint AOT generates for it (contract sections 3, 5 and 6)

private bool condition_jdbcRepository(ConditionContext c) @safe
{
    return c.acceptsProfile("jdbc") && c.property("flint.datasource.url", "", false);
}

private bool condition_memoryRepository(ConditionContext c) @safe
{
    return !c.hasBeanOfType("flint.context.aot_context_test.GreetingRepository");
}

private Object create_jdbcRepository(BeanFactory) @safe
{
    return new JdbcGreetingRepository;
}

private Object create_memoryRepository(BeanFactory) @safe
{
    return new InMemoryGreetingRepository;
}

private Object create_greetingService(BeanFactory f) @safe
{
    return new GreetingService(cast(GreetingRepository) f.getBeanOfType(typeNameOf!GreetingRepository));
}

private void initialize_greetingService(Object bean, BeanFactory f) @safe
{
    (cast(GreetingService) bean).port = f.resolveValue("${server.port:8080}", "int").get!int;
}

private void destroy_greetingService(Object) @safe
{
    GreetingService.destroyed = true;
}

private void listen_refreshed(Object bean, ref Any event) @safe
{
    (cast(GreetingService) bean).onRefreshed(event.get!ContextRefreshedEvent);
}

private void listen_payload(Object bean, ref Any event) @safe
{
    (cast(GreetingService) bean).onPayload(event.get!string);
}

private BeanDefinition repository(string name, string type, Object function(BeanFactory) @safe create,
        bool function(ConditionContext) @safe condition) @safe
{
    BeanDefinition d;
    d.name = name;
    d.type = type;
    d.types = [type, typeNameOf!GreetingRepository];
    d.create = create;
    d.condition = condition;
    return d;
}

private void populate(scope AotRegistry registry) @safe
{
    registry.begin(1, 1);
    registry.bean(repository("jdbcGreetingRepository", typeNameOf!JdbcGreetingRepository,
            &create_jdbcRepository, &condition_jdbcRepository));
    registry.bean(repository("inMemoryGreetingRepository", typeNameOf!InMemoryGreetingRepository,
            &create_memoryRepository, &condition_memoryRepository));
    BeanDefinition service;
    service.name = "greetingService";
    service.type = typeNameOf!GreetingService;
    service.types = [typeNameOf!GreetingService];
    service.create = &create_greetingService;
    service.initialize = &initialize_greetingService;
    service.destroy = &destroy_greetingService;
    registry.bean(service);
    registry.listener(EventListenerSpec("greetingService", typeNameOf!ContextRefreshedEvent, null,
            0, &listen_refreshed));
    registry.listener(EventListenerSpec("greetingService", "string", null, 1, &listen_payload));
    registry.end();
}

unittest
{
    // No profile active: the jdbc repository's condition fails, the fallback registers, @Value takes its default.
    GreetingService.destroyed = false;
    auto context = new AnnotationConfigApplicationContext(&populate);
    auto service = context.getBean!GreetingService();
    assert(service.greet("Ada") == "Hi Ada" && service.port == 8080);
    assert(!context.containsBean("jdbcGreetingRepository"));
    context.publishEvent("ping");
    assert(service.seen == ["refreshed:8080", "payload:ping"]);
    context.close();
    assert(GreetingService.destroyed);
}

unittest
{
    // Profile and property decided at startup: the jdbc repository wins and suppresses the fallback.
    auto context = new AnnotationConfigApplicationContext;
    auto environment = context.getConfigurableEnvironment();
    Map!(string, Any) properties = new HashMap!(string, Any)();
    properties.put("flint.profiles.active", Any.of("jdbc"));
    properties.put("spring.datasource.url", Any.of("jdbc:h2:mem:test")); // the spring.* alias of flint.*
    properties.put("server.port", Any.of("9090"));
    environment.getPropertySources().addFirst(new MapPropertySource("test", properties));
    context.deferAotRegistry(&populate); // conditions run inside refresh, after the environment is configured
    context.refresh();
    assert(context.getBean!GreetingService().greet("Ada") == "Hello, Ada!");
    assert(context.getBean!GreetingService().port == 9090);
    assert(!context.containsBean("inMemoryGreetingRepository"));
    context.close();
}

unittest
{
    // dependsOn is strict (contract section 4.3): a name with no definition fails, as @DependsOn does in Spring.
    import flint.beans.factory : NoSuchBeanDefinitionException;
    import flint.context.support : GenericApplicationContext;

    auto context = new GenericApplicationContext;
    BeanDefinition orphan;
    orphan.name = "orphan";
    orphan.type = typeNameOf!JdbcGreetingRepository;
    orphan.types = [orphan.type];
    orphan.dependsOn = ["missing"];
    orphan.create = &create_jdbcRepository;
    context.getDefaultListableBeanFactory().registerAotDefinition(orphan);
    bool threw;
    try
        context.refresh();
    catch (NoSuchBeanDefinitionException e)
        threw = e.getMessage() == "No bean named 'missing' available";
    assert(threw);
}

private bool condition_singleRepository(ConditionContext c) @safe
{
    return c.hasSingleCandidate(typeNameOf!GreetingRepository);
}

private void populateSingleProbe(scope AotRegistry registry) @safe
{
    registry.begin(1, 1);
    BeanDefinition probe;
    probe.name = "probe";
    probe.type = typeNameOf!GreetingService;
    probe.types = [probe.type];
    probe.create = &create_greetingService;
    probe.condition = &condition_singleRepository;
    registry.bean(probe);
    registry.end();
}

unittest
{
    // @ConditionalOnSingleCandidate over manually registered singletons: they have no definition, so they are never
    // primary (OnBeanCondition.getPrimaryBeans). One candidate matches; two evaluate false instead of throwing
    // NoSuchBeanDefinitionException.
    import flint.context.support : GenericApplicationContext;

    foreach (count; [1, 2])
    {
        auto context = new GenericApplicationContext;
        auto factory = context.getDefaultListableBeanFactory();
        factory.registerSingleton("alpha", new JdbcGreetingRepository);
        if (count == 2)
            factory.registerSingleton("beta", new InMemoryGreetingRepository);
        context.deferAotRegistry(&populateSingleProbe);
        context.refresh();
        assert(context.containsBean("probe") == (count == 1));
        context.close();
    }
}

private final class SearchProbe
{
}

private Object create_searchProbe(BeanFactory) @safe
{
    return new SearchProbe;
}

private enum string repositoryType = typeNameOf!JdbcGreetingRepository;

private bool namedAll(ConditionContext c) @safe => c.hasBeanNamed("foo");
private bool namedCurrent(ConditionContext c) @safe => c.hasBeanNamed("foo", BeanSearch.current);
private bool namedAncestors(ConditionContext c) @safe => c.hasBeanNamed("foo", BeanSearch.ancestors);
private bool typeAll(ConditionContext c) @safe => c.hasBeanOfType(repositoryType);
private bool typeCurrent(ConditionContext c) @safe => c.hasBeanOfType(repositoryType, BeanSearch.current);
private bool typeAncestors(ConditionContext c) @safe => c.hasBeanOfType(repositoryType, BeanSearch.ancestors);
private bool singleAll(ConditionContext c) @safe => c.hasSingleCandidate(repositoryType);
private bool singleCurrent(ConditionContext c) @safe => c.hasSingleCandidate(repositoryType, BeanSearch.current);

private void populateSearchProbes(scope AotRegistry registry) @safe
{
    static BeanDefinition probe(string name, bool function(ConditionContext) @safe condition) @safe
    {
        BeanDefinition d;
        d.name = name;
        d.type = typeNameOf!SearchProbe;
        d.types = [d.type];
        d.create = &create_searchProbe;
        d.condition = condition;
        return d;
    }

    registry.begin(1, 1);
    registry.bean(probe("namedAll", &namedAll));
    registry.bean(probe("namedCurrent", &namedCurrent));
    registry.bean(probe("namedAncestors", &namedAncestors));
    registry.bean(probe("typeAll", &typeAll));
    registry.bean(probe("typeCurrent", &typeCurrent));
    registry.bean(probe("typeAncestors", &typeAncestors));
    registry.bean(probe("singleAll", &singleAll));
    registry.bean(probe("singleCurrent", &singleCurrent));
    registry.end();
}

unittest
{
    // Spring Boot SearchStrategy on bean conditions: ALL searches the context and its ancestors, CURRENT the context
    // only, ANCESTORS the parents only (OnBeanCondition, ConditionalOnMissingBeanTests.hierarchyNotConsidered).
    import flint.context.support : GenericApplicationContext;

    auto parent = new GenericApplicationContext;
    parent.getDefaultListableBeanFactory().registerSingleton("foo", new JdbcGreetingRepository);
    parent.refresh();
    scope (exit)
        parent.close();
    auto child = new GenericApplicationContext;
    child.setParent(parent);
    child.deferAotRegistry(&populateSearchProbes);
    child.refresh();
    scope (exit)
        child.close();

    foreach (name; ["namedAll", "namedAncestors", "typeAll", "typeAncestors", "singleAll"])
        assert(child.containsLocalBean(name), name);
    foreach (name; ["namedCurrent", "typeCurrent", "singleCurrent"])
        assert(!child.containsLocalBean(name), name);
}

unittest
{
    // ANCESTORS needs a parent bean factory, as Spring's Assert.isInstanceOf in OnBeanCondition requires.
    import flint.context.support : GenericApplicationContext;
    import std.exception : assertThrown;

    static void populate(scope AotRegistry registry) @safe
    {
        BeanDefinition d;
        d.name = "orphanProbe";
        d.type = typeNameOf!SearchProbe;
        d.types = [d.type];
        d.create = &create_searchProbe;
        d.condition = &namedAncestors;
        registry.begin(1, 1);
        registry.bean(d);
        registry.end();
    }

    auto context = new GenericApplicationContext;
    context.deferAotRegistry(&populate);
    assertThrown!(imported!"flint.java.lang".IllegalArgumentException)(context.refresh());
}
