/// Java SE 21 `java.io.FileInputStream`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : FileInputStream` keeps working.
module flint.java.io.fileinputstream;

import flint.engine.aot.name : CanonicalName;
import flint.java.io.bytearrayinputstream : ByteArrayInputStream;
import flint.java.io.file : File;
import flint.java.io.filenotfoundexception : FileNotFoundException;

@safe:

/// An `InputStream` over a file's bytes, read at construction.
@CanonicalName("flint.java.io.FileInputStream")
class FileInputStream : ByteArrayInputStream
{
    /// Open `file`. Throws `FileNotFoundException` when it is missing, not a regular file, or cannot be read.
    this(File file)
    {
        import flint.engine.aot.host : describe, FileError, readFile;

        if (!file.isFile())
            throw new FileNotFoundException(file.getPath() ~ " (No such file or directory)");
        FileError error;
        auto bytes = readFile(file.getPath(), error);
        if (bytes is null)
            throw new FileNotFoundException(file.getPath() ~ " (" ~ describe(error) ~ ")");
        super(bytes);
    }
}
