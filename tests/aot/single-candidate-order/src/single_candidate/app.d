// The shape of Spring Boot v4.2.0's ConditionalOnSingleCandidateTests (OnBeanSingleCandidateConfiguration after the
// candidate providers), reduced to what fixes the registration order.
module single_candidate.app;

import flint.boot.autoconfigure : FlintBootApplication;
import flint.boot.autoconfigure.condition : ConditionalOnMissingBean, ConditionalOnSingleCandidate, SearchStrategy;
import flint.boot.context.properties : ClassRef;
import flint.context.annotation : Bean, Configuration;

@safe:

/// The package that Flint AOT scans.
@FlintBootApplication
final class SingleCandidateApplication
{
}

/// The candidate type.
final class Candidate
{
}

/// The bean the conditional configuration makes.
final class Consumer
{
}

/// Provides the candidates through @Bean methods.
@Configuration(proxyBeanMethods: false)
class CandidateProviders
{
    /// A candidate.
    @Bean
    Candidate alpha()
    {
        return new Candidate;
    }
}

/// Registered only when exactly one candidate exists; scanned after the providers.
@Configuration(proxyBeanMethods: false)
@ConditionalOnSingleCandidate(ClassRef("single_candidate.app.Candidate"))
class OnBeanSingleCandidateConfiguration
{
    /// The consumer.
    @Bean
    Consumer consumer()
    {
        return new Consumer;
    }
}

/// Registered unless this context itself (not a parent) defines "shared": Spring Boot's SearchStrategy.CURRENT.
@Configuration(proxyBeanMethods: false)
@ConditionalOnMissingBean(name: ["shared"], search: SearchStrategy.CURRENT)
class LocalOnlyConfiguration
{
}
