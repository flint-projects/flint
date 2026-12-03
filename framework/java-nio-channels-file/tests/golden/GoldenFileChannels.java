// Writes the golden file that framework/java-nio-channels-file/tests/file_channels_test.d compares: the channels of
// RandomAccessFile, FileInputStream and FileOutputStream (reads, writes, positions, truncation, transfers, locks,
// close in either direction) and the Channels adapters, over files in a fresh temporary directory. Each line is
// `step<TAB>result`, the result being the value or `!`, the exception's simple class name, `: ` and its message.
//   javac GoldenFileChannels.java && java GoldenFileChannels file_channels.tsv
import java.io.*;
import java.nio.ByteBuffer;
import java.nio.channels.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

public class GoldenFileChannels {
    interface Step { Object run() throws Exception; }

    static final List<String> lines = new ArrayList<>();

    static void row(String step, Step f) {
        String out;
        try { out = String.valueOf(f.run()); }
        catch (Exception e) { out = "!" + e.getClass().getSimpleName() + ": " + e.getMessage(); }
        lines.add(step + "\t" + out);
    }

    static String text(ByteBuffer b) {
        b.flip();
        byte[] a = new byte[b.remaining()];
        b.get(a);
        return new String(a, StandardCharsets.ISO_8859_1);
    }

    static ByteBuffer of(String s) { return ByteBuffer.wrap(s.getBytes(StandardCharsets.ISO_8859_1)); }

