package porter

import (
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"flint/tools/porter/internal/ir"
)

func writePolicy(t *testing.T, root, name, text string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Join(root, "policy"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(root, "policy", name), []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestCompiledPackagesLeaveTheirRegionsToJdkCutover(t *testing.T) {
	root := t.TempDir()
	writePolicy(t, root, "compiled-packages.json", `{"schema": "flint.compiled-packages/1", "packages": {
		"java-concurrent": {"types": ["java.util.concurrent.Callable"]},
		"java-moved": {"types": ["java.util.Moved"]}}}`)
	writePolicy(t, root, "framework.json", `{"modules": {"java-moved": {"directory": "security/java-moved"}}}`)
	c, err := LoadCompiledPackages(root)
	if err != nil {
		t.Fatal(err)
	}
	if want := []string{"framework/java-concurrent/", "security/java-moved/"}; !reflect.DeepEqual(c.Dirs, want) {
		t.Fatalf("dirs %v, want %v", c.Dirs, want)
	}
	found := []FoundRegion{
		{Rel: "framework/java-concurrent/source/flint/java/util/concurrent/callable.d", Line: 3,
			Version: LibraryGenerator, Type: "java.util.concurrent.Callable"},
		{Rel: "framework/java-concurrent-exec/source/flint/java/util/concurrent/futuretask.d", Line: 9,
			Version: Generator, Type: "java.util.concurrent.FutureTask"},
		{Rel: "security/java-moved/source/flint/java/util/moved.d", Line: 4, Version: Generator, Type: "java.util.Moved"},
		{Rel: "framework/java/source/flint/java/util/stray.d", Line: 5, Version: LibraryGenerator, Type: "java.util.Stray"},
	}
	kept, compiled, failures := c.SplitRegions(found)
	if compiled != 1 || len(kept) != 1 || kept[0].Type != "java.util.concurrent.FutureTask" {
		t.Fatalf("compiled %d, kept %v", compiled, kept)
	}
	if len(failures) != 2 || !strings.Contains(failures[0], "java.util.Moved is a port-skeleton/1 region in a compiled package") ||
		!strings.Contains(failures[1], "java.util.Stray is compile-library output outside the compiled packages") {
		t.Fatalf("failures %q", failures)
	}
	jobs := c.DropJobs([]GateJob{{Type: "java.util.concurrent.Callable"}, {Type: "java.util.concurrent.FutureTask"}})
	if len(jobs) != 1 || jobs[0].Type != "java.util.concurrent.FutureTask" {
		t.Fatalf("jobs %v", jobs)
	}
}

func TestNoCompiledPackagesPolicyKeepsEveryRegion(t *testing.T) {
	c, err := LoadCompiledPackages(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	found := []FoundRegion{{Rel: "framework/x/source/a.d", Version: Generator, Type: "a.A"}}
	kept, compiled, failures := c.SplitRegions(found)
	if len(kept) != 1 || compiled != 0 || failures != nil {
		t.Fatalf("kept %v, compiled %d, failures %v", kept, compiled, failures)
	}
	root := t.TempDir()
	writePolicy(t, root, "compiled-packages.json", `{"schema": "flint.compiled-packages/2", "packages": {}}`)
	if _, err := LoadCompiledPackages(root); err == nil {
		t.Fatal("an unknown schema was accepted")
	}
}

func TestLibraryPrinterTagsItsRegions(t *testing.T) {
	u := &ir.Unit{Name: "a.I", DModule: "flint.jdk.a.i", Upstream: "openjdk@21.0.13",
		Decls: []*ir.Node{{K: "Type", Sym: "T:a.I", Name: "a.I", DName: "I", DKind: "interface", Element: "a.I"}}}
	for _, c := range []struct {
		library bool
		version string
	}{{false, Generator}, {true, LibraryGenerator}} {
		text, err := (&Printer{Library: c.library}).RegionText(u)
		if err != nil {
			t.Fatal(err)
		}
		regions, err := Regions(text)
		if err != nil || len(regions) != 1 || regions[0].Version != c.version {
			t.Fatalf("library=%v: %v %v (%q)", c.library, regions, err, text)
		}
	}
}
