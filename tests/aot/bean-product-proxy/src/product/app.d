/// @Bean methods whose declared return types carry advice: an interface and a class, neither a scanned component.
module product.app;

import flint.boot.autoconfigure : FlintBootApplication;
import flint.context.annotation : Bean, Configuration;
import flint.transaction.annotation : Transactional;

@safe:

/// The scanned package's application class.
@FlintBootApplication
final class ProductApplication
{
}

/// Advised through the interface: every method runs in a transaction.
@Transactional
interface Greeter
{
    /// Greets `name`.
    string greet(string name);
}

/// The implementation the factory method returns: no annotations of its own.
final class PlainGreeter : Greeter
{
    /// Greets `name`.
    string greet(string name)
    {
        return "Hello, " ~ name;
    }
}

/// Advised through the class: one transactional method.
class Counter
{
    private int count;

    /// The next value.
    @Transactional
    int next()
    {
        return ++count;
    }
}

/// Declares the products by their advised types.
@Configuration
class ProductConfiguration
{
    /// Declared as the interface.
    @Bean
    Greeter greeter()
    {
        return new PlainGreeter;
    }

    /// Declared as the class.
    @Bean
    Counter counter()
    {
        return new Counter;
    }
}
