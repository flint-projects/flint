// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package flint.jtree;

import java.nio.file.Path;

import com.sun.source.util.JavacTask;
import com.sun.source.util.Plugin;

/**
 * The javac plugin: {@code javac -Xplugin:"FlintJtree out=DIR root=DIR" -Xjcov ...} writes one
 * {@code flint.jtree/1} file per compilation unit under {@code out}. {@code -Xjcov} keeps end positions, which the
 * schema needs to mark javac's implicit nodes; the driver ({@link Main}) runs javac through its API and also records
 * each unit's diagnostics.
 */
public final class JtreePlugin implements Plugin {
    @Override
    public String getName() {
        return "FlintJtree";
    }

    @Override
    public void init(JavacTask task, String... args) {
        Path out = Path.of("jtree");
        Path root = null;
        for (String a : args) {
            if (a.startsWith("out=")) {
                out = Path.of(a.substring(4));
            } else if (a.startsWith("root=")) {
                try {
                    root = Path.of(a.substring(5)).toRealPath();
                } catch (java.io.IOException e) {
                    throw new IllegalArgumentException("FlintJtree: " + e);
                }
            } else {
                throw new IllegalArgumentException("FlintJtree: unknown option " + a);
            }
        }
        task.addTaskListener(new Collector(task, out, root, null, null));
    }
}
