// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"strings"
	"testing"
)

// TestADeclaredNameBringsBackTheBasesOtherOverloads: BlockingQueue declares remove(Object) and inherits Queue's
// remove(); D would hide remove() (and AbstractExecutorService's submit(Runnable) the generic submit forms), so the
// generated type aliases the base's overload set back. A name whose every base signature the type declares, and
// Java's Object members, get no alias. The aliased D compiles and resolves both overloads on DMD and LDC.
func TestADeclaredNameBringsBackTheBasesOtherOverloads(t *testing.T) {
	member := "    /// Removes it.\n    bool remove(Any o);"
	params, ok := declaredParams(member, "remove")
	if !ok || strings.Join(params, ",") != "Any" {
		t.Fatal(params, ok)
	}
	queue := "flint.java.util.queue.Queue!(Object)"
	byBase := map[string]map[string][]DSig{queue: {
		"remove":   {{Returns: "E", Params: nil}, {Returns: "bool", Params: []string{"Any o"}}},
		"poll":     {{Returns: "E", Params: nil}},
		"offer":    {{Returns: "bool", Params: []string{"E e"}}},
		"toString": {{Returns: "string", Params: nil}},
	}}
	declared := map[string][][]string{"remove": {params}, "offer": {{"E"}}, "toString": {{"int"}},
		"take": {{}}}
	got := overloadAliases(declared, []string{"Queue!(E)"}, []string{queue}, byBase)
	if want := "alias remove = Queue!(E).remove;"; strings.Join(got, "|") != want {
		t.Fatalf("%q", got)
	}
	compileR13(t, `
interface Queue(E)
{
    E remove();
    bool remove(Object o);
}

interface BlockingQueue(E) : Queue!(E)
{
    bool remove(Object o);
    `+got[0]+`
}

void use(BlockingQueue!Object q)
{
    q.remove();
    q.remove(null);
}
`)
}
