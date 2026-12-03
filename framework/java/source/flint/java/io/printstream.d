/// Java SE 21 `java.io.PrintStream`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : PrintStream` keeps working.
module flint.java.io.printstream;

import flint.engine.aot.name : CanonicalName;
import flint.java.io.bufferedwriter : BufferedWriter;
import flint.java.io.filteroutputstream : FilterOutputStream;
import flint.java.io.internal.charsets : inheritedCharset;
import flint.java.io.internal.text : utf16ToUtf8;
import flint.java.io.ioexception : IOException;
import flint.java.io.outputstream : byteWriteEnd, OutputStream;
import flint.java.io.outputstreamwriter : OutputStreamWriter;
import flint.java.nio.charset : Charset;

@safe:

/++
Java's `PrintStream`: formatted byte output with a recorded error state.

Ported from OpenJDK 21.0.13 `src/java.base/share/classes/java/io/PrintStream.java`; modified by the Flint authors:
D text is UTF-8, the `Writer` pipeline is Flint's `BufferedWriter` over `OutputStreamWriter`, and the per-thread
interrupt flag is absent, so an `InterruptedIOException` is recorded in the error state (D-IO-2). A checked write,
flush or close failure never escapes; it sets the error state, as Java's methods do. `format`/`printf` format through
`String.format`'s root-locale engine (R7); the file constructors and the `CharSequence` appends are deferred.
+/
@CanonicalName("flint.java.io.PrintStream")
class PrintStream : FilterOutputStream
{
    private bool autoFlush_;
    private bool trouble_;
    private Charset charset_;
    private BufferedWriter textOut_;
    private OutputStreamWriter charOut_;
    private bool closing_;

