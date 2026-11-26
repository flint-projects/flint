module property_relaxed.plain_factory;

import flint.boot.autoconfigure.condition : ConditionalOnProperty;
import flint.boot.context.properties : ConfigurationProperties;
import flint.context.annotation : Bean, Configuration;

@safe:

/// A JavaBean with no annotation of its own: only its @Bean method names a prefix.
final class PlainFactoryProperties
{
    private int level;

    /// The configured level.
    int getLevel() const
    {
        return level;
    }

    /// Set the configured level.
    void setLevel(int level)
    {
        this.level = level;
    }
}

/// Registers the plain product when proof.plain.enabled is true.
@Configuration(proxyBeanMethods: false)
@ConditionalOnProperty(prefix: "proof.plain", name: ["enabled"], havingValue: "true")
class PlainFactoryConfiguration
{
    /// The product, bound under proof.plain.
    @Bean
    @ConfigurationProperties(prefix: "proof.plain")
    PlainFactoryProperties plainFactoryProperties()
    {
        return new PlainFactoryProperties();
    }
}
