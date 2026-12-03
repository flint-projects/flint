// Writes the golden file that framework/java-io/tests/pipes_test.d compares: PipedInputStream and PipedOutputStream
// through every step one thread can take deterministically (connect errors, buffering, wrap-around, available,
// close from either end, bounds), plus a writer and a reader thread that ended (joined) before the other end's
// next call. Each line is `step<TAB>result`, the result being the value or `!`, the exception's simple class name,
// `: ` and its message.
//   javac GoldenPipes.java && java GoldenPipes pipes.tsv
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

public class GoldenPipes {
    interface Step { Object run() throws Exception; }

    static final List<String> lines = new ArrayList<>();

    static void row(String step, Step f) {
        String out;
        try { out = String.valueOf(f.run()); }
        catch (Exception e) { out = "!" + e.getClass().getSimpleName() + ": " + e.getMessage(); }
        lines.add(step + "\t" + out);
    }

    static String bytes(byte[] b, int n) {
        StringBuilder s = new StringBuilder("[");
        for (int i = 0; i < n; i++) s.append(i == 0 ? "" : ",").append(b[i] & 0xff);
        return s.append("]").toString();
    }

    public static void main(String[] a) throws Exception {
        row("size 0", () -> new PipedInputStream(0));
        row("size -1", () -> new PipedInputStream(new PipedOutputStream(), -1));
        PipedInputStream lone = new PipedInputStream();
        row("read unconnected", () -> lone.read());
        row("available unconnected", () -> lone.available());
        PipedOutputStream loneOut = new PipedOutputStream();
        row("write unconnected", () -> { loneOut.write(1); return "ok"; });
        row("write bytes unconnected", () -> { loneOut.write(new byte[2], 5, 1); return "ok"; });
        row("flush unconnected", () -> { loneOut.flush(); return "ok"; });
        row("close unconnected", () -> { loneOut.close(); return "ok"; });

        PipedInputStream in = new PipedInputStream(4);
        PipedOutputStream out = new PipedOutputStream(in);
        row("connect again", () -> { out.connect(new PipedInputStream()); return "ok"; });
        row("connect sink again", () -> { new PipedOutputStream().connect(in); return "ok"; });
        row("in.connect connected", () -> { in.connect(new PipedOutputStream()); return "ok"; });
        row("available empty", () -> in.available());
        row("write 3", () -> { out.write(new byte[] {1, 2, (byte) 0xff}, 0, 3); return in.available(); });
        row("read 1", () -> in.read());
        row("write 2 wraps", () -> { out.write(new byte[] {4, 5}, 0, 2); return in.available(); });
        row("read(b,0,8)", () -> { byte[] b = new byte[8]; int n = in.read(b, 0, 8); return n + " " + bytes(b, n); });
        row("available after drain", () -> in.available());
        row("write int", () -> { out.write(0x1ab); return in.available(); });
        row("write fills", () -> { out.write(new byte[] {7, 8, 9}, 0, 3); return in.available(); });
        row("read(b,1,2)", () -> { byte[] b = new byte[4]; int n = in.read(b, 1, 2); return n + " " + bytes(b, 4); });
        row("read(b,0,0)", () -> in.read(new byte[1], 0, 0));
        row("read(b,2,2) bounds", () -> in.read(new byte[3], 2, 2));
        row("read(b,-1,1) bounds", () -> in.read(new byte[3], -1, 1));
        row("write bounds", () -> { out.write(new byte[3], 1, 3); return "ok"; });
        row("write zero", () -> { out.write(new byte[3], 3, 0); return in.available(); });
        row("flush", () -> { out.flush(); return "ok"; });
        row("out.close", () -> { out.close(); return "ok"; });
        row("read after writer close 1", () -> in.read());
        row("read after writer close 2", () -> in.read());
        row("read at end", () -> in.read());
        row("read(b) at end", () -> in.read(new byte[2], 0, 2));
        row("write after writer close", () -> { out.write(1); return "ok"; });
        row("in.close", () -> { in.close(); return "ok"; });
        row("read after reader close", () -> in.read());
        row("available after reader close", () -> in.available());

        PipedInputStream in2 = new PipedInputStream();
        PipedOutputStream out2 = new PipedOutputStream();
        row("connect via input", () -> { in2.connect(out2); out2.write(42); return in2.read(); });
        row("in2.close then write", () -> { in2.close(); out2.write(1); return "ok"; });

        PipedInputStream in3 = new PipedInputStream();
        PipedOutputStream out3 = new PipedOutputStream(in3);
        Thread writer = new Thread(() -> { try { out3.write(new byte[] {10, 20}, 0, 2); } catch (IOException e) { throw new UncheckedIOException(e); } });
        writer.start();
        writer.join();
        row("dead writer read 1", () -> in3.read());
        row("dead writer read 2", () -> in3.read());
        row("dead writer read 3", () -> in3.read());
        row("dead writer read(b)", () -> in3.read(new byte[2], 0, 2));

        PipedInputStream in4 = new PipedInputStream();
        PipedOutputStream out4 = new PipedOutputStream(in4);
        out4.write(5);
        Thread reader = new Thread(() -> { try { in4.read(); } catch (IOException e) { throw new UncheckedIOException(e); } });
        reader.start();
        reader.join();
        row("dead reader write", () -> { out4.write(1); return "ok"; });
        row("dead reader write bytes", () -> { out4.write(new byte[1], 0, 1); return "ok"; });
        row("dead reader available", () -> in4.available());

        Files.write(Path.of(a[0]), lines, StandardCharsets.UTF_8);
    }
}
