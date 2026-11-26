module property_relaxed.factory_properties_probe_test;

import flint.boot : FlintApplication, WebApplicationType;
import flint.boot.context.properties : ClassRef;
import property_relaxed.binding : NamedPrefixProperties;

@safe:

@("loadWhenPrefixedPropertiesAreReplacedOnBeanMethodShouldBind")
unittest
{
    auto app = new FlintApplication(ClassRef("property_relaxed.app.PropertyRelaxedApplication"));
    app.setWebApplicationType(WebApplicationType.NONE);
    app.setOutput((string) {});
    auto context = app.run([
        "--flint.boot.enableautoconfiguration=false", "--proof.factory.enabled=true",
        "--proof.named.level=11", "--proof.factory.level=42"
    ]);
    scope (exit)
        context.close();

    auto bean = cast(NamedPrefixProperties) context.getBeanFactory().getBean("factoryProperties");
    assert(bean !is null, "the @Bean factory must run");
    assert(bean.getLevel() == 42, "the factory method prefix must bind level to 42");
}
