module property_relaxed.empty_properties_prefix_probe;

import flint.boot.autoconfigure.condition : ConditionalOnProperty;
import flint.boot.context.properties : ClassRef, ConfigurationProperties, EnableConfigurationProperties;
import flint.context.annotation : Configuration;

@safe:

@Configuration(proxyBeanMethods: false)
@ConditionalOnProperty(prefix: "proof.root", name: ["enabled"], havingValue: "true")
@EnableConfigurationProperties([ClassRef("property_relaxed.empty_properties_prefix_probe.RootProperties")])
final class RootPropertiesConfiguration
{
}

@ConfigurationProperties
final class RootProperties
{
    private string name;

    string getName() const
    {
        return name;
    }

    void setName(string name)
    {
        this.name = name;
    }
}
