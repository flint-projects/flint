module property_relaxed.factory_properties_probe;

import flint.boot.autoconfigure.condition : ConditionalOnProperty;
import flint.boot.context.properties : ConfigurationProperties;
import flint.context.annotation : Bean, Configuration;
import property_relaxed.binding : NamedPrefixProperties;

@safe:

/// Defines an @Bean whose method prefix overrides the product class's own.
@Configuration(proxyBeanMethods: false)
@ConditionalOnProperty(prefix: "proof.factory", name: ["enabled"], havingValue: "true")
class FactoryPropertiesProbe
{
    /// The product, bound under proof.factory rather than proof.named.
    @Bean
    @ConfigurationProperties("proof.factory")
    NamedPrefixProperties factoryProperties()
    {
        return new NamedPrefixProperties();
    }
}
