/// A scanned component whose advised method is declared in an ancestor outside the sources.
module inherit.app;

import extbase.base : ExternalBase;
import flint.boot.autoconfigure : FlintBootApplication;
import flint.stereotype : Component;

@safe:

/// The scanned package's application class.
@FlintBootApplication
final class InheritApplication
{
}

/// Inherits ExternalBase.inheritedWork, which is advised.
@Component
class Inheritor : ExternalBase
{
    /// Its own method, not advised.
    int ownWork()
    {
        return 7;
    }
}