    public static void main(String[] a) throws Exception {
        String dir = Files.createTempDirectory("flint-golden-fc").toRealPath().toString();
        String r = dir + "/r.bin", o = dir + "/o.bin";
        RandomAccessFile raf = new RandomAccessFile(r, "rw");
        FileChannel fc = raf.getChannel();
        row("same channel", () -> raf.getChannel() == fc);
        row("isOpen", () -> fc.isOpen());
        row("position new", () -> fc.position());
        row("write", () -> fc.write(of("hello world")));
        row("position after write", () -> fc.position() + " " + raf.getFilePointer());
        row("size", () -> fc.size());
        row("raf seek moves channel", () -> { raf.seek(2); return fc.position(); });
        row("read 4", () -> { ByteBuffer b = ByteBuffer.allocate(4); int n = fc.read(b); return n + " " + text(b) + " " + fc.position(); });
        row("read full buffer", () -> { ByteBuffer b = ByteBuffer.allocate(0); return fc.read(b); });
        row("read at 6", () -> { ByteBuffer b = ByteBuffer.allocate(5); int n = fc.read(b, 6); return n + " " + text(b) + " " + fc.position(); });
        row("read at end", () -> fc.read(ByteBuffer.allocate(3), 11));
        row("read past end", () -> fc.read(ByteBuffer.allocate(3), 100));
        row("read at -1", () -> fc.read(ByteBuffer.allocate(3), -1));
        row("write at 13", () -> fc.write(of("!!"), 13) + " " + fc.size() + " " + fc.position());
        row("write at -1", () -> fc.write(of("x"), -1));
        row("position(-1)", () -> fc.position(-1));
        row("position(20) read", () -> { fc.position(20); return fc.read(ByteBuffer.allocate(2)); });
        row("gather", () -> { fc.position(0); return fc.write(new ByteBuffer[] {of("ab"), of("cd"), of("ef")}, 1, 2) + " " + fc.position(); });
        row("gather bounds", () -> fc.write(new ByteBuffer[2], 1, 2));
        row("scatter", () -> { fc.position(0); ByteBuffer x = ByteBuffer.allocate(2), y = ByteBuffer.allocate(3); long n = fc.read(new ByteBuffer[] {x, y}); return n + " " + text(x) + "|" + text(y); });
        row("scatter bounds", () -> fc.read(new ByteBuffer[1], -1, 1));
        row("truncate longer", () -> fc.truncate(100).size());
        row("truncate 8", () -> { fc.position(12); return fc.truncate(8).size() + " " + fc.position(); });
        row("truncate -1", () -> fc.truncate(-1));
        row("force", () -> { fc.force(true); fc.force(false); return "ok"; });

        FileOutputStream fos = new FileOutputStream(o);
        FileChannel oc = fos.getChannel();
        row("transferTo", () -> fc.transferTo(1, 5, oc) + " " + oc.size() + " " + fc.position());
        row("transferTo past end", () -> fc.transferTo(50, 5, oc));
        row("transferTo negative", () -> fc.transferTo(-1, 5, oc));
        row("transferFrom", () -> fc.transferFrom(Channels.newChannel(new ByteArrayInputStream("XYZ".getBytes())), 2, 10) + " " + fc.size());
        row("transferFrom past size", () -> fc.transferFrom(Channels.newChannel(new ByteArrayInputStream("Q".getBytes())), 50, 1));
        row("output read", () -> oc.read(ByteBuffer.allocate(1)));
        row("output read at", () -> oc.read(ByteBuffer.allocate(1), 0));
        row("output lock shared", () -> oc.lock(0, 1, true));
        row("output truncate", () -> oc.truncate(2).size());

        FileLock lock = fc.tryLock();
        row("tryLock", () -> lock.isValid() + " " + lock.position() + " " + lock.size() + " " + lock.isShared());
        row("lock channel", () -> lock.channel() == fc && lock.acquiredBy() == fc);
        row("overlapping tryLock", () -> fc.tryLock(5, 1, false));
        row("overlapping lock", () -> fc.lock(0, 0, true));
        row("overlaps", () -> lock.overlaps(0, 1) + " " + lock.overlaps(Long.MAX_VALUE - 1, 1) + " " + lock.overlaps(5, -1));
        row("release", () -> { lock.release(); return lock.isValid(); });
        row("release again", () -> { lock.release(); return lock.isValid(); });
        FileLock part = fc.lock(4, 0, false);
        row("lock to end", () -> part.position() + " " + part.size() + " " + part.isShared());
        row("lock other region", () -> { FileLock x = fc.tryLock(0, 4, true); boolean v = x.isValid(); x.close(); return v + " " + x.isValid(); });
        row("lock negative", () -> fc.lock(-1, 1, false));

        FileInputStream fis = new FileInputStream(r);
        FileChannel ic = fis.getChannel();
        row("input write", () -> ic.write(of("x")));
        row("input write at", () -> ic.write(of("x"), 0));
        row("input truncate", () -> ic.truncate(0));
        row("input lock exclusive", () -> ic.tryLock());
        row("input read", () -> { ByteBuffer b = ByteBuffer.allocate(3); ic.read(b); return text(b) + " " + fis.read(); });
        row("input transferTo closed target", () -> { WritableByteChannel w = Channels.newChannel(new ByteArrayOutputStream()); w.close(); return ic.transferTo(0, 1, w); });
        row("newChannel(fis) is getChannel", () -> Channels.newChannel(fis) == ic);
        row("stream close closes channel", () -> { fis.close(); return ic.isOpen(); });
        row("closed channel read", () -> ic.read(ByteBuffer.allocate(1)));
        row("closed channel position", () -> ic.position());
        row("getChannel after close", () -> fis.getChannel().isOpen());

        row("channel close closes stream", () -> { fc.close(); return raf.read(); });
        row("release after close", () -> { part.release(); return "ok"; });
        row("lock valid after close", () -> part.isValid());
        row("closed size", () -> fc.size());
        row("close again", () -> { fc.close(); return fc.isOpen(); });

        FileOutputStream app = new FileOutputStream(o, true);
        FileChannel ac = app.getChannel();
        row("append position", () -> ac.position() + " " + ac.size());
        row("append write", () -> { ac.position(0); ac.write(of("++")); return ac.size() + " " + ac.position(); });
        app.close();

        row("newInputStream", () -> { InputStream in = Channels.newInputStream(new RandomAccessFile(o, "r").getChannel()); int first = in.read(); int avail = in.available(); byte[] b = new byte[10]; int n = in.read(b, 0, 10); in.close(); return first + " " + avail + " " + n + " " + in.read(); });
        row("newOutputStream", () -> { RandomAccessFile w = new RandomAccessFile(o, "rw"); OutputStream out = Channels.newOutputStream(w.getChannel()); out.write('Z'); out.write("ab".getBytes(), 0, 2); long len = w.length(); out.close(); return len + " " + w.getFD().valid(); });
        row("newChannel(byte input)", () -> { ReadableByteChannel ch = Channels.newChannel(new ByteArrayInputStream("abcdef".getBytes())); ByteBuffer b = ByteBuffer.allocate(4); int n = ch.read(b); ByteBuffer c = ByteBuffer.allocate(4); int m = ch.read(c); int e = ch.read(ByteBuffer.allocate(4)); return n + " " + m + " " + e + " " + text(c); });
        row("newChannel(byte output)", () -> { ByteArrayOutputStream bo = new ByteArrayOutputStream(); WritableByteChannel ch = Channels.newChannel(bo); int n = ch.write(of("xyz")); ch.close(); return n + " " + bo + " " + ch.isOpen(); });
        row("closed byte channel", () -> { ReadableByteChannel ch = Channels.newChannel(new ByteArrayInputStream(new byte[1])); ch.close(); return ch.read(ByteBuffer.allocate(1)); });
        row("newInputStream null", () -> Channels.newInputStream((ReadableByteChannel) null));
        row("newOutputStream null", () -> Channels.newOutputStream((WritableByteChannel) null));
        row("newChannel null in", () -> Channels.newChannel((InputStream) null));
        row("newChannel null out", () -> Channels.newChannel((OutputStream) null));

        new File(r).delete();
        new File(o).delete();
        new File(dir).delete();
        Files.write(Path.of(a[0]), lines, StandardCharsets.UTF_8);
    }
}
