// Writes the golden file that framework/java-nio-channels-file/tests/file_channel_open_map_test.d compares:
// FileChannel.open with each StandardOpenOption and LinkOption rule and its failures, and FileChannel.map in each
// mode with MappedByteBuffer's views, force, load and checks, over files in a fresh temporary directory. Each line is
// `step<TAB>result`, the result being the value or `!`, the exception's simple class name, `: ` and its message; the
// temporary directory is written as $DIR.
//   javac GoldenFileChannelOpenMap.java && java GoldenFileChannelOpenMap file_channel_open_map.tsv
import java.io.*;
import java.nio.ByteBuffer;
import java.nio.MappedByteBuffer;
import java.nio.channels.*;
import java.nio.channels.FileChannel.MapMode;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.ArrayList;
import java.util.List;
import static java.nio.file.StandardOpenOption.*;

public class GoldenFileChannelOpenMap {
    interface Step { Object run() throws Exception; }

    static final List<String> lines = new ArrayList<>();
    static String dir;

    static void row(String step, Step f) {
        String out;
        try { out = String.valueOf(f.run()); }
        catch (Exception e) { out = "!" + e.getClass().getSimpleName() + ": " + e.getMessage(); }
        lines.add(step + "\t" + out.replace(dir, "$DIR"));
    }

    static ByteBuffer of(String s) { return ByteBuffer.wrap(s.getBytes(StandardCharsets.ISO_8859_1)); }

    static String text(ByteBuffer b) {
        byte[] a = new byte[b.remaining()];
        b.duplicate().get(a);
        return new String(a, StandardCharsets.ISO_8859_1);
    }

    static String content(Path p) throws IOException {
        return new String(Files.readAllBytes(p), StandardCharsets.ISO_8859_1);
    }

    static FileChannel ch;
    static MappedByteBuffer mb, mw;

