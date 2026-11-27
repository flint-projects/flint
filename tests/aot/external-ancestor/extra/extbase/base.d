/// An ancestor outside the application's sources, reached only through an import path.
module extbase.base;

import flint.transaction.annotation : Transactional;

@safe:

/// Declares the advised method its subclass inherits.
class ExternalBase
{
    /// Runs in a transaction; declared here, inherited by the subclass.
    @Transactional
    int inheritedWork(int value)
    {
        return value + 1;
    }
}
