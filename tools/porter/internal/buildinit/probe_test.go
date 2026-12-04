// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import (
	"debug/elf"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// G8's probe (graalvm-design.md 7.4): the D shapes the snapshot forms rely on, on every D compiler on PATH (dmd
// and ldc2 in the toolchain), with -preview=dip1000 and @safe modules. Sources are testdata/snapshot-probe/*.d.txt
// (.txt so the porter gate and the D tools don't read them as library source).

const probeDir = "../../testdata/snapshot-probe"

var probeCompilers = []string{"dmd", "ldc2"}

type probe struct {
	name   string   // the case
	files  []string // sources, relative to probeDir; the first is the main module
	reject string   // the compiler must reject it with this text ("" : it compiles and runs)
}

var probes = []probe{
	// the design's first S2 form: a thread-local class static with a compile-time `new`; both compilers reject it
	{"direct-class", []string{"s2_direct_class.d.txt"}, "is a thread-local class and cannot have a static initializer"},
	// the S2 form adopted: the root in a thread-local struct holder: one object across threads, in .data, scanned
	{"struct-holder", []string{"s2_struct.d.txt"}, ""},
	{"array-holder", []string{"s2_array_holder.d.txt"}, ""},
	// object graphs: shared objects keep one identity, a shared array becomes two (S2 refuses it), strings,
	// wchar, NaN, interface fields, base-class snapshot constructors
	{"graph", []string{"s2_graph.d.txt"}, ""},
	{"cycle", []string{"s2_cycle.d.txt"}, ""},
	// arrays a holder's roots and objects hold are one array for every thread (static data, not thread-local)
	{"arrays-across-threads", []string{"s2_array_threads.d.txt"}, ""},
	{"interface-root", []string{"s2_iface_root.d.txt"}, ""},
	// S1: static immutable arrays a pure function reads; passing one where a mutable array is expected is V11
	{"immutable-array", []string{"s1_arrays.d.txt"}, ""},
	{"immutable-array-to-mutable", []string{"s1_arrays_neg.d.txt"}, "is not callable using argument types"},
	// exact float spellings; CTFE quiets a signalling NaN
	{"floats", []string{"s1_float.d.txt"}, ""},
	// O1's direct call: a qualified member call is non-virtual outside the class too
	{"qualified-call", []string{"o1_qualified.d.txt"}, ""},
	// snapshot constructors of classes in other modules (package(flint)), with a base class's constructor
	{"cross-module", []string{"pkg/main.d.txt", "pkg/flint/jdk/collections.d.txt", "pkg/flint/jdk/list.d.txt",
		"pkg/flint/jdk/base.d.txt", "pkg/flint/jdk/snapshot.d.txt"}, ""},
	// CTFE can't read another module's snapshot: an interior reference across modules is refused (S3)
	{"interior-other-module", []string{"xmod/mb.d.txt", "xmod/ma.d.txt"}, "cannot be read at compile time"},
	// a reader of an S2 static isn't pure (V4)
	{"pure-reader", []string{"xmod/mc.d.txt", "xmod/ma.d.txt"}, "`pure` function `mc.pureRead` cannot call impure"},
}

func dCompilers(t *testing.T) []string {
	var out []string
	for _, c := range probeCompilers {
		if _, err := exec.LookPath(c); err == nil {
			out = append(out, c)
		}
	}
	if len(out) == 0 {
		t.Skip("no D compiler on PATH")
	}
	return out
}

