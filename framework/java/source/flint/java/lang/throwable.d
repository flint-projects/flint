// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
Java's `Throwable.addSuppressed`, `getSuppressed` and `toString` as UFCS free functions over D's `Throwable`, and the
D-only residue around them (R8, D-JDK-2). The package module `flint.java.lang` re-exports every name here.

Since cutover 2 (ADR-038), the Java throwables are compiled (flint:java-throwables): each keeps its own cause and
suppressed list and prints Java's `toString`, so these functions forward to those members. What stays here is
D-specific and has no Java counterpart:
- a throwable that isn't compiled (druntime's, or a hand class over D's `Exception`) has no suppressed slot, so its
  list rides on D's `next` chain as a hidden holder, as before the cutover;
- `collateralNext` walks D's collateral `next` chain past those holders;
- `javaClassNameOf` gives a class's Java name, `getClass().getName()`, for the contexts Spring fills with it (the
  error body's "exception" attribute, rollback-rule matching, a logged throwable's first line). Q14, 2026-12-04.

Ports `java.lang.Throwable.addSuppressed` and `java.lang.Throwable.getSuppressed` from OpenJDK 21.0.13 (R8).
Modified by the Flint authors.
+/
module flint.java.lang.throwable;

public import object : Throwable;
public import flint.java.internal.compiled.throwables : javaToString;
import flint.java.internal.compiled.throwables : ThrowableMembers;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.internal.compiled.names : JavaNamed;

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

/++
Java's `o.getClass().getName()` (Q14): the name Spring's error attributes, rollback rules and log output show. A
compiled class answers the binary name javac gave it (`java.lang.IllegalStateException`); any other class the name
`javaClassNameOf(typeid(o))` derives from its D name. Null for null.
+/
string javaClassNameOf(Object o) nothrow
{
    if (o is null)
        return null;
    if (auto named = cast(JavaNamed) o)
    {
        const name = named.javaClassName_();
        if (name !is null)
            return name;
    }
    return javaClassNameOf(typeid(o));
}

/++
A logged throwable's first line as Logback prints it (Q14): its `getClass().getName()`, then ": " and its
`getMessage()` when that isn't null. Null for null.
+/
string javaThrowableLine(Throwable t) nothrow
{
    import flint.java.internal.compiled.throwables : javaGetMessage;

    if (t is null)
        return null;
    const name = javaClassNameOf(t);
    const message = javaGetMessage(t);
    return message is null ? name : name ~ ": " ~ message;
}

/++
The Java name of a D class (Q14), for a class Flint ports or one an application declares:
- D's roots are Java's: `Throwable`, `Exception` and `Error` are `java.lang.Throwable`, `java.lang.Exception` and
  `java.lang.Error`, and D's `Object` is `java.lang.Object`;
- a class's canonical name (`flint.engine.aot.registry.canonicalClassName`) maps back by R1: the module that holds
  one type (`flint.java.lang.illegalstateexception`) is dropped, a nested class follows its outer class after `$`, a
  keyword's trailing `_` goes, and the root becomes the upstream's (`flint.web` is `org.springframework.web`,
  `flint.jackson` is `com.fasterxml.jackson`, `flint.java` is `java`);
- Flint's own runtime (`flint.engine`, `flint.os`, ...) and an application's classes keep their D names.
`type` must not be null.
+/
string javaClassNameOf(const TypeInfo_Class type) nothrow
{
    import flint.engine.aot.registry : canonicalClassName;

    if (type is typeid(Throwable))
        return "java.lang.Throwable";
    if (type is typeid(Exception))
        return "java.lang.Exception";
    if (type is typeid(Error))
        return "java.lang.Error";
    if (type is typeid(Object))
        return "java.lang.Object";
    return javaClassNameFor(canonicalClassName(type));
}

/++
The Java name for a class's fully qualified D name, by the rules of `javaClassNameOf(TypeInfo_Class)`: for a name
that only exists as text, such as a `Class`-valued annotation attribute's (`ClassRef`).
+/
string javaClassNameFor(string d) pure nothrow
{
    switch (d)
    {
    case "object.Throwable":
        return "java.lang.Throwable";
    case "object.Exception":
        return "java.lang.Exception";
    case "object.Error":
        return "java.lang.Error";
    case "object.Object":
        return "java.lang.Object";
    default:
        break;
    }
    enum prefix = "flint.";
    if (d.length <= prefix.length || d[0 .. prefix.length] != prefix)
        return d;
    string[] parts;
    size_t from = prefix.length;
    foreach (i; prefix.length .. d.length + 1)
        if (i == d.length || d[i] == '.')
        {
            parts ~= d[from .. i];
            from = i + 1;
        }
    const root = upstreamRoot(parts[0]);
    if (root is null)
        return d;
    string name = root;
    bool inClass;
    foreach (i, part; parts[1 .. $])
    {
        const index = i + 1;
        if (!inClass && index + 1 < parts.length && isLower(part)
                && lowerAscii(trimKeyword(parts[index + 1])) == trimKeyword(part))
            continue; // the module that holds one type: Java has no such package
        const segment = trimKeyword(part);
        const classPart = segment.length && segment[0] >= 'A' && segment[0] <= 'Z';
        name ~= (inClass ? "$" : ".") ~ segment;
        inClass = inClass || classPart;
    }
    return name;
}

// The Java package root for a D root under `flint.` (R1), or null for Flint's own runtime.
private string upstreamRoot(string root) pure nothrow
{
    switch (root)
    {
    case "java":
    case "javax":
    case "jakarta":
    case "reactor":
        return root;
    case "jackson":
        return "com.fasterxml.jackson";
    case "slf4j":
        return "org.slf4j";
    case "micrometer":
        return "io.micrometer";
    case "hibernate":
        return "org.hibernate";
    case "thymeleaf":
        return "org.thymeleaf";
    case "aspectj":
        return "org.aspectj";
    case "postgresql":
        return "org.postgresql";
    case "sqlite":
        return "org.sqlite";
    // Flint's own packages (policy/packages.json): no Java counterpart
    case "engine":
    case "arena":
    case "conc":
    case "config":
    case "serde":
    case "validate":
    case "log":
    case "cli":
    case "term":
    case "os":
        return null;
    default:
        return "org.springframework." ~ root;
    }
}

private string trimKeyword(string s) pure nothrow @nogc
{
    return s.length && s[$ - 1] == '_' ? s[0 .. $ - 1] : s;
}

private bool isLower(string s) pure nothrow @nogc
{
    foreach (c; s)
        if (c >= 'A' && c <= 'Z')
            return false;
    return true;
}

private string lowerAscii(string s) pure nothrow
{
    auto copy = s.dup;
    foreach (ref c; copy)
        if (c >= 'A' && c <= 'Z')
            c += 'a' - 'A';
    return copy.idup;
}
