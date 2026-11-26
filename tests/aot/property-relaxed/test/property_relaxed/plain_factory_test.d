module property_relaxed.plain_factory_test;

import flint.boot : FlintApplication, WebApplicationType;
import flint.boot.context.properties : ClassRef;
import property_relaxed.plain_factory : PlainFactoryProperties;

@safe:

@("an @Bean method's @ConfigurationProperties binds a product class that has no annotation of its own")
unittest
{
    auto app = new FlintApplication(ClassRef("property_relaxed.app.PropertyRelaxedApplication"));
    app.setWebApplicationType(WebApplicationType.NONE);
    app.setOutput((string) {});
    auto context = app.run([
        "--flint.boot.enableautoconfiguration=false", "--proof.plain.enabled=true",
        "--proof.plain.level=7"
    ]);
    scope (exit)
        context.close();
    auto bean = cast(PlainFactoryProperties) context.getBeanFactory().getBean("plainFactoryProperties");
    assert(bean !is null);
    assert(bean.getLevel() == 7);
}
