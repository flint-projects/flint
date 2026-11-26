/// Types as an internal-leaf move leaves them: declared here, named by the public module `moved`.
module moved.internal.leaf;

import flint.engine.aot.name : CanonicalName;
import flint.stereotype : Component;

@safe:

/// A data type the generator describes.
@CanonicalName("moved.Payload")
final class Payload
{
    /// A described field.
    int level;
}

/// A scanned component.
@CanonicalName("moved.MovedService")
@Component
class MovedService
{
    /// The payload it hands out.
    Payload payload()
    {
        return new Payload;
    }
}

/// A subclass keeps its own name: @CanonicalName is not inherited.
@Component
final class DerivedService : MovedService
{
}
