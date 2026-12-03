// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// The porter oracle's sandbox (porter rule B34; tools/porter, body.Sandboxed): a `port:oracle` replay of a body that
/// creates, opens or removes files runs in a fresh private directory, removed afterwards, so the names it samples
/// ("abc", "a-b") never land in the directory the package tests run from. Temurin records the same body in a fresh
/// directory of its own.
module flint.java.internal.oraclesandbox;

import flint.java.internal.sys.scratchdir : Scratch, enterScratch, leaveScratch;

@safe:

/// A replay's private working directory: `OracleSandbox.enter()` makes and enters it, `leave()` returns to the
/// previous working directory and removes it with its contents.
struct OracleSandbox
{
    private Scratch scratch;

    @disable this(this);

    /// Makes a fresh directory and makes it the working directory; asserts when the system refuses.
    static OracleSandbox enter() nothrow @nogc
    {
        OracleSandbox s;
        const entered = enterScratch(s.scratch);
        assert(entered, "the oracle sandbox could not make or enter a private directory");
        return s;
    }

    /// Returns to the previous working directory and removes the private one; a second call does nothing.
    void leave() nothrow @nogc
    {
        leaveScratch(scratch);
    }
}

///
unittest
{
    // entering twice nests: each leave restores the directory its enter replaced
    auto outer = OracleSandbox.enter();
    auto inner = OracleSandbox.enter();
    inner.leave();
    outer.leave();
    outer.leave(); // a second leave does nothing
}
