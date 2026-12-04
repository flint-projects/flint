// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"testing"

	"flint/tools/porter/internal/ir"
)

// TestO4PrintedGolden prints the o4 case's last dump (stage O: the engine beside its façade, F1's ()-templates) as D
// modules (modules.expected) and compiles them on each compiler on PATH, with and without the instances a user
// writes, so the split and the templates are D the compilers accept. FLINT_IR_UPDATE=1 rewrites the expected file.
func TestO4PrintedGolden(t *testing.T) {
	dir := "../../testdata/ir/cases/o4"
	dumps, err := filepath.Glob(filepath.Join(dir, "ir", "*"))
	if err != nil || len(dumps) == 0 {
		t.Fatal("no dumps", err)
	}
	last := dumps[len(dumps)-1]
	if filepath.Base(last) != "17-O4" {
		t.Fatalf("last dump %s", last)
	}
	c, err := ir.ReadDir(last)
	if err != nil {
		t.Fatal(err)
	}
	p := &Printer{Root: "../../../.."}
	byModule := map[string][]*ir.Unit{}
	for _, u := range c.Units {
		byModule[u.DModule] = append(byModule[u.DModule], u)
	}
	var names []string
	for m := range byModule {
		names = append(names, m)
	}
	sort.Strings(names)
	var b strings.Builder
	src := t.TempDir()
	for _, m := range names {
		text, err := p.ModuleText(byModule[m])
		if err != nil {
			t.Fatalf("%s: %v", m, err)
		}
		b.WriteString("==== " + m + "\n" + text)
		path := filepath.Join(src, strings.ReplaceAll(m, ".", "/")+".d")
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	want := filepath.Join(dir, "modules.expected")
	if os.Getenv("FLINT_IR_UPDATE") != "" {
		if err := os.WriteFile(want, []byte(b.String()), 0o644); err != nil {
			t.Fatal(err)
		}
	} else if expected, _ := os.ReadFile(want); b.String() != string(expected) {
		t.Errorf("%s differs (FLINT_IR_UPDATE=1 rewrites it):\n%s", want, b.String())
	}
	// a module of the package (nextIndex is package-private): Box!X's façade members and the engine's through the
	// façade, the façade as its engine, F1's members by IFTI
	use := `module flint.o4use;

import flint.o4 : Box, ErasedBox, Pair;

@safe:

final class Item
{
}

int use()
{
    auto box = new Box!Item(2);
    ErasedBox engine = box;
    auto item = new Item;
    const offered = box.offer(item) && box.offer(item) && !box.offer(item);
    const same = box.either(item, null) is item && box.pick(item, null) is item;
    return (offered && same && engine.size() == 2 && box.isFull() ? 1 : 0) + Box!Item.nextIndex(1, 9) +
        Pair!Item.twice(3) + (new Pair!Item().self(item) is item ? 1 : 0);
}

unittest
{
    assert(use() == 1 + 3 + 6 + 1);
}
`
	if err := os.WriteFile(filepath.Join(src, "flint", "o4use.d"), []byte(use), 0o644); err != nil {
		t.Fatal(err)
	}
	for _, compiler := range Compilers {
		if _, err := exec.LookPath(compiler); err != nil {
			t.Logf("no %s on PATH: compile check skipped", compiler)
			continue
		}
		out := t.TempDir()
		args := []string{"-unittest", "-main", "-i", "-preview=dip1000", "-I" + src, "-of=" + filepath.Join(out, "o4use"),
			filepath.Join(src, "flint", "o4use.d")}
		cmd := exec.Command(compiler, args...)
		cmd.Dir, cmd.Env = out, CompilerEnv()
		if text, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("%s: the stage-O modules don't build: %v\n%s", compiler, err, text)
		}
		if text, err := exec.Command(filepath.Join(out, "o4use")).CombinedOutput(); err != nil {
			t.Fatalf("%s: the use test fails: %v\n%s", compiler, err, text)
		}
	}
}
