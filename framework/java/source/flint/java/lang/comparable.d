/// Java SE 21 `java.lang.Comparable`. The package module `flint.java.lang` re-exports it, so
/// `import flint.java.lang : Comparable` keeps working.
module flint.java.lang.comparable;

import flint.engine.aot.name : CanonicalName;

@safe:

/// Java's `Comparable`: a natural ordering.
@CanonicalName("flint.java.lang.Comparable")
interface Comparable(T)
{
    /// Negative, zero or positive as this is less than, equal to or greater than `other`.
    int compareTo(T other);
}
