/++
`java.io` as `flint.core.io.Resource` exposes it: the checked `IOException` family, `InputStream`, and `File`.

`IOException` is checked in Java; in D it is an `Exception` and the `throws` clauses are dropped (deviation D-8).
`OutputStream`, `Writer`, `StringWriter`, `OutputStreamWriter` and `PrintWriter` carry UTF-8 text.
`File` wraps a path and answers the questions `Resource` asks (`exists`, `isFile`, `length`, `lastModified`); it
does not open streams itself.
+/
module flint.java.io;

public import flint.java.io.bufferedinputstream : BufferedInputStream;
public import flint.java.io.bufferedoutputstream : BufferedOutputStream;
public import flint.java.io.bufferedwriter : BufferedWriter;
public import flint.java.io.bytearrayinputstream : ByteArrayInputStream;
public import flint.java.io.bytearrayoutputstream : ByteArrayOutputStream;
public import flint.java.io.chararraywriter : CharArrayWriter;
public import flint.java.io.closeable : Closeable;
public import flint.java.io.datainput : DataInput;
public import flint.java.io.datainputstream : DataInputStream;
public import flint.java.io.dataoutput : DataOutput;
public import flint.java.io.dataoutputstream : DataOutputStream;
public import flint.java.io.eofexception : EOFException;
public import flint.java.io.file : File;
public import flint.java.io.filedescriptor : FileDescriptor;
public import flint.java.io.fileinputstream : FileInputStream;
public import flint.java.io.fileoutputstream : FileOutputStream;
public import flint.java.io.filenotfoundexception : FileNotFoundException;
public import flint.java.io.filterinputstream : FilterInputStream;
public import flint.java.io.filteroutputstream : FilterOutputStream;
public import flint.java.io.flushable : Flushable;
public import flint.java.io.inputstream : InputStream;
public import flint.java.io.ioexception : IOException;
public import flint.java.io.outputstream : OutputStream, byteWriteEnd;
public import flint.java.io.outputstreamwriter : OutputStreamWriter;
public import flint.java.io.printstream : PrintStream;
public import flint.java.io.printwriter : PrintWriter;
public import flint.java.io.pushbackinputstream : PushbackInputStream;
public import flint.java.io.randomaccessfile : RandomAccessFile;
public import flint.java.io.sequenceinputstream : SequenceInputStream;
public import flint.java.io.stringwriter : StringWriter;
public import flint.java.io.syncfailedexception : SyncFailedException;
public import flint.java.io.uncheckedioexception : UncheckedIOException;
public import flint.java.io.utfdataformatexception : UTFDataFormatException;
public import flint.java.io.writer : Writer;
public import flint.java.io.filewriter : FileWriter;

@safe:
