// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package flint.jtree;

import java.io.IOException;
import java.io.StringWriter;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

import javax.tools.Diagnostic;
import javax.tools.DiagnosticListener;
import javax.tools.JavaCompiler;
import javax.tools.JavaFileObject;
import javax.tools.StandardJavaFileManager;
import javax.tools.ToolProvider;

import com.sun.source.util.JavacTask;

/**
 * Runs the pinned javac through its API over a list of compilation jobs and writes {@code flint.jtree/1} files.
 *
 * <pre>
 * java -cp jtree.jar flint.jtree.Main --out DIR --root DIR [--threads N] [--summary FILE] JOBS
 * </pre>
 *
 * JOBS is a text file: {@code job NAME} starts a job, then {@code opt OPTION} lines (one javac argument each) and
 * {@code file PATH} lines. Every job runs javac to the end of flow analysis only (no class files). The summary
 * lists, per job, the units written, the units with errors and javac's diagnostics that name no unit.
 */
public final class Main {
    private Main() {
    }

    record Job(String name, List<String> options, List<String> files, List<String> names) {
    }

    static List<Job> read(Path file) throws IOException {
        List<Job> jobs = new ArrayList<>();
        Job cur = null;
        for (String raw : Files.readAllLines(file, StandardCharsets.UTF_8)) {
            String line = raw.strip();
            if (line.isEmpty() || line.startsWith("#")) {
                continue;
            }
            int sp = line.indexOf(' ');
            String key = sp < 0 ? line : line.substring(0, sp);
            String val = sp < 0 ? "" : line.substring(sp + 1);
            switch (key) {
                case "job" -> {
                    cur = new Job(val, new ArrayList<>(), new ArrayList<>(), new ArrayList<>());
                    jobs.add(cur);
                }
                case "opt" -> cur.options().add(val);
                case "file" -> {
                    // file PATH [=> RECORDED]: a source compiled through a link records its real path
                    int arrow = val.indexOf(" => ");
                    cur.files().add(arrow < 0 ? val : val.substring(0, arrow));
                    cur.names().add(arrow < 0 ? null : val.substring(arrow + 4));
                }
                default -> throw new IOException(file + ": unknown line " + raw);
            }
        }
        return jobs;
    }

