/// Helpers shared by the `flint.java.io` leaves; not public API.
module flint.java.io.internal.charsets;

import flint.java.io.outputstream : OutputStream;
import flint.java.nio.charset : Charset, StandardCharsets;

@safe:

// The charset of `output`: its own when it is a `PrintStream`, UTF-8 otherwise, as Java's `PrintStream` and
// `OutputStreamWriter` inherit a print stream's charset.
package(flint.java.io) Charset inheritedCharset(OutputStream output) pure nothrow @nogc
{
    return output is null ? StandardCharsets.UTF_8 : output.wrappingCharset();
}
