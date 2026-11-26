module property_relaxed.empty_properties_prefix_probe_test;

import flint.boot : FlintApplication, WebApplicationType;
import flint.boot.context.properties : ClassRef;
import property_relaxed.empty_properties_prefix_probe : RootProperties;

@safe:

@("loadShouldBind")
unittest
{
    auto app = new FlintApplication(ClassRef("property_relaxed.app.PropertyRelaxedApplication"));
    app.setWebApplicationType(WebApplicationType.NONE);
    app.setOutput((string) {});
    auto context = app.run([
        "--flint.boot.enableautoconfiguration=false", "--proof.root.enabled=true", "--name=foo"
    ]);
    scope (exit)
        context.close();

    auto factory = context.getBeanFactory();
    auto bean = cast(RootProperties) factory.getBean("property_relaxed.empty_properties_prefix_probe.RootProperties");
    assert(bean !is null, "the empty-prefix properties bean must register under its type name");
    assert(bean.getName() == "foo", "the empty prefix must bind the root name");
}
