// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// R8's shared null check for porter-translated bodies (rulebook B22): where Java dereferences a `null` class
/// reference, the generated code tests the reference and calls this cold helper, so every check site stays a compare
/// and a call and no `null` dereference ever crashes the process.
module flint.java.internal.nullcheck;

import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

/// Throws `NullPointerException`, as Java does at the dereference.
pragma(inline, false) noreturn throwNullPointerException() pure
{
    throw new NullPointerException();
}

///
unittest
{
    import std.exception : collectException;

    Object reference;
    auto thrown = collectException(() {
        if (reference is null)
            throwNullPointerException();
    }());
    assert(thrown !is null && typeid(thrown) is typeid(NullPointerException));
}
