module property_relaxed.empty_properties_prefix_probe;

import flint.boot.autoconfigure.condition : ConditionalOnProperty;
import flint.boot.context.properties : ClassRef, ConfigurationProperties, EnableConfigurationProperties;
import flint.context.annotation : Configuration;

@safe:

/// Registers RootProperties when proof.root.enabled is true.
@Configuration(proxyBeanMethods: false)
@ConditionalOnProperty(prefix: "proof.root", name: ["enabled"], havingValue: "true")
@EnableConfigurationProperties([
    ClassRef("property_relaxed.empty_properties_prefix_probe.RootProperties")
])
final class RootPropertiesConfiguration
{
}

/// Properties bound from the root of the environment (an empty prefix).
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