// stage copies probe sources into dir as .d files, keeping their relative paths.
func stage(t *testing.T, dir string, files []string) []string {
	t.Helper()
	var out []string
	for _, f := range files {
		data, err := os.ReadFile(filepath.Join(probeDir, f))
		if err != nil {
			t.Fatal(err)
		}
		dst := filepath.Join(dir, strings.TrimSuffix(f, ".txt"))
		if err := os.MkdirAll(filepath.Dir(dst), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(dst, data, 0o644); err != nil {
			t.Fatal(err)
		}
		out = append(out, dst)
	}
	return out
}

func TestSnapshotFormsProbe(t *testing.T) {
	compilers := dCompilers(t)
	for _, p := range probes {
		t.Run(p.name, func(t *testing.T) {
			for _, c := range compilers {
				dir := t.TempDir()
				files := stage(t, dir, p.files)
				bin := filepath.Join(dir, "probe")
				args := append([]string{"-preview=dip1000", "-I" + dir, "-of=" + bin}, files...)
				cmd := exec.Command(c, args...)
				cmd.Dir = dir
				out, err := cmd.CombinedOutput()
				if p.reject != "" {
					if err == nil || !strings.Contains(string(out), p.reject) {
						t.Fatalf("%s: want a rejection with %q, got %v:\n%s", c, p.reject, err, out)
					}
					continue
				}
				if err != nil {
					t.Fatalf("%s: %v\n%s", c, err, out)
				}
				if out, err := exec.Command(bin).CombinedOutput(); err != nil {
					t.Fatalf("%s: run: %v\n%s", c, err, out)
				}
			}
		})
	}
}

// TestSnapshotConstructorCostsNothingUnused: a `()`-template snapshot constructor emits no symbol unless a
// snapshot instantiates it.
func TestSnapshotConstructorCostsNothingUnused(t *testing.T) {
	for _, c := range dCompilers(t) {
		for _, tc := range []struct {
			file string
			want bool
		}{{"s2_cost_unused.d.txt", false}, {"s2_cost_used.d.txt", true}} {
			dir := t.TempDir()
			files := stage(t, dir, []string{tc.file})
			obj := filepath.Join(dir, "probe.o")
			if out, err := exec.Command(c, "-preview=dip1000", "-c", "-of="+obj, files[0]).CombinedOutput(); err != nil {
				t.Fatalf("%s: %v\n%s", c, err, out)
			}
			f, err := elf.Open(obj)
			if err != nil {
				t.Fatal(err)
			}
			syms, _ := f.Symbols()
			f.Close()
			found := false
			for _, s := range syms {
				if strings.Contains(s.Name, "__T6__ctorZ") {
					found = true
				}
			}
			if found != tc.want {
				t.Errorf("%s %s: snapshot constructor instance present = %v, want %v", c, tc.file, found, tc.want)
			}
		}
	}
}

// TestEmittedFormsCompile compiles the forms case's emitted declarations inside hand-written classes that mirror its
// Java, then checks the values and identities at run time on each D compiler.
func TestEmittedFormsCompile(t *testing.T) {
	compilers := dCompilers(t)
	r := runCase(t, "forms", Options{})
	forms := r.Emit(JavaNames{r.Index})
	m := forms["flint.jdk.binit.shapes"]
	if m == nil {
		t.Fatalf("no forms for the module: %v", forms)
	}
	for _, f := range r.Plan.Class("T:binit.Shapes").Fields {
		if f.Form == FormS3 || f.Form == FormS4 {
			t.Fatalf("%s demoted: %s", f.Field, f.Reason)
		}
	}
	module := "module flint.jdk.binit.shapes;\n\nimport flint.jdk.internal.snapshot : SnapshotTag;\n\n@safe:\n\n" +
		"final class Shapes\n{\n" + m.Members["T:binit.Shapes"] + "}\n\n" +
		"final class ShapesPoint\n{\n    int x;\n    int y;\n    this(int x, int y) nothrow\n    {\n        this.x = x;\n" +
		"        this.y = y;\n    }\n" + m.Members["T:binit.Shapes$Point"] + "}\n\n" +
		"final class ShapesNode\n{\n    ShapesNode next;\n    string name;\n" + m.Members["T:binit.Shapes$Node"] +
		"}\n\nint tableAt(size_t i) nothrow @nogc\n{\n    return Shapes.TABLE[i];\n}\n\n" + m.Holder
	main := `module main;

import flint.jdk.binit.shapes : Shapes, tableAt;

void main() @safe
{
    assert(Shapes.ORIGIN is Shapes.SAME, "an alias is one object");
    assert(Shapes.ORIGIN !is Shapes.UNIT && Shapes.UNIT.x == 1 && Shapes.UNIT.y == 1);
    assert(tableAt(2) == 3 && Shapes.NAME == "shapes3" && Shapes.HALF == 0.5);
    assert(Shapes.RING.name == "a" && Shapes.RING.next.name == "b" && Shapes.RING.next.next is Shapes.RING);
}
`
	for _, c := range compilers {
		dir := t.TempDir()
		paths := map[string]string{
			"flint/jdk/binit/shapes.d":      module,
			"flint/jdk/internal/snapshot.d": SnapshotTagSource,
			"main.d":                        main,
		}
		var files []string
		for p, text := range paths {
			full := filepath.Join(dir, p)
			if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
				t.Fatal(err)
			}
			if err := os.WriteFile(full, []byte(text), 0o644); err != nil {
				t.Fatal(err)
			}
			files = append(files, full)
		}
		bin := filepath.Join(dir, "forms")
		args := append([]string{"-preview=dip1000", "-I" + dir, "-of=" + bin}, files...)
		if out, err := exec.Command(c, args...).CombinedOutput(); err != nil {
			t.Fatalf("%s: %v\n%s\n%s", c, err, out, module)
		}
		if out, err := exec.Command(bin).CombinedOutput(); err != nil {
			t.Fatalf("%s: run: %v\n%s", c, err, out)
		}
	}
}

