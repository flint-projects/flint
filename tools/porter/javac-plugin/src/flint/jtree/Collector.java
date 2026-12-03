// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package flint.jtree;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Function;

import javax.lang.model.element.TypeElement;
import javax.tools.Diagnostic;
import javax.tools.JavaFileObject;

import com.sun.source.tree.ClassTree;
import com.sun.source.tree.CompilationUnitTree;
import com.sun.source.tree.Tree;
import com.sun.source.util.JavacTask;
import com.sun.source.util.TaskEvent;
import com.sun.source.util.TaskListener;
import com.sun.source.util.TreePath;
import com.sun.source.util.Trees;

/**
 * Listens for javac's ANALYZE events and writes one {@code flint.jtree/1} file per compilation unit once every
 * top-level class of the unit is attributed and flow-analyzed. Each class is serialized at its own event, before
 * javac lowers it.
 */
public final class Collector implements TaskListener {
    /** The schema id every unit file carries. */
    public static final String SCHEMA = "flint.jtree/1";

    private final JavacTask task;
    private final Trees trees;
    private final Path out;
    private final Path root;
    private final Function<JavaFileObject, List<Diagnostic<? extends JavaFileObject>>> diagnostics;
    private final Function<JavaFileObject, String> names;
    private final Map<CompilationUnitTree, Unit> units = new IdentityHashMap<>();
    private final Map<CompilationUnitTree, Boolean> finished = new IdentityHashMap<>();
    private final List<String> written = new ArrayList<>();
    private final List<String> failed = new ArrayList<>();

    private static final class Unit {
        final List<ClassTree> classes = new ArrayList<>();
        final Map<ClassTree, Json.Obj> done = new IdentityHashMap<>();
        int errorTypes;
        String module;
        final java.util.TreeMap<String, String> binaries = new java.util.TreeMap<>();
    }

    /**
     * @param out the directory the unit files go under, mirroring each source's path relative to {@code root}
     * @param diagnostics the compiler's diagnostics for a source file, or null (plugin mode: none are known)
     * @param names the recorded path of a source file (null: its real path relative to {@code root}), for sources
     *     compiled through links
     */
    public Collector(JavacTask task, Path out, Path root,
            Function<JavaFileObject, List<Diagnostic<? extends JavaFileObject>>> diagnostics,
            Function<JavaFileObject, String> names) {
        this.names = names;
        this.task = task;
        this.trees = Trees.instance(task);
        this.out = out;
        this.root = root;
        this.diagnostics = diagnostics;
    }

    /** The relative paths of the unit files written so far. */
    public List<String> written() {
        return written;
    }

    /** The units whose serialization threw, with the exception. */
    public List<String> failed() {
        return failed;
    }

    @Override
    public void started(TaskEvent e) {
    }

    @Override
    public void finished(TaskEvent e) {
        if (e.getKind() == TaskEvent.Kind.ANALYZE) {
            analyzed(e.getCompilationUnit(), e.getTypeElement());
        } else if (e.getKind() == TaskEvent.Kind.COMPILATION) {
            flush();
        }
    }

    private Unit unit(CompilationUnitTree cu) {
        return units.computeIfAbsent(cu, k -> {
            Unit u = new Unit();
            for (Tree t : cu.getTypeDecls()) {
                if (t instanceof ClassTree c) {
                    u.classes.add(c);
                }
            }
            return u;
        });
    }

    private void analyzed(CompilationUnitTree cu, TypeElement te) {
        if (cu == null || te == null || finished.containsKey(cu)) {
            return;
        }
        if (names != null && names.apply(cu.getSourceFile()) == null) {
            return; // a source javac read from the source path, not one the driver was given
        }
        Unit u = unit(cu);
        if (u.module == null) {
            var m = task.getElements().getModuleOf(te);
            u.module = m == null || m.isUnnamed() ? "" : m.getQualifiedName().toString();
        }
        Tree tree = trees.getTree(te);
        if (!(tree instanceof ClassTree c) || !u.classes.contains(c) || u.done.containsKey(c)) {
            return;
        }
        boolean endPositions = endPositions(cu);
        UnitWriter w = new UnitWriter(trees, task.getTypes(), task.getElements(), cu, endPositions);
        try {
            u.done.put(c, w.classDecl(new TreePath(new TreePath(cu), c), c, te));
        } catch (RuntimeException ex) {
            failed.add(relative(cu) + ": " + ex);
            u.done.put(c, Json.obj().put("k", "failed").put("name", te.getQualifiedName().toString())
                    .put("error", ex.toString()));
        }
        u.errorTypes += w.errorTypes;
        u.binaries.putAll(w.binaries());
        if (u.done.size() == u.classes.size()) {
            write(cu, u, false);
            units.remove(cu);
            finished.put(cu, true);
        }
    }

    /** Writes the units javac stopped before finishing (an error before ANALYZE), marked incomplete. */
    public void flush() {
        for (Map.Entry<CompilationUnitTree, Unit> e : new ArrayList<>(units.entrySet())) {
            write(e.getKey(), e.getValue(), true);
        }
        units.clear();
    }

    private boolean endPositions(CompilationUnitTree cu) {
        for (Tree t : cu.getTypeDecls()) {
            return trees.getSourcePositions().getEndPosition(cu, t) >= 0;
        }
        return false;
    }

    private String relative(CompilationUnitTree cu) {
        if (names != null) {
            String n = names.apply(cu.getSourceFile());
            if (n != null) {
                return n;
            }
        }
        URI uri = cu.getSourceFile().toUri();
        Path p;
        try {
            p = Path.of(uri).toRealPath();
        } catch (IOException | RuntimeException ex) {
            p = Path.of(uri);
        }
        if (root != null && p.startsWith(root)) {
            return root.relativize(p).toString();
        }
        return p.toString().replaceFirst("^/+", "");
    }

    private void write(CompilationUnitTree cu, Unit u, boolean incomplete) {
        String rel = relative(cu);
        Json.Obj o = Json.obj().put("schema", SCHEMA).put("source", rel)
                .put("module", u.module == null ? "" : u.module)
                .put("package", cu.getPackageName() == null ? "" : cu.getPackageName().toString())
                .put("endPositions", endPositions(cu)).flag("incomplete", incomplete);
        List<Object> diags = Json.list();
        int errors = 0;
        if (diagnostics != null) {
            for (Diagnostic<? extends JavaFileObject> d : diagnostics.apply(cu.getSourceFile())) {
                if (d.getKind() != Diagnostic.Kind.ERROR) {
                    continue;
                }
                errors++;
                diags.add(Json.obj().put("line", d.getLineNumber()).put("col", d.getColumnNumber())
                        .put("code", d.getCode()).put("message", d.getMessage(java.util.Locale.ROOT)));
            }
        }
        o.put("errors", errors).put("errorTypes", u.errorTypes).list("diagnostics", diags);
        if (!u.binaries.isEmpty()) {
            Json.Obj b = Json.obj();
            for (Map.Entry<String, String> e : u.binaries.entrySet()) {
                b.put(e.getKey(), e.getValue());
            }
            o.put("binaries", b);
        }
        List<Object> types = Json.list();
        for (ClassTree c : u.classes) {
            Json.Obj t = u.done.get(c);
            if (t != null) {
                types.add(t);
            }
        }
        o.put("types", types);
        Path file = out.resolve(rel + ".jtree.json");
        try {
            Files.createDirectories(file.getParent());
            Files.writeString(file, Json.write(o), StandardCharsets.UTF_8);
        } catch (IOException ex) {
            throw new UncheckedIOException(ex);
        }
        written.add(rel);
    }
}
