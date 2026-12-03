/// Java SE 21 `java.io.File`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : File` keeps working.
module flint.java.io.file;

import flint.engine.aot.name : CanonicalName;
import flint.java.io.internal.checks : rejectNullIoArgument;

@safe:

private dchar nextPathCodePoint(scope const(char)[] text, size_t index, out size_t width) pure nothrow @nogc
{
    dchar c = text[index];
    width = 1;
    if (c >= 0x80)
    {
        if ((c & 0xE0) == 0xC0 && index + 1 < text.length)
        {
            c = ((c & 0x1F) << 6) | (text[index + 1] & 0x3F);
            width = 2;
        }
        else if ((c & 0xF0) == 0xE0 && index + 2 < text.length)
        {
            c = ((c & 0x0F) << 12) | ((text[index + 1] & 0x3F) << 6) | (text[index + 2] & 0x3F);
            width = 3;
        }
        else if ((c & 0xF8) == 0xF0 && index + 3 < text.length)
        {
            c = ((c & 0x07) << 18) | ((text[index + 1] & 0x3F) << 12) | (
                    (text[index + 2] & 0x3F) << 6) | (text[index + 3] & 0x3F);
            width = 4;
        }
    }
    return c;
}

private int comparePathnames(scope const(char)[] left, scope const(char)[] right) pure nothrow @nogc
{
    size_t i;
    size_t j;
    while (i < left.length && j < right.length)
    {
        size_t leftWidth;
        size_t rightWidth;
        const a = nextPathCodePoint(left, i, leftWidth);
        const b = nextPathCodePoint(right, j, rightWidth);
        if (a != b)
        {
            const aHigh = a >= 0x10000 ? cast(int)(0xD800 + ((a - 0x10000) >> 10)) : cast(int) a;
            const bHigh = b >= 0x10000 ? cast(int)(0xD800 + ((b - 0x10000) >> 10)) : cast(int) b;
            if (aHigh != bHigh)
                return aHigh < bHigh ? -1 : 1;
            if (a < 0x10000 || b < 0x10000)
                return 0;
            const aLow = cast(int)(0xDC00 + ((a - 0x10000) & 0x3FF));
            const bLow = cast(int)(0xDC00 + ((b - 0x10000) & 0x3FF));
            return aLow < bLow ? -1 : aLow > bLow ? 1 : 0;
        }
        i += leftWidth;
        j += rightWidth;
    }
    return i < left.length ? 1 : j < right.length ? -1 : 0;
}

/// Java's `UnixFileSystem.normalize`: collapse runs of `/` and drop a trailing `/`, except for the root.
private string normalizePathname(string pathname) pure nothrow
{
    size_t length;
    char previous = '\0';
    foreach (const char c; pathname)
    {
        if (previous == '/' && c == '/')
            continue;
        length++;
        previous = c;
    }
    if (length > 1 && previous == '/')
        length--;
    if (length == pathname.length)
        return pathname;

    char[] normalized = new char[pathname.length];
    size_t index;
    previous = '\0';
    foreach (const char c; pathname)
    {
        if (previous == '/' && c == '/')
            continue;
        normalized[index++] = c;
        previous = c;
    }
    return normalized[0 .. length].idup;
}

/// Java's `UnixFileSystem.resolve(parent, child)`: `child` under `parent`, keeping a rooted child in place.
private string resolvePathname(string parent, string child) pure nothrow
{
    if (child.length == 0)
        return parent;
    if (child[0] == '/')
    {
        if (parent == "/")
            return child;
        return trimSeparator(parent ~ child);
    }
    return trimSeparator(parent == "/" ? parent ~ child : parent ~ "/" ~ child);
}

/// Java's `UnixFileSystem.trimSeparator`: drop one trailing `/`, never from the root.
private string trimSeparator(string path) pure nothrow @nogc
{
    return path.length > 1 && path[$ - 1] == '/' ? path[0 .. $ - 1] : path;
}

/// Java's `File`: a filesystem path.
@CanonicalName("flint.java.io.File")
class File
{
    private string path_;

    /// The file at `pathname`.
    this(string pathname) pure nothrow
    {
        path_ = normalizePathname(pathname);
    }

    /// The file `child` inside `parent`; a null parent leaves `child` bare, an empty one uses the root.
    this(string parent, string child) pure nothrow
    {
        const normalizedChild = normalizePathname(child);
        if (parent is null)
            path_ = normalizedChild;
        else if (parent.length == 0)
            path_ = resolvePathname("/", normalizedChild);
        else
            path_ = resolvePathname(normalizePathname(parent), normalizedChild);
    }

