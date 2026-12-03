// Writes the golden file that framework/java/tests/file_streams_test.d compares: FileInputStream, FileOutputStream,
// RandomAccessFile and FileDescriptor over real files in a fresh temporary directory, run step by step. Each line is
// `step<TAB>result`, the result being the value, or `!`, the exception's simple class name, `: ` and its message.
// The directory's path prints as `$T` and a NUL as `\0`. The D test runs the same steps in the same order.
//   javac GoldenFileStreams.java && java GoldenFileStreams file_streams.tsv
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

public class GoldenFileStreams {
    interface Step { Object run() throws Exception; }

    static final List<String> lines = new ArrayList<>();
    static String dir;

    static void row(String step, Step f) {
        String out;
        try { out = String.valueOf(f.run()); }
        catch (Exception e) { out = "!" + e.getClass().getSimpleName() + ": " + e.getMessage(); }
        lines.add(step + "\t" + out.replace(dir, "$T").replace("\0", "\\0"));
    }

    static String bytes(byte[] b, int n) {
        StringBuilder s = new StringBuilder("[");
        for (int i = 0; i < n; i++) s.append(i == 0 ? "" : ",").append(b[i] & 0xff);
        return s.append("]").toString();
    }

    public static void main(String[] a) throws Exception {
        dir = Files.createTempDirectory("flint-golden-io").toRealPath().toString();
        String f = dir + "/a.bin";
        byte[] abc = "abcdef".getBytes(StandardCharsets.ISO_8859_1);

        FileOutputStream out = new FileOutputStream(f);
        row("fos.write(int)", () -> { out.write(0x141); return "ok"; });
        row("fos.write(bytes)", () -> { out.write(abc); return "ok"; });
        row("fos.write(bytes,1,2)", () -> { out.write(abc, 1, 2); return "ok"; });
        row("fos.write(bytes,-1,2)", () -> { out.write(abc, -1, 2); return "ok"; });
        row("fos.write(bytes,5,2)", () -> { out.write(abc, 5, 2); return "ok"; });
        row("fos.getFD.valid", () -> out.getFD().valid());
        row("fos.getFD.sync", () -> { out.getFD().sync(); return "ok"; });
        row("fos.close", () -> { out.close(); return "ok"; });
        row("fos.close again", () -> { out.close(); return "ok"; });
        row("fos.getFD.valid closed", () -> out.getFD().valid());
        row("fos.write closed", () -> { out.write(1); return "ok"; });
        row("fos.write(bytes) closed", () -> { out.write(abc); return "ok"; });
        row("fos.write(bytes,0,0) closed", () -> { out.write(abc, 0, 0); return "ok"; });
        row("length", () -> new File(f).length());
        row("fos append", () -> { try (FileOutputStream o = new FileOutputStream(f, true)) { o.write(abc, 0, 3); } return new File(f).length(); });
        row("fos directory", () -> new FileOutputStream(dir));
        row("fos missing dir", () -> new FileOutputStream(dir + "/missing/x"));
        row("fos NUL", () -> new FileOutputStream(dir + "/x\0y"));

        FileInputStream in = new FileInputStream(new File(f));
        byte[] buf = new byte[16];
        row("fis.available", () -> in.available());
        row("fis.read", () -> in.read());
        row("fis.read(buf,0,3)", () -> { int n = in.read(buf, 0, 3); return n + " " + bytes(buf, n); });
        row("fis.read(buf,0,0)", () -> in.read(buf, 0, 0));
        row("fis.read(buf,15,2)", () -> in.read(buf, 15, 2));
        row("fis.skip(2)", () -> in.skip(2));
        row("fis.skip(-1)", () -> in.skip(-1));
        row("fis.available after skip", () -> in.available());
        row("fis.readNBytes(-1)", () -> in.readNBytes(-1));
        row("fis.readNBytes(2)", () -> { byte[] b = in.readNBytes(2); return bytes(b, b.length); });
        row("fis.readAllBytes", () -> { byte[] b = in.readAllBytes(); return bytes(b, b.length); });
        row("fis.read at end", () -> in.read());
        row("fis.read(buf) at end", () -> in.read(buf));
        row("fis.readAllBytes at end", () -> in.readAllBytes().length);
        row("fis.skip(10) past end", () -> in.skip(10));
        row("fis.available past end", () -> in.available());
        row("fis.close", () -> { in.close(); return "ok"; });
        row("fis.read closed", () -> in.read());
        row("fis.read(buf,0,0) closed", () -> in.read(buf, 0, 0));
        row("fis.read(buf) closed", () -> in.read(buf));
        row("fis.available closed", () -> in.available());
        row("fis.skip closed", () -> in.skip(1));
        row("fis.readAllBytes closed", () -> in.readAllBytes());
        row("fis missing", () -> new FileInputStream(dir + "/none"));
        row("fis directory", () -> new FileInputStream(dir));
        row("fis NUL", () -> new FileInputStream(dir + "/a\0b"));
        row("fis trailing slash", () -> { try (FileInputStream i = new FileInputStream(f + "/")) { return i.read(); } });
        row("fis empty name", () -> new FileInputStream(""));

        FileInputStream first = new FileInputStream(f);
        FileInputStream second = new FileInputStream(first.getFD());
        row("shared.read", () -> second.read());
        row("shared.first.read", () -> first.read());
        row("shared.close second", () -> { second.close(); return "ok"; });
        row("shared.first.read closed", () -> first.read());
        row("shared.fd.valid", () -> first.getFD().valid());

        row("fd.new.valid", () -> new FileDescriptor().valid());
        row("fd.new.sync", () -> { new FileDescriptor().sync(); return "ok"; });

        String r = dir + "/r.bin";
        row("raf bad mode", () -> new RandomAccessFile(r, "x"));
        row("raf bad mode rwx", () -> new RandomAccessFile(r, "rwx"));
        row("raf r missing", () -> new RandomAccessFile(r, "r"));
        row("raf directory", () -> new RandomAccessFile(dir, "rw"));
        RandomAccessFile raf = new RandomAccessFile(r, "rw");
        row("raf.length new", () -> raf.length());
        row("raf.writeInt", () -> { raf.writeInt(-123456789); return raf.getFilePointer(); });
        row("raf.writeLong", () -> { raf.writeLong(0x0102030405060708L); return raf.getFilePointer(); });
        row("raf.writeShort", () -> { raf.writeShort(0x18765); return raf.getFilePointer(); });
        row("raf.writeChar", () -> { raf.writeChar('€'); return raf.getFilePointer(); });
        row("raf.writeBoolean", () -> { raf.writeBoolean(true); return raf.getFilePointer(); });
        row("raf.writeByte", () -> { raf.writeByte(0x1ff); return raf.getFilePointer(); });
        row("raf.writeFloat", () -> { raf.writeFloat(-1.5f); return raf.getFilePointer(); });
        row("raf.writeDouble", () -> { raf.writeDouble(Math.PI); return raf.getFilePointer(); });
        row("raf.writeFloat NaN", () -> { raf.writeFloat(Float.NaN); return raf.getFilePointer(); });
        row("raf.writeBytes", () -> { raf.writeBytes("héllo"); return raf.getFilePointer(); });
        row("raf.writeChars", () -> { raf.writeChars("h€😀"); return raf.getFilePointer(); });
        row("raf.writeUTF", () -> { raf.writeUTF("hé\u0000€😀"); return raf.getFilePointer(); });
        row("raf.write(bytes)", () -> { raf.write("line1\r\nline2\rline3\nlast".getBytes(StandardCharsets.ISO_8859_1)); return raf.getFilePointer(); });
        row("raf.length", () -> raf.length());
        row("raf.seek(-1)", () -> { raf.seek(-1); return "ok"; });
        row("raf.seek(0)", () -> { raf.seek(0); return raf.getFilePointer(); });
        row("raf.readInt", () -> raf.readInt());
        row("raf.readLong", () -> raf.readLong());
        row("raf.readShort", () -> raf.readShort());
        row("raf.readChar", () -> (int) raf.readChar());
        row("raf.readBoolean", () -> raf.readBoolean());
        row("raf.readByte", () -> raf.readByte());
        row("raf.readFloat", () -> raf.readFloat());
        row("raf.readDouble", () -> raf.readDouble());
        row("raf.readFloat NaN bits", () -> Float.floatToRawIntBits(raf.readFloat()));
        row("raf.readFully(5)", () -> { byte[] b = new byte[5]; raf.readFully(b); return bytes(b, 5); });
        row("raf.skipBytes(2)", () -> raf.skipBytes(2));
        row("raf.skipBytes(-4)", () -> raf.skipBytes(-4));
        row("raf.readChar 2", () -> (int) raf.readChar());
        row("raf.readUnsignedShort", () -> raf.readUnsignedShort());
        row("raf.readChar 4", () -> (int) raf.readChar());
        row("raf.readUTF", () -> raf.readUTF());
        row("raf.readLine 1", () -> raf.readLine());
        row("raf.readLine 2", () -> raf.readLine());
        row("raf.readLine 3", () -> raf.readLine());
        row("raf.readLine 4", () -> raf.readLine());
        row("raf.readLine end", () -> raf.readLine());
        row("raf.read at end", () -> raf.read());
        row("raf.readUnsignedByte at end", () -> raf.readUnsignedByte());
        row("raf.readInt at end", () -> raf.readInt());
        row("raf.skipBytes at end", () -> raf.skipBytes(3));
        row("raf.seek(1000)", () -> { raf.seek(1000); return raf.getFilePointer(); });
        row("raf.read past end", () -> raf.read());
        row("raf.write past end", () -> { raf.write(7); return raf.length(); });
        row("raf.setLength(10)", () -> { raf.setLength(10); return raf.getFilePointer() + " " + raf.length(); });
        row("raf.seek(4)", () -> { raf.seek(4); return raf.getFilePointer(); });
        row("raf.setLength(20)", () -> { raf.setLength(20); return raf.getFilePointer() + " " + raf.length(); });
        row("raf.setLength(2)", () -> { raf.setLength(2); return raf.getFilePointer() + " " + raf.length(); });
        row("raf.setLength(-1)", () -> { raf.setLength(-1); return "ok"; });
        row("raf.read(buf,0,8)", () -> { raf.seek(0); int n = raf.read(buf, 0, 8); return n + " " + bytes(buf, n); });
        row("raf.read(buf,-1,1)", () -> raf.read(buf, -1, 1));
        row("raf.readFully EOF", () -> { raf.seek(0); raf.readFully(new byte[5]); return "ok"; });
        row("raf.getFD.valid", () -> raf.getFD().valid());
        row("raf.close", () -> { raf.close(); return "ok"; });
        row("raf.close again", () -> { raf.close(); return "ok"; });
        row("raf.getFilePointer closed", () -> raf.getFilePointer());
        row("raf.length closed", () -> raf.length());
        row("raf.seek closed", () -> { raf.seek(0); return "ok"; });
        row("raf.read closed", () -> raf.read());
        row("raf.write closed", () -> { raf.write(1); return "ok"; });
        row("raf.setLength closed", () -> { raf.setLength(1); return "ok"; });
        row("raf.getFD.valid closed", () -> raf.getFD().valid());
        row("raf r write", () -> { try (RandomAccessFile ro = new RandomAccessFile(r, "r")) { ro.write(1); return "ok"; } });
        row("raf r setLength", () -> { try (RandomAccessFile ro = new RandomAccessFile(r, "r")) { ro.setLength(0); return "ok"; } });
        row("raf rws", () -> { try (RandomAccessFile s = new RandomAccessFile(r, "rws")) { s.write(9); return s.length(); } });
        row("raf rwd", () -> { try (RandomAccessFile s = new RandomAccessFile(new File(r), "rwd")) { s.seek(1); s.write(8); return s.length(); } });

        for (String name : new String[] {"a.bin", "r.bin"}) new File(dir, name).delete();
        new File(dir).delete();
        Files.write(Path.of(a[0]), lines, StandardCharsets.UTF_8);
    }
}
