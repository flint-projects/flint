module property_relaxed.factory_properties_probe;

import flint.boot.autoconfigure.condition : ConditionalOnProperty;
import flint.boot.context.properties : ConfigurationProperties;
import flint.context.annotation : Bean, Configuration;
import property_relaxed.binding : NamedPrefixProperties;

@safe:

@Configuration(proxyBeanMethods: false)
@ConditionalOnProperty(prefix: "proof.factory", name: ["enabled"], havingValue: "true")
class FactoryPropertiesProbe
{
    @Bean
    @ConfigurationProperties("proof.factory")
    NamedPrefixProperties factoryProperties()
    {
        return new NamedPrefixProperties();
    }
}