    public static void main(String[] args) throws Exception {
        dir = Files.createTempDirectory("flint-golden-fcom").toRealPath().toString();
        Path a = Path.of(dir, "a.bin"), b = Path.of(dir, "b.bin"), d = Path.of(dir, "d"), link = Path.of(dir, "link");
        Files.createDirectory(d);

        // open
        row("open missing", () -> FileChannel.open(a));
        row("open missing write", () -> FileChannel.open(a, WRITE));
        row("open READ APPEND", () -> FileChannel.open(a, READ, APPEND));
        row("open APPEND TRUNCATE", () -> FileChannel.open(a, APPEND, TRUNCATE_EXISTING));
        row("create new", () -> { ch = FileChannel.open(a, CREATE_NEW, WRITE); return ch.size() + " " + ch.isOpen(); });
        row("create new write", () -> ch.write(of("hello world")) + " " + ch.position());
        row("create new read", () -> ch.read(ByteBuffer.allocate(4)));
        row("close", () -> { ch.close(); return ch.isOpen(); });
        row("closed size", () -> ch.size());
        row("closed close", () -> { ch.close(); return "ok"; });
        row("create new exists", () -> FileChannel.open(a, CREATE_NEW, WRITE));
        row("create new no write", () -> { try (FileChannel c = FileChannel.open(b, CREATE_NEW)) { return c.size(); } });
        row("create new dot", () -> FileChannel.open(Path.of(dir, "."), CREATE_NEW, WRITE));
        row("create existing", () -> { try (FileChannel c = FileChannel.open(a, CREATE, WRITE)) { return c.size(); } });
        row("default read", () -> { try (FileChannel c = FileChannel.open(a)) { ByteBuffer x = ByteBuffer.allocate(5); c.read(x); x.flip(); return text(x) + " " + c.position(); } });
        row("default not writable", () -> { try (FileChannel c = FileChannel.open(a)) { return c.write(of("x")); } });
        row("write not readable", () -> { try (FileChannel c = FileChannel.open(a, WRITE)) { return c.read(ByteBuffer.allocate(1)); } });
        row("append", () -> { try (FileChannel c = FileChannel.open(a, APPEND)) { return c.position() + " " + c.write(of("!")) + " " + c.size() + " " + content(a); } });
        row("append write position", () -> { try (FileChannel c = FileChannel.open(a, WRITE, APPEND)) { c.position(0); c.write(of("?")); return c.position() + " " + content(a); } });
        row("read write", () -> { try (FileChannel c = FileChannel.open(a, READ, WRITE)) { c.write(of("J")); c.position(6); ByteBuffer x = ByteBuffer.allocate(5); c.read(x); x.flip(); return text(x) + " " + content(a); } });
        row("sparse sync dsync", () -> { try (FileChannel c = FileChannel.open(b, WRITE, SPARSE, SYNC, DSYNC)) { return c.write(of("abc")) + " " + content(b); } });
        row("truncate existing", () -> { try (FileChannel c = FileChannel.open(b, WRITE, TRUNCATE_EXISTING)) { return c.size(); } });
        row("truncate existing read", () -> { Files.write(b, "xyz".getBytes()); try (FileChannel c = FileChannel.open(b, READ, TRUNCATE_EXISTING)) { return c.size(); } });
        row("directory read", () -> { try (FileChannel c = FileChannel.open(d)) { return c.read(ByteBuffer.allocate(1)); } });
        row("directory write", () -> FileChannel.open(d, WRITE));
        row("directory create new", () -> FileChannel.open(d, CREATE_NEW, WRITE));
        row("missing parent", () -> FileChannel.open(Path.of(dir, "nope", "x"), CREATE, WRITE));
        row("not a directory", () -> FileChannel.open(Path.of(dir, "a.bin", "x"), READ));
        row("symlink", () -> { Files.createSymbolicLink(link, a); try (FileChannel c = FileChannel.open(link)) { return c.size(); } });
        row("symlink nofollow", () -> FileChannel.open(link, READ, LinkOption.NOFOLLOW_LINKS));
        row("symlink delete on close", () -> FileChannel.open(link, READ, DELETE_ON_CLOSE));
        row("delete on close", () -> { try (FileChannel c = FileChannel.open(b, READ, WRITE, DELETE_ON_CLOSE)) { boolean gone = !Files.exists(b); c.write(of("still")); c.position(0); ByteBuffer x = ByteBuffer.allocate(5); c.read(x); x.flip(); return gone + " " + text(x); } });

        // map
        row("map open", () -> { ch = FileChannel.open(a, READ, WRITE); return ch.size(); });
        row("map read only", () -> { mb = ch.map(MapMode.READ_ONLY, 0, 12); return mb + " " + text(mb); });
        row("map read only flags", () -> mb.isDirect() + " " + mb.isReadOnly() + " " + mb.hasArray() + " " + mb.isLoaded());
        row("map read only put", () -> mb.put((byte) 1));
        row("map read only array", () -> mb.array());
        row("map read only arrayOffset", () -> mb.arrayOffset());
        row("map read only compact", () -> mb.compact());
        row("map read only force", () -> mb.force() == mb);
        row("map get", () -> mb.get() + " " + mb.get(6) + " " + mb.getInt(1) + " " + mb.position());
        row("map slice", () -> { MappedByteBuffer s = mb.slice(); return s + " " + text(s) + " " + s.isReadOnly(); });
        row("map slice range", () -> { MappedByteBuffer s = mb.slice(6, 5); return s + " " + text(s); });
        row("map slice range bad", () -> mb.slice(10, 5));
        row("map duplicate", () -> { mb.position(3).mark(); MappedByteBuffer s = mb.duplicate(); s.reset(); return s + " " + s.position(); });
        row("map read only view", () -> mb.asReadOnlyBuffer() + "");
        row("map char view", () -> { mb.position(0); return mb.asCharBuffer().get(0) + 0; });
        row("map alignment", () -> mb.alignmentOffset(0, 8) + " " + mb.alignmentOffset(5, 16) + " " + mb.alignmentOffset(1, 4096));
        row("map write", () -> { mw = ch.map(MapMode.READ_WRITE, 6, 5); return mw + " " + text(mw); });
        row("map write alignment", () -> mw.alignmentOffset(0, 8) + " " + mw.alignmentOffset(2, 1024));
        row("map write put", () -> { mw.put(of("WORLD")); return mw.position() + " " + content(a); });
        row("map write seen by read only", () -> { mb.position(0); return text(mb); });
        row("map write force", () -> mw.force() == mw);
        row("map write force range", () -> mw.force(1, 3) == mw);
        row("map write force bad", () -> mw.force(-1, 2));
        row("map write force past", () -> mw.force(3, 5));
        row("map write load", () -> mw.load().isLoaded());
        row("map write compact", () -> { mw.position(2); mw.compact(); return mw.position() + " " + mw.limit() + " " + content(a); });
        row("map write array", () -> mw.array());
        row("map write read only view", () -> { ByteBuffer r = mw.asReadOnlyBuffer(); return r + " " + r.isReadOnly() + " " + r.isDirect(); });
        row("map private", () -> { MappedByteBuffer p = ch.map(MapMode.PRIVATE, 0, 5); p.put(0, (byte) 'X'); return p + " " + (char) p.get(0) + " " + content(a); });
        row("map extend", () -> { MappedByteBuffer e = ch.map(MapMode.READ_WRITE, 20, 4); e.put(of("tail")); return ch.size() + " " + content(a).substring(20); });
        row("map read only extend writable", () -> { ch.map(MapMode.READ_ONLY, 30, 2); return ch.size(); });
        row("map empty", () -> { MappedByteBuffer e = ch.map(MapMode.READ_WRITE, 3, 0); return e + " " + e.isLoaded() + " " + (e.force(5, 10) == e) + " " + e.load().isDirect(); });
        row("map empty read only", () -> ch.map(MapMode.READ_ONLY, 0, 0) + "");
        row("map negative position", () -> ch.map(MapMode.READ_ONLY, -1, 1));
        row("map negative size", () -> ch.map(MapMode.READ_ONLY, 0, -1));
        row("map overflow", () -> ch.map(MapMode.READ_ONLY, Long.MAX_VALUE, 1));
        row("map too big", () -> ch.map(MapMode.READ_ONLY, 0, (long) Integer.MAX_VALUE + 1));
        row("map read channel write", () -> { try (FileChannel c = FileChannel.open(a)) { return c.map(MapMode.READ_WRITE, 0, 1); } });
        row("map read channel private", () -> { try (FileChannel c = FileChannel.open(a)) { return c.map(MapMode.PRIVATE, 0, 1); } });
        row("map read channel extend", () -> { try (FileChannel c = FileChannel.open(a)) { return c.map(MapMode.READ_ONLY, 0, 100); } });
        row("map read channel", () -> { try (FileChannel c = FileChannel.open(a)) { MappedByteBuffer m = c.map(MapMode.READ_ONLY, 0, 5); return m + " " + text(m); } });
        row("map write channel", () -> { try (FileChannel c = FileChannel.open(a, WRITE)) { return c.map(MapMode.READ_ONLY, 0, 1); } });
        row("map raf", () -> { try (RandomAccessFile f = new RandomAccessFile(a.toString(), "rw")) { MappedByteBuffer m = f.getChannel().map(MapMode.READ_WRITE, 0, 2); m.put(of("ok")); return m + " " + content(a).substring(0, 2); } });
        row("map fis", () -> { try (FileInputStream f = new FileInputStream(a.toString())) { MappedByteBuffer m = f.getChannel().map(MapMode.READ_ONLY, 0, 2); return m + " " + text(m); } });
        row("map closed", () -> { ch.close(); return ch.map(MapMode.READ_ONLY, 0, 1); });
        row("map survives close", () -> { mw.clear(); return text(mw) + " " + mb.get(7); });
        row("map mode names", () -> MapMode.READ_ONLY + " " + MapMode.READ_WRITE + " " + MapMode.PRIVATE);
        row("map null mode", () -> ch.map(null, 0, 1));

        try (PrintWriter w = new PrintWriter(args[0], StandardCharsets.UTF_8)) {
            for (String line : lines) w.println(line);
        }
    }
}