// CL78: an enum's own constants are snapshot objects built by its snapshot constructor, which passes Enum's hash, name
// and ordinal to Enum's; a graph of the same module holds the constant's one object (a local of the CTFE builder), an
// alias reads its getter, and another module's graph holding one is refused. The emitted D runs on DMD and LDC.
func TestEmittedEnumFormsCompile(t *testing.T) {
	compilers := dCompilers(t)
	java := temurin()
	if java == "" {
		t.Skip("no pinned Temurin in the API cache")
	}
	dir := filepath.Join(goldenDir, "enums")
	classes := t.TempDir()
	sources, _ := filepath.Glob(filepath.Join(dir, "java", "binit", "*.java"))
	args := append([]string{"--release", "21", "-proc:none", "-d", classes}, sources...)
	if out, err := exec.Command(filepath.Join(java, "bin", "javac"), args...).CombinedOutput(); err != nil {
		t.Fatalf("javac: %v\n%s", err, out)
	}
	r := runCase(t, "enums", Options{Temurin: true, Java: java, Scratch: t.TempDir(), ClassPath: classes})
	forms := r.Emit(JavaNames{r.Index})
	m := forms["flint.jdk.binit.clock"]
	if m == nil {
		t.Fatalf("no forms for the module: %v", forms)
	}
	for _, c := range []string{"T:binit.Clock", "T:binit.Clock$Unit"} {
		for _, f := range r.Plan.Class(c).Fields {
			if f.Form != FormS2 {
				t.Fatalf("%s: %s %s", f.Field, f.Form, f.Reason)
			}
		}
	}
	if f := r.Plan.Class("T:binit.Far").Fields[0]; f.Form != FormS3 || !strings.Contains(f.Reason, "another module") {
		t.Fatalf("Far: %s %s", f.Form, f.Reason)
	}
	module := "module flint.jdk.binit.clock;\n\nimport flint.jdk.internal.snapshot : SnapshotTag;\n\n@safe:\n\n" +
		"class Enum(E)\n{\n    int hash;\n    string name;\n    int ordinal;\n\n" +
		"    package(flint) this()(SnapshotTag, int hash, string name, int ordinal) pure nothrow @nogc\n    {\n" +
		"        this.hash = hash;\n        this.name = name;\n        this.ordinal = ordinal;\n    }\n}\n\n" +
		"final class Clock\n{\n" + m.Members["T:binit.Clock"] + "}\n\n" +
		"final class ClockUnit : Enum!ClockUnit\n{\n    long max;\n    long scale;\n" + m.Members["T:binit.Clock$Unit"] +
		"}\n\nfinal class ClockSpan\n{\n    long n;\n    ClockUnit unit;\n" + m.Members["T:binit.Clock$Span"] + "}\n\n" +
		m.Holder
	main := `module main;

import flint.jdk.binit.clock : Clock, ClockUnit;

void main() @safe
{
    assert(ClockUnit.NANO.name == "NANO" && ClockUnit.MILLI.ordinal == 1 && ClockUnit.SECOND.scale == 1_000_000_000);
    assert(ClockUnit.MILLI.max == long.max / 1_000_000);
    assert(Clock.ONE_MILLI.unit is ClockUnit.MILLI, "a graph holds the constant's one object");
    assert(Clock.DEFAULT is ClockUnit.NANO, "an alias is the constant");
}
`
	for _, c := range compilers {
		dir := t.TempDir()
		paths := map[string]string{
			"flint/jdk/binit/clock.d":       module,
			"flint/jdk/internal/snapshot.d": SnapshotTagSource,
			"main.d":                        main,
		}
		var files []string
		for p, text := range paths {
			full := filepath.Join(dir, p)
			if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
				t.Fatal(err)
			}
			if err := os.WriteFile(full, []byte(text), 0o644); err != nil {
				t.Fatal(err)
			}
			files = append(files, full)
		}
		bin := filepath.Join(dir, "forms")
		args := append([]string{"-preview=dip1000", "-I" + dir, "-of=" + bin}, files...)
		if out, err := exec.Command(c, args...).CombinedOutput(); err != nil {
			t.Fatalf("%s: %v\n%s\n%s", c, err, out, module)
		}
		if out, err := exec.Command(bin).CombinedOutput(); err != nil {
			t.Fatalf("%s: run: %v\n%s", c, err, out)
		}
	}
}
