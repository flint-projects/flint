/// Java SE 21 `java.lang.Iterable`. The package module `flint.java.lang` re-exports it, so
/// `import flint.java.lang : Iterable` keeps working.
module flint.java.lang.iterable;

import flint.engine.aot.name : CanonicalName;
import flint.java.lang.nullpointerexception : NullPointerException;

// Module scope: a template-scoped import breaks -i builds (forward references).
import flint.java.util.function_.consumer : Consumer;
import flint.java.util.iterator : Iterator;

@safe:

/// Reject a null action passed to `Iterable.forEach`.
pragma(inline, false) package(flint.java) noreturn throwIterableNullAction() pure
{
    throw new NullPointerException();
}

/// Java's `Iterable`: a source of an `Iterator`, usable in `foreach`.
@CanonicalName("flint.java.lang.Iterable")
interface Iterable(T)
{

    /// An iterator over the elements.
    Iterator!T iterator();

    /// Call `action` for each element, in iteration order (R9 delegate overload).
    void forEach(void delegate(T) @safe action);

    /// Call `action` for each element, in iteration order (`java.lang.Iterable.forEach`).
    void forEach(Consumer!T action);

    /// `foreach (e; iterable)`.
    int opApply(scope int delegate(T) @safe dg);

    /// Default `forEach` implementations over `opApply` (R3).
    mixin template Defaults(Element = T, alias Action = Consumer!T, alias rejectNull = throwIterableNullAction)
    {
        override void forEach(void delegate(Element) @safe action)
        {
            if (action is null)
                rejectNull();
            foreach (element; this)
                action(element);
        }

        override void forEach(Action action)
        {
            if (action is null)
                rejectNull();
            foreach (element; this)
                action.accept(element);
        }
    }
}
