// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/** Java's Throwable.addSuppressed and getSuppressed on every throwable, through a holder on D's chain (D-JDK-2). */
module flint.java.throwable_suppression_test;

import flint.java.io : IOException;
import flint.java.lang : IllegalArgumentException, IllegalStateException, NullPointerException,
    RuntimeException, collateralNext, javaToString;
import flint.java.lang.throwable : addSuppressed, getSuppressed;

@safe:

private final class Disabled : RuntimeException
{
    this(string message) pure nothrow
    {
        super(message, null, false, true);
    }
}

@("each throwable keeps its own suppressed list in insertion order, duplicates included")
unittest
{
    auto primary = new RuntimeException("primary");
    auto first = new IOException("first");
    auto second = new IllegalStateException("second");
    assert(primary.getSuppressed() is null);
    primary.addSuppressed(first);
    primary.addSuppressed(second);
    primary.addSuppressed(first);
    assert(primary.getSuppressed() == [cast(Throwable) first, second, first]);
    auto copy = primary.getSuppressed();
    copy[0] = second;
    assert(primary.getSuppressed()[0] is first);
    // The suppressed throwables themselves stay off the chain.
    assert(collateralNext(primary) is null && first.next is null && second.next is null);
}

@("nested suppression stays nested on every kind of throwable, D's own included")
unittest
{
    auto a = new Exception("a");
    auto b = new IOException("b");
    auto c = new Error("c");
    auto d = new IllegalStateException("d");
    b.addSuppressed(c);
    a.addSuppressed(b);
    a.addSuppressed(d);
    assert(a.getSuppressed() == [cast(Throwable) b, d]);
    assert(b.getSuppressed() == [cast(Throwable) c]);
    assert(c.getSuppressed() is null && d.getSuppressed() is null);
    // Mutual suppression, as Java allows.
    c.addSuppressed(a);
    assert(c.getSuppressed() == [cast(Throwable) a] && a.getSuppressed() == [cast(Throwable) b, d]);
}

@("self-suppression and null throw as in Java; nothing else does")
unittest
{
    auto primary = new IOException("primary");
    IllegalArgumentException self;
    try
        primary.addSuppressed(primary);
    catch (IllegalArgumentException e)
        self = e;
    assert(self !is null && self.getMessage() == "Self-suppression not permitted" && self.getCause() is primary);
    NullPointerException missing;
    try
        primary.addSuppressed(null);
    catch (NullPointerException e)
        missing = e;
    assert(missing !is null && missing.getMessage() == "Cannot suppress a null exception.");
    Throwable none;
    bool threw;
    try
        none.addSuppressed(primary);
    catch (NullPointerException)
        threw = true;
    assert(threw && primary.getSuppressed() is null && primary.next is null);
}

@("the four-argument constructor with enableSuppression false records nothing")
unittest
{
    auto disabled = new Disabled("quiet");
    disabled.addSuppressed(new RuntimeException("dropped"));
    assert(disabled.getSuppressed() is null && collateralNext(disabled) is null);
}

@("the holder never reaches user code: the cause, the collateral chain and getSuppressed skip it")
unittest
{
    auto cause = new IOException("cause");
    auto primary = new RuntimeException("primary", cause);
    auto suppressed = new RuntimeException("suppressed");
    primary.addSuppressed(suppressed);
    assert(primary.getCause() is cause);
    assert(collateralNext(primary) is null);
    foreach (entry; primary.getSuppressed())
        assert(entry is suppressed);
}

@("collateral exceptions of unwinding follow the holder and keep their order")
unittest
{
    auto primary = new RuntimeException("primary");
    auto suppressed = new IOException("suppressed");
    primary.addSuppressed(suppressed);
    auto collateral = new IllegalStateException("collateral");
    Throwable caught;
    try
    {
        try
            throw primary;
        finally
            throw collateral;
    }
    catch (RuntimeException e)
        caught = e;
    assert(caught is primary);
    assert(collateralNext(primary) is collateral && collateralNext(collateral) is null);
    assert(primary.getSuppressed() == [cast(Throwable) suppressed]);
    // A later suppression on the primary joins its own list, not the collateral one.
    auto later = new IOException("later");
    primary.addSuppressed(later);
    assert(primary.getSuppressed() == [cast(Throwable) suppressed, later] && collateral.getSuppressed() is null);
}

@("druntime's uncaught-exception printout, which walks next, shows Java-style Suppressed: lines")
unittest
{
    // only a throwable that isn't compiled keeps its list in a holder on next; a compiled one (RuntimeException
    // since ADR-038 cutover 2) keeps it in its own field
    auto primary = new Exception("primary");
    auto first = new IOException("first");
    auto second = new IllegalStateException("second");
    primary.addSuppressed(first);
    primary.addSuppressed(second);
    // formatThrowable prints each throwable on the chain with toString; the holder's text is its message.
    const holder = primary.next;
    assert(holder !is null && holder.file is null && holder.info is null);
    assert(holder.msg == "Suppressed: " ~ javaToString(first) ~ "\nSuppressed: " ~ javaToString(second));
}
