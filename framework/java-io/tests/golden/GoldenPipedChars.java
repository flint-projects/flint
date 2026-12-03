// Writes the golden file that framework/java-io/tests/piped_chars_test.d compares: Reader's defaults and
// nullReader, and PipedReader and PipedWriter (connection, buffer wrap, bounds, close from either end, a writer and
// a reader thread that ended). Each line is `step<TAB>result`, the result being the value or `!`, the exception's
// simple class name, `: ` and its message.
//   javac GoldenPipedChars.java && java GoldenPipedChars piped_chars.tsv
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

public class GoldenPipedChars {
    interface Step { Object run() throws Exception; }

    static final List<String> lines = new ArrayList<>();

    static void row(String step, Step f) {
        String out;
        try { out = String.valueOf(f.run()); }
        catch (Exception e) { out = "!" + e.getClass().getSimpleName() + ": " + e.getMessage(); }
        lines.add(step + "\t" + out);
    }

    static String chars(char[] b, int n) {
        StringBuilder s = new StringBuilder("[");
        for (int i = 0; i < n; i++) s.append(i == 0 ? "" : ",").append((int) b[i]);
        return s.append("]").toString();
    }

    public static void main(String[] a) throws Exception {
        // Reader defaults and nullReader
        Reader nr = Reader.nullReader();
        row("null read", () -> nr.read());
        row("null read(b,0,0)", () -> nr.read(new char[2], 0, 0));
        row("null read(b,0,2)", () -> nr.read(new char[2], 0, 2));
        row("null read bounds", () -> nr.read(new char[2], 1, 2));
        row("null ready", () -> nr.ready());
        row("null skip", () -> nr.skip(5));
        row("null skip negative", () -> nr.skip(-1));
        row("null transferTo", () -> nr.transferTo(new StringWriter()));
        row("null transferTo null", () -> nr.transferTo(null));
        row("null markSupported", () -> nr.markSupported());
        row("null mark", () -> { nr.mark(1); return "ok"; });
        row("null reset", () -> { nr.reset(); return "ok"; });
        row("null close", () -> { nr.close(); return "ok"; });
        row("null read closed", () -> nr.read());
        row("null read(b,0,0) closed", () -> nr.read(new char[2], 0, 0));
        row("null read bounds closed", () -> nr.read(new char[2], 1, 2));
        row("null ready closed", () -> nr.ready());
        row("null skip closed", () -> nr.skip(1));
        row("null transferTo closed", () -> nr.transferTo(new StringWriter()));
        row("null transferTo null closed", () -> nr.transferTo(null));
        row("null close again", () -> { nr.close(); return "ok"; });

        // PipedReader and PipedWriter
        row("size 0", () -> new PipedReader(0));
        row("size -1", () -> new PipedReader(new PipedWriter(), -1));
        PipedReader lone = new PipedReader();
        row("read unconnected", () -> lone.read());
        row("read(b) unconnected", () -> lone.read(new char[2], 5, 1));
        row("ready unconnected", () -> lone.ready());
        PipedWriter loneOut = new PipedWriter();
        row("write unconnected", () -> { loneOut.write(1); return "ok"; });
        row("write chars unconnected", () -> { loneOut.write(new char[2], 5, 1); return "ok"; });
        row("write string unconnected", () -> { loneOut.write(""); return "ok"; });
        row("flush unconnected", () -> { loneOut.flush(); return "ok"; });
        row("close unconnected", () -> { loneOut.close(); return "ok"; });
        row("connect null", () -> { new PipedWriter().connect(null); return "ok"; });

        PipedReader in = new PipedReader(4);
        PipedWriter out = new PipedWriter(in);
        row("connect again", () -> { out.connect(new PipedReader()); return "ok"; });
        row("connect sink again", () -> { new PipedWriter().connect(in); return "ok"; });
        row("in.connect connected", () -> { in.connect(new PipedWriter()); return "ok"; });
        row("ready empty", () -> in.ready());
        row("write 3", () -> { out.write(new char[] {'a', 'b', 'é'}, 0, 3); return in.ready(); });
        row("read 1", () -> in.read());
        row("write 2 wraps", () -> { out.write(new char[] {'d', '￿'}, 0, 2); return in.ready(); });
        row("read(b,0,8)", () -> { char[] b = new char[8]; int n = in.read(b, 0, 8); return n + " " + chars(b, n); });
        row("ready after drain", () -> in.ready());
        row("write int", () -> { out.write(0x1d11e); return in.read(); });
        row("write surrogates", () -> { out.write(0xd834); out.write(0xdd1e); char[] b = new char[3]; int n = in.read(b, 0, 3); return n + " " + chars(b, 3); });
        row("write string", () -> { out.write("xé"); char[] b = new char[3]; int n = in.read(b, 0, 3); return n + " " + chars(b, n); });
        row("write string range", () -> { out.write("hello", 1, 3); char[] b = new char[4]; int n = in.read(b, 0, 4); return n + " " + chars(b, n); });
        row("append", () -> { out.append('q').append("rs"); char[] b = new char[4]; int n = in.read(b, 0, 4); return n + " " + chars(b, n); });
        row("write fills", () -> { out.write(new char[] {'7', '8', '9', '0'}, 0, 4); return in.ready(); });
        row("read(b,1,2)", () -> { char[] b = new char[4]; int n = in.read(b, 1, 2); return n + " " + chars(b, 4); });
        row("read(b,0,0)", () -> in.read(new char[1], 0, 0));
        row("read(b,2,2) bounds", () -> in.read(new char[3], 2, 2));
        row("read(b,-1,1) bounds", () -> in.read(new char[3], -1, 1));
        row("write bounds", () -> { out.write(new char[3], 1, 3); return "ok"; });
        row("write zero", () -> { out.write(new char[3], 3, 0); return in.ready(); });
        row("skip 1", () -> in.skip(1));
        row("skip negative", () -> in.skip(-2));
        row("markSupported", () -> in.markSupported());
        row("mark", () -> { in.mark(3); return "ok"; });
        row("reset", () -> { in.reset(); return "ok"; });
        row("flush", () -> { out.flush(); return "ok"; });
        row("out.close", () -> { out.close(); return "ok"; });
        row("read after writer close", () -> in.read());
        row("read at end", () -> in.read());
        row("read(b) at end", () -> in.read(new char[2], 0, 2));
        row("ready at end", () -> in.ready());
        row("write after writer close", () -> { out.write(1); return "ok"; });
        row("flush after writer close", () -> { out.flush(); return "ok"; });
        row("in.close", () -> { in.close(); return "ok"; });
        row("read after reader close", () -> in.read());
        row("ready after reader close", () -> in.ready());
        row("connect closed reader", () -> { new PipedWriter().connect(in); return "ok"; });

        PipedReader in2 = new PipedReader();
        PipedWriter out2 = new PipedWriter();
        row("connect via reader", () -> { in2.connect(out2); out2.write('*'); return in2.read(); });
        row("transferTo", () -> { out2.write("transfer"); out2.close(); StringWriter w = new StringWriter(); long n = in2.transferTo(w); return n + " " + w; });
        PipedReader in2b = new PipedReader();
        PipedWriter out2b = new PipedWriter(in2b);
        row("in.close then write", () -> { in2b.close(); out2b.write(1); return "ok"; });
        row("in.close then flush", () -> { out2b.flush(); return "ok"; });
        row("closed writer connect", () -> { PipedWriter w = new PipedWriter(); w.close(); w.connect(new PipedReader()); return "ok"; });

        PipedReader in3 = new PipedReader();
        PipedWriter out3 = new PipedWriter(in3);
        Thread writer = new Thread(() -> { try { out3.write(new char[] {'u', 'v'}, 0, 2); } catch (IOException e) { throw new UncheckedIOException(e); } });
        writer.start();
        writer.join();
        row("dead writer read 1", () -> in3.read());
        row("dead writer ready", () -> in3.ready());
        row("dead writer read 2", () -> in3.read());
        row("dead writer read 3", () -> in3.read());
        row("dead writer read(b)", () -> in3.read(new char[2], 0, 2));
        row("dead writer ready empty", () -> in3.ready());

        PipedReader in4 = new PipedReader();
        PipedWriter out4 = new PipedWriter(in4);
        out4.write(5);
        Thread reader = new Thread(() -> { try { in4.read(); } catch (IOException e) { throw new UncheckedIOException(e); } });
        reader.start();
        reader.join();
        row("dead reader write", () -> { out4.write(1); return "ok"; });
        row("dead reader write chars", () -> { out4.write(new char[1], 0, 1); return "ok"; });
        row("dead reader ready", () -> in4.ready());

        Files.write(Path.of(a[0]), lines, StandardCharsets.UTF_8);
    }
}
