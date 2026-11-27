// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
Java's `Throwable.addSuppressed` and `getSuppressed` on the native D throwable hierarchy (R8, D-JDK-2), as UFCS
free functions over D's `Throwable`. Each throwable's own list rides on D's `next` chain as a hidden holder (see
`flint.java.lang.runtimeexception`); `collateralNext` walks that chain past the holders. The package module
`flint.java.lang` re-exports every name here.

Ports `java.lang.Throwable.addSuppressed` and `java.lang.Throwable.getSuppressed` from OpenJDK 21.0.13 (R8).
Modified by the Flint authors.
+/
module flint.java.lang.throwable;

public import object : Throwable;
public import flint.java.lang.runtimeexception : collateralNext;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.runtimeexception : IllegalArgumentException, SuppressedHolder, attachHolder,
    holderOf, javaToString;

@safe:

/++
Java's `Throwable.addSuppressed` (R8, D-JDK-2): appends to the throwable's own suppressed list, duplicates included.
Throws only where Java does: `NullPointerException("Cannot suppress a null exception.")`, and
`IllegalArgumentException("Self-suppression not permitted")` with the throwable as its cause. Nothing is recorded
after `RuntimeException`'s four-argument constructor with `enableSuppression` false.
+/
void addSuppressed(Throwable primary, Throwable suppressed)
{
    if (primary is null)
        throw new NullPointerException();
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
        if (!holder.disabled)
            append(holder, suppressed);
    }
}

// Records `suppressed` in `holder`, and its Java-style `Suppressed:` line in the message druntime prints.
private void append(SuppressedHolder holder, Throwable suppressed) pure nothrow
{
    holder.entries ~= suppressed;
    holder.msg = (holder.msg.length ? holder.msg ~ "\n" : "") ~ "Suppressed: " ~ javaToString(suppressed);
}

/// Java's `Throwable.getSuppressed` (R8, D-JDK-2): a copy of the throwable's own suppressed list, null when empty.
Throwable[] getSuppressed(Throwable primary)
{
    if (primary is null)
        throw new NullPointerException();
    synchronized (typeid(SuppressedHolder))
    {
        auto holder = holderOf(primary);
        return holder is null ? null : holder.entries.dup;
    }
}
