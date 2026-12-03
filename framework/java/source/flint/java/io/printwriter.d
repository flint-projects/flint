/// Java SE 21 `java.io.PrintWriter`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : PrintWriter` keeps working.
module flint.java.io.printwriter;

import flint.engine.aot.name : CanonicalName;
import flint.java.io.bufferedwriter : BufferedWriter;
import flint.java.io.internal.charsets : inheritedCharset;
import flint.java.io.ioexception : IOException;
import flint.java.io.outputstream : OutputStream;
import flint.java.io.outputstreamwriter : OutputStreamWriter;
import flint.java.io.writer : Writer;
import flint.java.nio.charset : Charset;

@safe:

/++
Java's `PrintWriter`: formatted text over a `Writer` or an `OutputStream`.

A checked write, flush or close failure is recorded in the error state instead of escaping, as Java's methods do.
Flint has no per-thread interrupt flag, so an `InterruptedIOException` is recorded there too (D-IO-2).
+/
@CanonicalName("flint.java.io.PrintWriter")
class PrintWriter : Writer
{
    /// Java's protected `out`: the target, cleared by a successful close. `out` is a D keyword.
    protected Writer out_;
    private bool autoFlush_;
    private bool trouble_;
    private OutputStream psOut_;

    /// A print writer over `target`, without automatic flushing. A null writer is rejected.
    this(Writer target)
    {
        this(target, false);
    }

    /// A print writer over `target`; `autoFlush` flushes after every `println`.
    this(Writer target, bool autoFlush)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (target is null)
            throw new NullPointerException("out");
        out_ = target;
        autoFlush_ = autoFlush;
    }

    /// A print writer over `output`, without automatic flushing. A null stream is rejected.
    this(OutputStream output)
    {
        this(output, false);
    }

    /// A print writer over `output`; `autoFlush` flushes after every `println`. As Java's constructor does, the
    /// encoded text is buffered in a `BufferedWriter` around an `OutputStreamWriter` in the sink's charset when the
    /// sink is a `PrintStream`, or UTF-8 otherwise. A null stream is rejected.
    this(OutputStream output, bool autoFlush)
    {
        this(output, autoFlush, inheritedCharset(output));
    }

    /// A print writer over `output` in `charset`; `autoFlush` flushes after every `println`. A null stream, or a
    /// charset that names none, is rejected. The encoded text is buffered in a `BufferedWriter`, as Java buffers it.
    this(OutputStream output, bool autoFlush, Charset charset)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (output is null)
            throw new NullPointerException("out");
        out_ = new BufferedWriter(new OutputStreamWriter(output, charset));
        autoFlush_ = autoFlush;
        psOut_ = output;
    }

    alias write = Writer.write;

    override void write(scope const(char)[] text)
    {
        if (out_ is null)
        {
            trouble_ = true;
            return;
        }
        try
            out_.write(text);
        catch (IOException)
            trouble_ = true;
    }

    override void write(scope const(char)[] text, int off, int len)
    {
        if (out_ is null)
        {
            trouble_ = true;
            return;
        }
        try
            out_.write(text, off, len);
        catch (IOException)
            trouble_ = true;
    }

    override void write(scope const(wchar)[] text, int off, int len)
    {
        if (out_ is null)
        {
            trouble_ = true;
            return;
        }
        try
            out_.write(text, off, len);
        catch (IOException)
            trouble_ = true;
    }

    override void write(dchar c)
    {
        if (out_ is null)
        {
            trouble_ = true;
            return;
        }
        try
            out_.write(c);
        catch (IOException)
            trouble_ = true;
    }

    /// Java's `print(String)`.
    void print(scope const(char)[] text)
    {
        write(text);
    }

    /// Java's `print(char[])`: one UTF-16 unit array; a null array is empty (R26).
    void print(scope const(wchar)[] text)
    {
        write(text);
    }

    /// Java's `print(char)`: one UTF-16 code unit through the single-character write (R14).
    void print(C)(C c) if (is(C == wchar))
    {
        write(cast(dchar) c);
    }

    /// Java's `print` of any value: `String.valueOf(value)`.
    void print(T)(T value) if (!is(T : const(char)[]) && !is(T : const(wchar)[]) && !is(T == wchar))
    {
        import flint.java.lang.string : valueOf;

        write(valueOf(value));
    }

    /// Java's `println()`: the platform line separator.
    void println()
    {
        newLine();
    }

    /// Java's `println(String)`.
    void println(scope const(char)[] text)
    {
        print(text);
        newLine();
    }

    /// Java's `println(char[])`; a null array is empty (R26).
    void println(scope const(wchar)[] text)
    {
        print(text);
        newLine();
    }

    /// Java's `println` of any value.
    void println(T)(T value) if (!is(T : const(char)[]) && !is(T : const(wchar)[]))
    {
        print(value);
        newLine();
    }

    /// Java's `printf(String, Object...)`: `format`.
    PrintWriter printf(Args...)(string format, Args args)
    {
        return this.format(format, args);
    }

    /// Java's `format(String, Object...)`: write `String.format(format, args...)` and return this writer. There is no
    /// `Locale`, so the root locale's separators apply (R7); a checked sink failure is recorded as Java's does.
    PrintWriter format(Args...)(string format, Args args)
    {
        import flint.java.lang.string : String;

        print(String.format(format, args));
        return this;
    }

    private void newLine()
    {
        import flint.java.lang.system : System;

        if (out_ is null)
        {
            trouble_ = true;
            return;
        }
        try
        {
            out_.write(System.lineSeparator());
            if (autoFlush_)
                out_.flush();
        }
        catch (IOException)
            trouble_ = true;
    }

    /// Java's `append(CharSequence)`.
    override PrintWriter append(scope const(char)[] text)
    {
        write(text);
        return this;
    }

    /// Java's `append(char)`: one UTF-16 code unit through the single-character write (R14).
    override PrintWriter append(wchar c)
    {
        write(cast(dchar) c);
        return this;
    }

    /// Java's `checkError`: flush while open, then this writer's, a nested writer's or the wrapped print stream's
    /// error.
    bool checkError()
    {
        if (out_ !is null)
            flush();
        const nested = out_ is null ? -1 : out_.nestedCheckError();
        if (nested >= 0)
            return nested != 0;
        const streamError = psOut_ is null ? -1 : psOut_.wrappedStreamError();
        if (streamError >= 0)
            return streamError != 0;
        return trouble_;
    }

    override protected int nestedCheckError()
    {
        return checkError() ? 1 : 0;
    }

    /// Java's protected `setError`.
    protected void setError()
    {
        trouble_ = true;
    }

    /// Java's protected `clearError`.
    protected void clearError()
    {
        trouble_ = false;
    }

    override void flush()
    {
        if (out_ is null)
        {
            trouble_ = true;
            return;
        }
        try
            out_.flush();
        catch (IOException)
            trouble_ = true;
    }

    override void close()
    {
        if (out_ is null)
            return;
        try
        {
            out_.close();
            out_ = null;
        }
        catch (IOException)
            trouble_ = true;
    }
}