    static Json.Obj run(Job job, Path out, Path root) throws IOException {
        long t0 = System.nanoTime();
        JavaCompiler javac = ToolProvider.getSystemJavaCompiler();
        Map<URI, List<Diagnostic<? extends JavaFileObject>>> byFile = new HashMap<>();
        List<Diagnostic<? extends JavaFileObject>> global = new ArrayList<>();
        DiagnosticListener<JavaFileObject> listener = d -> {
            synchronized (byFile) {
                if (d.getSource() == null) {
                    global.add(d);
                } else {
                    byFile.computeIfAbsent(d.getSource().toUri(), k -> new ArrayList<>()).add(d);
                }
            }
        };
        Json.Obj summary = Json.obj().put("job", job.name()).put("files", job.files().size());
        try (StandardJavaFileManager fm = javac.getStandardFileManager(listener, Locale.ROOT, StandardCharsets.UTF_8)) {
            List<Path> paths = new ArrayList<>();
            Map<URI, String> recorded = new HashMap<>();
            for (int i = 0; i < job.files().size(); i++) {
                Path p = Path.of(job.files().get(i));
                paths.add(p);
                // a file without a recorded name records its real path relative to --root
                String name = job.names().get(i);
                if (name == null) {
                    Path real = p.toRealPath();
                    name = root != null && real.startsWith(root) ? root.relativize(real).toString()
                            : real.toString().replaceFirst("^/+", "");
                }
                recorded.put(p.toAbsolutePath().normalize().toUri(), name);
            }
            Iterable<? extends JavaFileObject> units = fm.getJavaFileObjectsFromPaths(paths);
            List<String> options = new ArrayList<>(job.options());
            // attribute and flow-analyze everything, even past errors, and stop before lowering
            options.add("-XDshould-stop.ifError=FLOW");
            options.add("-XDshould-stop.ifNoError=FLOW");
            options.add("-proc:none");
            options.add("-implicit:none");
            options.add("-nowarn");
            options.add("-Xlint:none");
            options.add("-Xmaxerrs");
            options.add("100000");
            StringWriter sink = new StringWriter();
            JavacTask task = (JavacTask) javac.getTask(sink, fm, listener, options, null, units);
            Collector collector = new Collector(task, out, root, fo -> {
                synchronized (byFile) {
                    List<Diagnostic<? extends JavaFileObject>> l = byFile.getOrDefault(fo.toUri(), List.of());
                    List<Diagnostic<? extends JavaFileObject>> sorted = new ArrayList<>(l);
                    sorted.sort((a, b) -> Long.compare(a.getPosition(), b.getPosition()));
                    return sorted;
                }
            }, fo -> recorded.get(fo.toUri()));
            task.addTaskListener(collector);
            boolean ok;
            try {
                ok = task.call();
            } catch (RuntimeException ex) {
                ok = false;
                summary.put("crash", ex.toString());
            }
            collector.flush();
            String said = sink.toString().strip();
            if (!said.isEmpty()) {
                // javac's own output: an abnormal end ("An exception has occurred in the compiler") stops the task
                summary.put("javacOutput", said.length() > 4000 ? said.substring(0, 4000) : said);
            }
            List<Object> written = Json.list();
            written.addAll(collector.written());
            written.sort(null);
            int withErrors = 0;
            List<Object> errorUnits = Json.list();
            synchronized (byFile) {
                for (Map.Entry<URI, List<Diagnostic<? extends JavaFileObject>>> e : byFile.entrySet()) {
                    if (e.getValue().stream().anyMatch(d -> d.getKind() == Diagnostic.Kind.ERROR)) {
                        withErrors++;
                        String n = recorded.get(e.getKey());
                        errorUnits.add(n != null ? n : Path.of(e.getKey()).getFileName().toString());
                    }
                }
            }
            errorUnits.sort(null);
            List<Object> globals = Json.list();
            for (Diagnostic<? extends JavaFileObject> d : global) {
                if (d.getKind() == Diagnostic.Kind.ERROR) {
                    globals.add(d.getMessage(Locale.ROOT));
                }
            }
            List<Object> failed = Json.list();
            failed.addAll(collector.failed());
            summary.put("ok", ok).put("written", written.size()).put("withErrors", withErrors)
                    .list("errorUnits", errorUnits).list("globalErrors", globals).list("serializerFailures", failed);
        }
        summary.put("ms", (System.nanoTime() - t0) / 1_000_000);
        return summary;
    }

    public static void main(String[] args) throws Exception {
        Path out = null, root = null, summaryFile = null, jobsFile = null;
        int threads = 4;
        for (int i = 0; i < args.length; i++) {
            switch (args[i]) {
                case "--out" -> out = Path.of(args[++i]);
                case "--root" -> root = Path.of(args[++i]).toRealPath();
                case "--threads" -> threads = Integer.parseInt(args[++i]);
                case "--summary" -> summaryFile = Path.of(args[++i]);
                default -> jobsFile = Path.of(args[i]);
            }
        }
        if (out == null || jobsFile == null) {
            System.err.println("usage: flint.jtree.Main --out DIR [--root DIR] [--threads N] [--summary FILE] JOBS");
            System.exit(2);
        }
        List<Job> jobs = read(jobsFile);
        ExecutorService pool = Executors.newFixedThreadPool(threads);
        List<Future<Json.Obj>> results = new ArrayList<>();
        final Path o = out, r = root;
        for (Job j : jobs) {
            results.add(pool.submit(() -> run(j, o, r)));
        }
        List<Object> all = Json.list();
        int units = 0, written = 0, withErrors = 0;
        for (Future<Json.Obj> f : results) {
            Json.Obj s = f.get();
            all.add(s);
            units += (Integer) s.get("files");
            written += s.get("written") instanceof Integer w ? w : 0;
            withErrors += s.get("withErrors") instanceof Integer w ? w : 0;
            System.out.println(s.get("job") + ": " + s.get("written") + "/" + s.get("files") + " units written, "
                    + s.get("withErrors") + " with errors, " + s.get("ms") + " ms");
        }
        pool.shutdown();
        Json.Obj total = Json.obj().put("schema", "flint.jtree-run/1").put("files", units).put("written", written)
                .put("withErrors", withErrors).put("jobs", all);
        if (summaryFile != null) {
            Files.writeString(summaryFile, Json.write(total), StandardCharsets.UTF_8);
        }
        System.out.println("total: " + written + "/" + units + " units written, " + withErrors + " with errors");
    }
}
