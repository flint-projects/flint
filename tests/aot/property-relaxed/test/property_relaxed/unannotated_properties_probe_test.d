module property_relaxed.unannotated_properties_probe_test;

import flint.boot : FlintApplication, WebApplicationType;
import flint.boot.context.properties : ClassRef;
import flint.engine.aot.registry : canonicalClassName;

@safe:

@("typeWithNoAnnotationShouldFail")
unittest
{
    auto app = new FlintApplication(ClassRef("property_relaxed.app.PropertyRelaxedApplication"));
    app.setWebApplicationType(WebApplicationType.NONE);
    app.setOutput((string) {});
    try
    {
        auto context = app.run([
            "--flint.boot.enableautoconfiguration=false", "--proof.invalid.enabled=true"
        ]);
        context.close();
        assert(false, "the enabled unannotated type must fail registration");
    }
    catch (Exception e)
    {
        // IllegalStateException is declared in a leaf; it keeps its Java-facing name (@CanonicalName).
        assert(canonicalClassName(typeid(e)) == "flint.java.lang.IllegalStateException", typeid(e).name);
        assert(e.msg == "No ConfigurationProperties annotation found on  "
                ~ "'property_relaxed.unannotated_properties_probe.UnannotatedProperties'.", e.msg);
    }
}

@("an unannotated type listed by a disabled configuration registers nothing and does not fail")
unittest
{
    auto app = new FlintApplication(ClassRef("property_relaxed.app.PropertyRelaxedApplication"));
    app.setWebApplicationType(WebApplicationType.NONE);
    app.setOutput((string) {});
    auto context = app.run(["--flint.boot.enableautoconfiguration=false"]);
    scope (exit)
        context.close();
    assert(!context.containsLocalBean("property_relaxed.unannotated_properties_probe.UnannotatedProperties"));
}
