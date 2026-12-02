/// Java's `java.lang.AutoCloseable` as its own leaf, so `Closeable` and other resource types link none of the
/// `flint.java.lang` aggregate. The package module `flint.java.lang` re-exports it, so
/// `import flint.java.lang : AutoCloseable` keeps working.
module flint.java.lang.autocloseable;

@safe:

/// Java's `AutoCloseable`: a resource released by `close`.
interface AutoCloseable
{
    /// Release the resource.
    void close();
}
