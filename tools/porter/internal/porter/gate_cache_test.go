// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// The gate's result cache (gate_cache.go): a hit gives the recorded bytes back, and a change to any input misses.

func write(t *testing.T, path, text string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestTreeDigestSeesEveryChange(t *testing.T) {
	dir := t.TempDir()
	write(t, filepath.Join(dir, "a", "x.d"), "module a.x;\n")
	write(t, filepath.Join(dir, "b.d"), "module b;\n")
	digest := func() string {
		t.Helper()
		sum, err := NewResultCache("", "").TreeDigest(dir) // a fresh cache: no memo between calls
		if err != nil {
			t.Fatal(err)
		}
		return sum
	}
	seen := map[string]string{}
	expect := func(what string) {
		t.Helper()
		sum := digest()
		if sum != digest() {
			t.Fatalf("%s: the digest is not stable", what)
		}
		if previous, ok := seen[sum]; ok {
			t.Fatalf("%s: same digest as %s", what, previous)
		}
		seen[sum] = what
	}
	expect("initial")
	write(t, filepath.Join(dir, "b.d"), "module b; \n")
	expect("content")
	write(t, filepath.Join(dir, "a", "y.d"), "module a.y;\n")
	expect("a new file")
	if err := os.Rename(filepath.Join(dir, "a", "y.d"), filepath.Join(dir, "a", "z.d")); err != nil {
		t.Fatal(err)
	}
	expect("a rename")
	if err := os.Chmod(filepath.Join(dir, "b.d"), 0o755); err != nil {
		t.Fatal(err)
	}
	expect("a mode")
	if err := os.Mkdir(filepath.Join(dir, "empty"), 0o755); err != nil {
		t.Fatal(err)
	}
	expect("a new directory")
	other := t.TempDir()
	write(t, filepath.Join(other, "c.d"), "module c;\n")
	if err := os.Symlink(other, filepath.Join(dir, "link")); err != nil {
		t.Fatal(err)
	}
	expect("a symlink")
	write(t, filepath.Join(other, "c.d"), "module c; // changed\n")
	expect("a change behind a symlink")
	missing := filepath.Join(dir, "missing")
	a, _ := NewResultCache("", "").TreeDigest(missing)
	write(t, filepath.Join(missing, "m.d"), "")
	if b, _ := NewResultCache("", "").TreeDigest(missing); a == b {
		t.Fatal("a directory that appears keeps the missing directory's digest")
	}
}

// fakeTools puts a fake D compiler `fakedc` and a fake `dub` on PATH. The compiler's -v names a configuration
// whose import directory it prints; a probe prints every -I root's files and its probe file on stdout, its working
// directory on stderr, and exits with the status in <first root>/status, counting its runs in count.
func fakeTools(t *testing.T) (bin, count string) {
	t.Helper()
	bin = t.TempDir()
	count = filepath.Join(bin, "count")
	write(t, filepath.Join(bin, "fakedc.conf"), "[Environment]\nDFLAGS=-I%@P%/import\n")
	write(t, filepath.Join(bin, "import", "object.d"), "module object;\n")
	script := `#!/bin/sh
if [ "$1" = "-v" ]; then
  printf 'binary    fakedc\nversion   v1\nconfig    ` + bin + `/fakedc.conf\nparse     x\n'
  exit 0
fi
echo run >> ` + count + `
status=0
for a in "$@"; do
  case "$a" in
    -I*) d="${a#-I}"; [ -f "$d/status" ] && [ "$status" = 0 ] && status=$(cat "$d/status"); find "$d" -type f | sort | while read f; do echo "== $f"; cat "$f"; done ;;
    -*) ;;
    *) cat "$a" ;;
  esac
done
echo "in $PWD" >&2
exit $status
`
	write(t, filepath.Join(bin, "fakedc"), script)
	write(t, filepath.Join(bin, "dub"), "#!/bin/sh\nif [ \"$1\" = --version ]; then echo 'DUB version fake'; exit 0; fi\n"+
		"echo run >> "+count+"\necho \"testing in $PWD with $DUB_HOME\"\nexit $(cat "+filepath.Join(bin, "dub-status")+")\n")
	write(t, filepath.Join(bin, "dub-status"), "0\n")
	for _, f := range []string{"fakedc", "dub"} {
		if err := os.Chmod(filepath.Join(bin, f), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	t.Setenv("PATH", bin+string(os.PathListSeparator)+os.Getenv("PATH"))
	return bin, count
}

func runs(t *testing.T, count string) int {
	data, _ := os.ReadFile(count)
	return strings.Count(string(data), "run")
}

func TestProbeCacheHitIsTheRecordedOutputAndAnyChangeMisses(t *testing.T) {
	bin, count := fakeTools(t)
	store := t.TempDir()
	scratchParent := t.TempDir()
	root := filepath.Join(t.TempDir(), "root")
	write(t, filepath.Join(root, "flint", "m.d"), "module flint.m;\n")
	early := filepath.Join(t.TempDir(), "early")
	if err := os.MkdirAll(early, 0o755); err != nil {
		t.Fatal(err)
	}
	gate := t.TempDir()
	write(t, filepath.Join(gate, "porter_describe.d"), "module porter_describe;\n")
	n := 0
	// probe is one probe as a gate run makes it: a fresh cache, its own scratch directory and probe directory.
	probe := func(text string, env ...string) (*Run, *ResultCache) {
		t.Helper()
		n++
		scratch := filepath.Join(scratchParent, "run", strings.Repeat("x", n)) // a different path each run
		dir := filepath.Join(scratch, "describe", "describe-1")
		write(t, filepath.Join(dir, "probe.d"), text)
		c := NewResultCache(store, scratch)
		args := []string{"-o-", "-I" + early, "-I" + root, "-I" + gate, filepath.Join(dir, "probe.d")}
		r, err := c.Probe("fakedc", args, dir, append(os.Environ(), env...), dir)
		if err != nil {
			t.Fatal(err)
		}
		if !strings.Contains(string(r.Stderr), "in "+dir) {
			t.Fatalf("the output names %q, not this run's probe directory %s", r.Stderr, dir)
		}
		return r, c
	}
	first, c := probe("module probe;\n")
	if c.Misses.Load() != 1 || c.Stores.Load() != 1 || runs(t, count) != 1 {
		t.Fatalf("first probe: %d misses, %d stores, %d runs", c.Misses.Load(), c.Stores.Load(), runs(t, count))
	}
	again, c := probe("module probe;\n")
	if c.Hits.Load() != 1 || runs(t, count) != 1 {
		t.Fatalf("second probe: %d hits, %d runs", c.Hits.Load(), runs(t, count))
	}
	if !bytes.Equal(first.Stdout, again.Stdout) || again.Code != first.Code || again.Failed {
		t.Fatalf("a hit gave other bytes:\n%s\n----\n%s", first.Stdout, again.Stdout)
	}
	missesAfter := func(what string, change func(), env ...string) {
		t.Helper()
		change()
		before := runs(t, count)
		_, c := probe("module probe;\n", env...)
		if c.Hits.Load() != 0 || runs(t, count) != before+1 {
			t.Fatalf("%s: the probe was reused", what)
		}
		if _, c := probe("module probe;\n", env...); c.Hits.Load() != 1 {
			t.Fatalf("%s: the new result was not recorded", what)
		}
	}
	missesAfter("a root's file", func() { write(t, filepath.Join(root, "flint", "m.d"), "module flint.m; int x;\n") })
	missesAfter("a module shadowing a later root", func() { write(t, filepath.Join(early, "flint", "m.d"), "module flint.m;\n") })
	missesAfter("the describe template", func() { write(t, filepath.Join(gate, "porter_describe.d"), "module porter_describe; //\n") })
	missesAfter("the compiler's import directory", func() { write(t, filepath.Join(bin, "import", "object.d"), "module object; //\n") })
	missesAfter("the compiler's configuration", func() {
		write(t, filepath.Join(bin, "fakedc.conf"), "[Environment]\nDFLAGS=-I%@P%/import -version=X\n")
	})
	missesAfter("the compiler binary", func() {
		data, _ := os.ReadFile(filepath.Join(bin, "fakedc"))
		write(t, filepath.Join(bin, "fakedc"), string(data)+"# changed\n")
		os.Chmod(filepath.Join(bin, "fakedc"), 0o755)
	})
	missesAfter("a compiler variable", func() {}, "DFLAGS=-O")
	before := runs(t, count)
	if _, c := probe("module probe; // other\n"); c.Hits.Load() != 0 || runs(t, count) != before+1 {
		t.Fatal("another probe text was reused")
	}
	// A failing probe is recorded with its status.
	write(t, filepath.Join(early, "status"), "1\n")
	failed, _ := probe("module probe;\n")
	replayed, c := probe("module probe;\n")
	if !failed.Failed || failed.Code != 1 || !replayed.Failed || replayed.Code != 1 || c.Hits.Load() != 1 ||
		!bytes.Equal(failed.Stdout, replayed.Stdout) {
		t.Fatalf("a failing probe: first %+v, replayed %+v (%d hits)", failed.Code, replayed.Code, c.Hits.Load())
	}
	// A probe killed by a signal is never recorded.
	write(t, filepath.Join(early, "status"), "0\n")
	script, _ := os.ReadFile(filepath.Join(bin, "fakedc"))
	write(t, filepath.Join(bin, "fakedc"), strings.Replace(string(script), "exit $status", "kill -9 $$", 1))
	os.Chmod(filepath.Join(bin, "fakedc"), 0o755)
	killed, c := probe("module probe;\n")
	if killed.Code >= 0 || c.Stores.Load() != 0 {
		t.Fatalf("a killed probe: code %d, %d stores", killed.Code, c.Stores.Load())
	}
}

func TestProbeOutputNamingTheScratchDirectoryIsNotRecorded(t *testing.T) {
	_, count := fakeTools(t)
	store, scratch := t.TempDir(), t.TempDir()
	dir := filepath.Join(scratch, "describe-1")
	other := filepath.Join(scratch, "another")
	write(t, filepath.Join(other, "a.d"), "module a;\n")
	write(t, filepath.Join(dir, "probe.d"), "module probe;\n")
	// The -I root lies under the scratch directory but isn't relocated: its path in the command line and the
	// output can't be put back, so the probe runs without the cache.
	c := NewResultCache(store, scratch)
	if _, err := c.Probe("fakedc", []string{"-I" + other, filepath.Join(dir, "probe.d")}, dir, os.Environ(), dir); err != nil {
		t.Fatal(err)
	}
	if c.Stores.Load() != 0 || runs(t, count) != 1 {
		t.Fatalf("a probe naming an unrelocated scratch path was recorded (%d stores)", c.Stores.Load())
	}
}

// testRepo is a git checkout with one tracked package file.
func testRepo(t *testing.T) string {
	t.Helper()
	root := t.TempDir()
	write(t, filepath.Join(root, "dub.sdl"), "name \"flint\"\n")
	write(t, filepath.Join(root, "pkg", "source", "flint", "p.d"), "module flint.p;\n")
	for _, args := range [][]string{{"init", "-q"}, {"add", "-A"}} {
		cmd := exec.Command("git", args...)
		cmd.Dir = root
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("git %v: %v %s", args, err, out)
		}
	}
	return root
}

func TestPackageTestReusesOnlyAPassWithTheSameInputs(t *testing.T) {
	if _, err := exec.LookPath("git"); err != nil {
		t.Skip("git is not on PATH")
	}
	bin, count := fakeTools(t)
	if err := os.Symlink(filepath.Join(bin, "fakedc"), filepath.Join(bin, "dmd")); err != nil {
		t.Fatal(err)
	}
	root := testRepo(t)
	store := t.TempDir()
	scratchParent := t.TempDir()
	n := 0
	// test is one gate run's packageTest: a fresh gate, cache and scratch directory.
	test := func(spliced map[string]string) (bool, string, int, *ResultCache) {
		t.Helper()
		n++
		scratch := filepath.Join(scratchParent, strings.Repeat("s", n))
		c := NewResultCache(store, scratch)
		g := &Gate{Repo: NewRepo(root), Results: c}
		built := 0
		dir := filepath.Join(scratch, "tests", "spliced-pkg-dmd")
		ok, log := g.packageTest(dir, spliced, "pkg", "dmd", func(d string) {
			built++
			g.HardlinkTree(d)
		})
		if strings.Contains(log, "testing in") && !strings.Contains(log, "testing in "+dir) {
			t.Fatalf("the log names another tree: %s", log)
		}
		return ok, log, built, c
	}
	ok, log, built, _ := test(nil)
	if !ok || built != 1 || runs(t, count) != 1 {
		t.Fatalf("first run: ok %v, built %d, runs %d", ok, built, runs(t, count))
	}
	ok2, log2, built, c := test(nil)
	if !ok2 || built != 0 || runs(t, count) != 1 || c.TestHits.Load() != 1 {
		t.Fatalf("an unchanged tree ran again: built %d, runs %d", built, runs(t, count))
	}
	if strings.ReplaceAll(log, "/s/tests/", "/ss/tests/") != log2 {
		t.Fatalf("a reused pass gave another log:\n%s\n----\n%s", log, log2)
	}
	spliced := map[string]string{filepath.Join(root, "pkg", "source", "flint", "p.d"): "module flint.p; int x;\n"}
	if _, _, built, _ := test(spliced); built != 1 || runs(t, count) != 2 {
		t.Fatal("a spliced tree reused the pristine tree's pass")
	}
	if _, _, built, _ := test(spliced); built != 0 {
		t.Fatal("the same splice ran again")
	}
	write(t, filepath.Join(root, "pkg", "source", "flint", "p.d"), "module flint.p; // edited\n")
	if _, _, built, _ := test(nil); built != 1 {
		t.Fatal("an edited tracked file reused the earlier pass")
	}
	t.Setenv("DRT_GCOPT", "profile:1")
	if _, _, built, _ := test(nil); built != 1 {
		t.Fatal("a changed test environment reused the earlier pass")
	}
	// A failure is never recorded: the next run tests again.
	write(t, filepath.Join(bin, "dub-status"), "1\n")
	write(t, filepath.Join(root, "pkg", "source", "flint", "p.d"), "module flint.p; // failing\n")
	before := runs(t, count)
	if ok, _, _, _ := test(nil); ok {
		t.Fatal("the failing run passed")
	}
	if ok, _, built, _ := test(nil); ok || built != 1 || runs(t, count) != before+2 {
		t.Fatal("a failure was reused across runs")
	}
}

func TestPackageTestSharesARunWithinAGateRun(t *testing.T) {
	if _, err := exec.LookPath("git"); err != nil {
		t.Skip("git is not on PATH")
	}
	bin, count := fakeTools(t)
	if err := os.Symlink(filepath.Join(bin, "fakedc"), filepath.Join(bin, "dmd")); err != nil {
		t.Fatal(err)
	}
	write(t, filepath.Join(bin, "dub-status"), "1\n")
	root := testRepo(t)
	scratch := t.TempDir()
	g := &Gate{Repo: NewRepo(root), Results: NewResultCache("", scratch)} // no persistent store
	build := func(d string) { g.HardlinkTree(d) }
	first := filepath.Join(scratch, "typerow", "tests", "pristine-pkg-dmd")
	second := filepath.Join(scratch, "beans", "tests", "pristine-pkg-dmd")
	ok1, log1 := g.packageTest(first, nil, "pkg", "dmd", build)
	ok2, log2 := g.packageTest(second, nil, "pkg", "dmd", build)
	if ok1 || ok2 || runs(t, count) != 1 {
		t.Fatalf("the same pristine tree ran %d times in one gate run", runs(t, count))
	}
	if log2 != strings.ReplaceAll(log1, first, second) || !strings.Contains(log2, second) {
		t.Fatalf("the shared log does not name the second tree:\n%s", log2)
	}
}

func TestTestKeyCoversTheTreeAndTheTools(t *testing.T) {
	if _, err := exec.LookPath("git"); err != nil {
		t.Skip("git is not on PATH")
	}
	bin, _ := fakeTools(t)
	for _, c := range []string{"dmd", "ldc2"} {
		if err := os.Symlink(filepath.Join(bin, "fakedc"), filepath.Join(bin, c)); err != nil {
			t.Fatal(err)
		}
	}
	root := testRepo(t)
	tracked := []string{"dub.sdl", "pkg/source/flint/p.d"}
	key := func(spliced map[string]string, pkg, compiler string, env ...string) string {
		t.Helper()
		k, err := NewResultCache("", "").TestKey(root, tracked, spliced, pkg, compiler, env)
		if err != nil {
			t.Fatal(err)
		}
		return k
	}
	base := key(nil, "pkg", "dmd")
	if base != key(nil, "pkg", "dmd") {
		t.Fatal("the key is not stable")
	}
	path := filepath.Join(root, "pkg", "source", "flint", "p.d")
	for what, other := range map[string]string{
		"a splice":         key(map[string]string{path: "module flint.p; int x;\n"}, "pkg", "dmd"),
		"another package":  key(nil, "other", "dmd"),
		"another compiler": key(nil, "pkg", "ldc2"),
		"the environment":  key(nil, "pkg", "dmd", "LANG=C"),
	} {
		if other == base {
			t.Errorf("%s keeps the key", what)
		}
	}
	if key(nil, "pkg", "dmd", "TERM=dumb") != base {
		t.Error("a terminal variable changed the key")
	}
	write(t, path, "module flint.p; // edited\n")
	if key(nil, "pkg", "dmd") == base {
		t.Error("an edited tracked file keeps the key")
	}
	edited := key(nil, "pkg", "dmd")
	native := t.TempDir()
	write(t, filepath.Join(native, "lib", "libx.a"), "x")
	if err := os.Symlink(native, filepath.Join(root, ".native")); err != nil {
		t.Fatal(err)
	}
	withNative := key(nil, "pkg", "dmd")
	write(t, filepath.Join(native, "lib", "libx.a"), "y")
	if withNative == edited || key(nil, "pkg", "dmd") == withNative {
		t.Error(".native's content is not in the key")
	}
	write(t, filepath.Join(bin, "dub"), "#!/bin/sh\necho 'DUB version other'\n")
	os.Chmod(filepath.Join(bin, "dub"), 0o755)
	if key(nil, "pkg", "dmd") == withNative {
		t.Error("another dub keeps the key")
	}
}

func TestPruneKeepsTheNewestWithinTheLimit(t *testing.T) {
	store := t.TempDir()
	c := NewResultCache(store, "")
	now := time.Now()
	for i, age := range []time.Duration{time.Minute, time.Hour, 2 * time.Hour, 30 * 24 * time.Hour} {
		key := strings.Repeat(string(rune('a'+i)), 64)
		c.store("probes", key, &storedRun{Stdout: bytes.Repeat([]byte{byte(i)}, 1000)})
		path := c.entryPath("probes", key)
		os.Chtimes(path, now.Add(-age), now.Add(-age))
	}
	size := func(i int) int64 {
		st, err := os.Stat(c.entryPath("probes", strings.Repeat(string(rune('a'+i)), 64)))
		if err != nil {
			return -1
		}
		return st.Size()
	}
	c.MaxBytes = size(0) + size(1)
	if _, err := c.Prune(); err != nil {
		t.Fatal(err)
	}
	if size(0) < 0 || size(1) < 0 || size(2) >= 0 || size(3) >= 0 {
		t.Fatalf("pruning kept %d %d %d %d", size(0), size(1), size(2), size(3))
	}
	if _, ok := c.load("probes", strings.Repeat("a", 64)); !ok {
		t.Fatal("a kept entry no longer loads")
	}
}

func TestRelocatorPutsTheRunsPathsBack(t *testing.T) {
	r := newRelocator("/tmp/gate-1/describe/describe-1", "/tmp/gate-1/describe/describe-10")
	text := "/tmp/gate-1/describe/describe-10/p.d(3): Error / /tmp/gate-1/describe/describe-1/p.d"
	out := r.out(text)
	if strings.Contains(out, "/tmp/gate-1") {
		t.Fatalf("relocated text still names the run: %q", out)
	}
	if r.in(out) != text {
		t.Fatalf("relocation does not round-trip: %q", r.in(out))
	}
	other := newRelocator("/tmp/gate-2/describe/describe-1", "/tmp/gate-2/describe/describe-10")
	if got := other.in(out); got != strings.ReplaceAll(text, "gate-1", "gate-2") {
		t.Fatalf("another run's paths: %q", got)
	}
}

func TestPortTwiceRunsTheFirstRunThenTheReversedSecond(t *testing.T) {
	bin := t.TempDir()
	flint := filepath.Join(bin, "flint")
	write(t, flint, "#!/bin/sh\nwhile [ $# -gt 0 ]; do [ \"$1\" = --type ] && type=$2; shift; done\n"+
		"echo \"{\\\"type\\\": \\\"$type\\\", \\\"lang\\\": \\\"${LC_ALL:-default}\\\"}\"\n")
	os.Chmod(flint, 0o755)
	var jobs []GateJob
	for _, name := range []string{"a.A", "b.B", "c.C", "d.D", "e.E"} {
		jobs = append(jobs, GateJob{Project: "p", Tag: "t", Type: name, Module: "flint." + name})
	}
	g := &Gate{Flint: flint, Jobs: 2, Repo: NewRepo(bin)}
	var seen map[string][]byte
	first, second := g.PortTwice(jobs, func(f map[string][]byte) { seen = f })
	if len(seen) != len(jobs) {
		t.Fatalf("then saw %d of the first run's %d ports", len(seen), len(jobs))
	}
	for _, j := range jobs {
		want := "{\"type\": \"" + j.Type + "\", \"lang\": \"default\"}\n"
		if string(first[j.Type]) != want || string(seen[j.Type]) != want {
			t.Fatalf("first run of %s: %q", j.Type, first[j.Type])
		}
		if want := "{\"type\": \"" + j.Type + "\", \"lang\": \"tr_TR.UTF-8\"}\n"; string(second[j.Type]) != want {
			t.Fatalf("second run of %s: %q", j.Type, second[j.Type])
		}
	}
	// A port without output is an environment problem, raised once every port has stopped; then is skipped.
	write(t, flint, "#!/bin/sh\nexit 3\n")
	called := false
	func() {
		defer func() {
			if _, ok := recover().(*EnvironmentProblem); !ok {
				t.Fatal("a failing port did not raise an environment problem")
			}
		}()
		g.PortTwice(jobs, func(map[string][]byte) { called = true })
	}()
	if called {
		t.Fatal("then ran after a first-run port failed")
	}
}
