// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
Java's `Throwable.addSuppressed`, `getSuppressed` and `toString` as UFCS free functions over D's `Throwable`, and the
D-only residue around them (R8, D-JDK-2). The package module `flint.java.lang` re-exports every name here.

Since cutover 2 (ADR-038), the Java throwables are compiled (flint:java-throwables): each keeps its own cause and
suppressed list and prints Java's `toString`, so these functions forward to those members. What stays here is
D-specific and has no Java counterpart:
- a throwable that isn't compiled (druntime's, or a hand class over D's `Exception`) has no suppressed slot, so its
  list rides on D's `next` chain as a hidden holder, as before the cutover;
- `collateralNext` walks D's collateral `next` chain past those holders.

Ports `java.lang.Throwable.addSuppressed` and `java.lang.Throwable.getSuppressed` from OpenJDK 21.0.13 (R8).
Modified by the Flint authors.
+/
module flint.java.lang.throwable;

public import object : Throwable;
public import flint.java.internal.compiled.throwables : javaToString;
import flint.java.internal.compiled.throwables : ThrowableMembers;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;

@safe:

/++
Java's `Throwable.addSuppressed` (R8, D-JDK-2): appends to the throwable's own suppressed list, duplicates included.
A compiled throwable records it in its own list; any other D throwable in a holder on its `next` chain. Throws only
where Java does: `NullPointerException("Cannot suppress a null exception.")`, and
`IllegalArgumentException("Self-suppression not permitted")` with the throwable as its cause.
+/
void addSuppressed(Throwable primary, Throwable suppressed)
{
    if (primary is null)
        throw new NullPointerException();
    if (auto compiled = cast(ThrowableMembers) primary)
        return compiled.addSuppressed(suppressed);
    if (primary is suppressed)
        throw new IllegalArgumentException("Self-suppression not permitted", suppressed);
    if (suppressed is null)
        throw new NullPointerException("Cannot suppress a null exception.");
    // Java's addSuppressed is synchronized on the receiver; one monitor also guards the chain links.
    synchronized (typeid(SuppressedHolder))
    {
        auto holder = holderOf(primary);
        if (holder is null)
            holder = attachHolder(primary);
        append(holder, suppressed);
    }
}

// Records `suppressed` in `holder`, and its Java-style `Suppressed:` line in the message druntime prints.
private void append(SuppressedHolder holder, Throwable suppressed)
{
    holder.entries ~= suppressed;
    holder.msg = (holder.msg.length ? holder.msg ~ "\n" : "") ~ "Suppressed: " ~ javaToString(suppressed);
}

/// Java's `Throwable.getSuppressed` (R8, D-JDK-2): a copy of the throwable's own suppressed list, null when empty.
Throwable[] getSuppressed(Throwable primary)
{
    if (primary is null)
        throw new NullPointerException();
    if (auto compiled = cast(ThrowableMembers) primary)
    {
        auto list = compiled.getSuppressed();
        return list.length ? list : null;
    }
    synchronized (typeid(SuppressedHolder))
    {
        auto holder = holderOf(primary);
        return holder is null ? null : holder.entries.dup;
    }
}

/++
The suppressed list of a throwable that isn't compiled (D-JDK-2). D's `Throwable` has no slot for it, so the list
rides on D's `next` chain as this holder, linked directly after the throwable it belongs to. druntime still appends
the collateral exceptions of unwinding after it. It is never thrown, and `collateralNext` steps over it. Its message
is the Java-style `Suppressed:` lines, so druntime's uncaught-exception printout, which walks `next`, shows them.
+/
private final class SuppressedHolder : Exception
{
    Throwable owner;
    Throwable[] entries;

    this(Throwable owner) pure nothrow @nogc
    {
        super(null, null, 0); // no file or line: druntime prints only the Suppressed: lines
        this.owner = owner;
    }
}

// A new holder for `t`, linked directly after it ahead of any collateral exceptions.
private SuppressedHolder attachHolder(Throwable t) pure nothrow
{
    auto holder = new SuppressedHolder(t);
    holder.next = t.next;
    t.next = holder;
    return holder;
}

// The holder after `t` that carries `t`'s own list, or null.
private SuppressedHolder holderOf(Throwable t) pure nothrow @nogc
{
    auto holder = cast(SuppressedHolder) t.next;
    return holder !is null && holder.owner is t ? holder : null;
}

/// The next throwable on D's collateral `next` chain after `t`, stepping over the suppressed-list holders of
/// throwables that aren't compiled. Framework code that walks `next` uses this, not `next` itself (D-JDK-2).
Throwable collateralNext(Throwable t) pure nothrow @nogc
{
    auto next = t.next;
    while (next !is null && cast(SuppressedHolder) next !is null)
        next = next.next;
    return next;
}
