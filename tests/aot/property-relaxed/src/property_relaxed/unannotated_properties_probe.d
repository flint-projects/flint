module property_relaxed.unannotated_properties_probe;

import flint.boot.autoconfigure.condition : ConditionalOnProperty;
import flint.boot.context.properties : ClassRef, EnableConfigurationProperties;
import flint.context.annotation : Configuration;

@safe:

/// Lists a class without @ConfigurationProperties when proof.invalid.enabled is true.
@Configuration(proxyBeanMethods: false)
@ConditionalOnProperty(prefix: "proof.invalid", name: ["enabled"], havingValue: "true")
@EnableConfigurationProperties([
    ClassRef("property_relaxed.unannotated_properties_probe.UnannotatedProperties")
])
 /// A plain class that Boot refuses to register as configuration properties.
final class UnannotatedPropertiesConfiguration
{
}

/// A plain class that Boot refuses to register as configuration properties.
final class UnannotatedProperties
{
}