    /// The file `child` inside the already normalized `parent`.
    this(File parent, string child) pure nothrow
    {
        const normalizedChild = normalizePathname(child);
        if (parent is null)
            path_ = normalizedChild;
        else if (parent.path_.length == 0)
            path_ = resolvePathname("/", normalizedChild);
        else
            path_ = resolvePathname(parent.path_, normalizedChild);
    }

    /// The normalized pathname.
    string getPath() const pure nothrow @nogc
    {
        return path_;
    }

    /// The last path component.
    string getName() const pure nothrow @nogc
    {
        size_t start;
        foreach (i, c; path_)
            if (c == '/')
                start = i + 1;
        return path_[start .. $];
    }

    /// The parent path, or null.
    string getParent() const pure nothrow @nogc
    {
        size_t end = path_.length;
        while (end > 0 && path_[end - 1] != '/')
            end--;
        if (end == 0)
            return null;
        if (end == 1)
            return path_.length == 1 ? null : "/";
        return path_[0 .. end - 1];
    }

    /// Whether `other` is a `File` with the same pathname.
    bool equals(Object other)
    {
        import flint.engine.aot.objects : objectToString;

        return other is this || (other !is null && File.classinfo.isBaseOf(other.classinfo)
                && path_ == objectToString(other));
    }

    /// Java's `String.hashCode` of the pathname.
    int hashCode() const pure nothrow @nogc
    {
        import flint.java.lang.string : stringHashCode;

        return stringHashCode(path_);
    }

    /// Java's pathname order: the pathname strings compared by UTF-16 code unit.
    int compareTo(File other) pure
    {
        if (other is null)
            rejectNullIoArgument();
        return comparePathnames(path_, other.path_);
    }

    /// `==` through an `Object` reference calls `equals`.
    override bool opEquals(Object other)
    {
        return equals(other);
    }

    /// `==` between two `File` values compares pathnames.
    bool opEquals(File other)
    {
        return this is other || (other !is null && path_ == other.path_);
    }

    /// Associative arrays hash the pathname.
    override size_t toHash() @safe nothrow
    {
        return cast(size_t) cast(uint) hashCode();
    }

    /// `<` orders by `compareTo`; an unrelated object is unordered.
    override int opCmp(Object other)
    {
        import flint.engine.aot.objects : objectToString;

        if (other is null || !File.classinfo.isBaseOf(other.classinfo))
            return 0;
        return comparePathnames(path_, objectToString(other));
    }

    /// The absolute path.
    string getAbsolutePath() const
    {
        import flint.engine.aot.host : absolutePath, currentDirectory;

        if (path_.length == 0)
        {
            const working = currentDirectory();
            return working is null ? "" : working;
        }
        return absolutePath(path_);
    }

    /// Whether the path exists.
    bool exists() const
    {
        import flint.engine.aot.host : fileFacts;

        return fileFacts(path_).exists;
    }

    /// Whether the path is a regular file.
    bool isFile() const
    {
        import flint.engine.aot.host : fileFacts;

        return fileFacts(path_).regular;
    }

    /// Whether the path is a directory.
    bool isDirectory() const
    {
        import flint.engine.aot.host : fileFacts;

        return fileFacts(path_).directory;
    }

    /// Whether the file can be read: it exists. (D offers no portable access check without opening the file.)
    bool canRead() const
    {
        return exists();
    }

    /// The size in bytes, as Java's `File.length` reports the native `stat` size for every existing path including a
    /// directory; 0 when it does not exist.
    long length() const
    {
        import flint.engine.aot.host : fileFacts;

        const facts = fileFacts(path_);
        return facts.exists ? facts.size : 0;
    }

    /// Milliseconds since the epoch of the last modification, truncated to milliseconds as Java's `stat` conversion
    /// does; 0 when it does not exist.
    long lastModified() const
    {
        import flint.engine.aot.host : fileFacts;

        const facts = fileFacts(path_);
        if (!facts.exists)
            return 0;
        // `modifiedTicks` is 100 ns ticks with the `timespec` fields' floor semantics, so split it by floor: Java's
        // `st_mtime * 1000 + st_mtim_nsec / 1_000_000` keeps a pre-epoch time's sub-second nanoseconds.
        long seconds = facts.modifiedTicks / 10_000_000;
        long remainder = facts.modifiedTicks % 10_000_000;
        if (remainder < 0)
        {
            --seconds;
            remainder += 10_000_000;
        }
        return seconds * 1000 + remainder / 10_000;
    }

    /// The path.
    override string toString() const
    {
        return getPath();
    }
}
