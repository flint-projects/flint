// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"strings"
	"testing"
)

// TestStaleAggregateImportsAreDropped: an in-place emit imports a type from its leaf, so the aggregate import left
// from before the leaf split loses that name, and a name nothing uses any more, and goes once it names nothing.
func TestStaleAggregateImportsAreDropped(t *testing.T) {
	text := strings.Join([]string{
		"module flint.javax.crypto.keygenerator;",
		"",
		"import flint.java.io : File;",
		"import flint.java.util : Iterator, Locale;",
		"import flint.java.util.iterator : Iterator;",
		"import flint.java.security.provider : Provider;",
		"",
		"Locale where(Iterator it, Provider p) { return Locale.init; }",
	}, "\n")
	stale := map[string]bool{"import flint.java.io : File;": true, "import flint.java.util : Iterator, Locale;": true}
	got := pruneImports(text, stale)
	want := strings.Join([]string{
		"module flint.javax.crypto.keygenerator;",
		"",
		"import flint.java.util : Locale;",
		"import flint.java.util.iterator : Iterator;",
		"import flint.java.security.provider : Provider;",
		"",
		"Locale where(Iterator it, Provider p) { return Locale.init; }",
	}, "\n")
	if got != want {
		t.Fatalf("got\n%s", got)
	}
}