    private static OutputStream requireOutput(OutputStream output)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (output is null)
            throw new NullPointerException("Null output stream");
        return output;
    }

    /// A print stream over `output` without automatic flushing, in the sink's charset when it is a `PrintStream`.
    this(OutputStream output)
    {
        this(output, false);
    }

    /// A print stream over `output`; `autoFlush` flushes after a byte array write, a newline or a `println`.
    this(OutputStream output, bool autoFlush)
    {
        this(requireOutput(output), autoFlush, inheritedCharset(output));
    }

    /// A print stream over `output` in `charset`; `autoFlush` flushes after a byte array write, a newline or a
    /// `println`. A null stream, or a charset that names none, is rejected.
    this(OutputStream output, bool autoFlush, Charset charset)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        super(requireOutput(output));
        if (charset == Charset.init)
            throw new NullPointerException("charset");
        autoFlush_ = autoFlush;
        charset_ = charset;
        charOut_ = new OutputStreamWriter(this, charset);
        textOut_ = new BufferedWriter(charOut_);
    }

    /// A print stream over `output` in the charset named `encoding`. An unknown name is `UnsupportedCharsetException`
    /// and an empty one `IllegalCharsetNameException`, as Flint's `OutputStreamWriter` resolves names.
    this(OutputStream output, bool autoFlush, string encoding)
    {
        this(requireOutput(output), autoFlush, Charset.forName(encoding));
    }

    /// The charset this stream encodes text in.
    Charset charset() const pure nothrow @nogc
    {
        return charset_;
    }

    override protected Charset charsetForWrapping() const pure nothrow @nogc
    {
        return charset_;
    }

    override protected int nestedStreamError()
    {
        return checkError() ? 1 : 0;
    }

    override void write(int b)
    {
        if (out_ is null)
        {
            trouble_ = true;
            return;
        }
        try
        {
            out_.write(b);
            if (b == '\n' && autoFlush_)
                out_.flush();
        }
        catch (IOException)
            trouble_ = true;
    }

    override void write(scope const(ubyte)[] b)
    {
        write(b, 0, cast(int) b.length);
    }

    override void write(scope const(ubyte)[] b, int off, int len)
    {
        if (out_ is null)
        {
            trouble_ = true;
            return;
        }
        byteWriteEnd(b.length, off, len);
        try
        {
            out_.write(b, off, len);
            if (autoFlush_)
                out_.flush();
        }
        catch (IOException)
            trouble_ = true;
    }

    /// Java's `writeBytes`: write every byte as given.
    void writeBytes(scope const(ubyte)[] b)
    {
        write(b, 0, cast(int) b.length);
    }

    private void writeText(scope const(char)[] text)
    {
        if (out_ is null)
        {
            trouble_ = true;
            return;
        }
        try
        {
            textOut_.write(text);
            textOut_.flushBuffer();
            if (autoFlush_)
            {
                foreach (c; text)
                    if (c == '\n')
                    {
                        out_.flush();
                        break;
                    }
            }
        }
        catch (IOException)
            trouble_ = true;
    }

    private void writeText(scope const(wchar)[] text)
    {
        if (out_ is null)
        {
            trouble_ = true;
            return;
        }
        try
        {
            textOut_.write(text, 0, cast(int) text.length);
            textOut_.flushBuffer();
            if (autoFlush_)
            {
                foreach (c; text)
                    if (c == '\n')
                    {
                        out_.flush();
                        break;
                    }
            }
        }
        catch (IOException)
            trouble_ = true;
    }

    private void newLine()
    {
        if (out_ is null)
        {
            trouble_ = true;
            return;
        }
        try
        {
            textOut_.newLine();
            textOut_.flushBuffer();
            if (autoFlush_)
                out_.flush();
        }
        catch (IOException)
            trouble_ = true;
    }

    /// Java's `print(String)`. A null slice counts as empty (R26); the faithful `Nullable!string` overload is
    /// pending the R5 API decision.
    void print(scope const(char)[] text)
    {
        writeText(text);
    }

    /// Java's `print(char[])`: one UTF-16 unit array; a null array is empty (R26).
    void print(scope const(wchar)[] text)
    {
        writeText(text);
    }

    /// Java's `print(char)`: one UTF-16 code unit; a lone surrogate writes U+FFFD (R14).
    void print(C)(C c) if (is(C == wchar))
    {
        wchar[1] unit = [c];
        writeText(utf16ToUtf8(unit[]));
    }

    /// Java's `print` of any value: `String.valueOf(value)`.
    void print(T)(T value) if (!is(T : const(char)[]) && !is(T : const(wchar)[]) && !is(T == wchar))
    {
        import flint.java.lang.string : valueOf;

        writeText(valueOf(value));
    }

    /// Java's `println()`: the platform line separator.
    void println()
    {
        newLine();
    }

    /// Java's `println(String)`; a null slice counts as empty (R26).
    void println(scope const(char)[] text)
    {
        writeText(text);
        newLine();
    }

    /// Java's `println(char[])`; a null array is empty (R26).
    void println(scope const(wchar)[] text)
    {
        writeText(text);
        newLine();
    }

    /// Java's `println(char)`; a lone surrogate writes U+FFFD (R14).
    void println(C)(C c) if (is(C == wchar))
    {
        print(c);
        newLine();
    }

    /// Java's `println` of any value.
    void println(T)(T value) if (!is(T : const(char)[]) && !is(T : const(wchar)[]) && !is(T == wchar))
    {
        print(value);
        newLine();
    }

    /// Java's `printf(String, Object...)`: `format`.
    PrintStream printf(Args...)(string format, Args args)
    {
        return this.format(format, args);
    }

    /// Java's `format(String, Object...)`: write `String.format(format, args...)` through the text pipeline and
    /// return this stream. There is no `Locale`, so the root locale's separators apply (R7); a checked sink failure
    /// is recorded as Java's does.
    PrintStream format(Args...)(string format, Args args)
    {
        import flint.java.lang.string : String;

        print(String.format(format, args));
        return this;
    }

    /// Java's `append(CharSequence)`: write the text and return this stream.
    PrintStream append(scope const(char)[] text)
    {
        writeText(text);
        return this;
    }

    /// Java's `append(char)`: one UTF-16 code unit (R14), then this stream.
    PrintStream append(C)(C c) if (is(C == wchar))
    {
        print(c);
        return this;
    }

    /// Java's `checkError`: flush while open, then this stream's or a wrapped `PrintStream`'s error.
    bool checkError()
    {
        if (out_ !is null)
            flush();
        const streamError = out_ is null ? -1 : out_.nestedStreamError();
        if (streamError >= 0)
            return streamError != 0;
        return trouble_;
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
        if (closing_)
            return;
        closing_ = true;
        try
        {
            textOut_.close();
            out_.close();
        }
        catch (IOException)
            trouble_ = true;
        textOut_ = null;
        charOut_ = null;
        out_ = null;
    }
}
