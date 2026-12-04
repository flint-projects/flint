// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"

	"flint/tools/porter/internal/py"
)

// The helpers skeletons.py takes from tools/porter_gate.py: generated regions and their digests, the D source
// roots, module index, DUB import paths and the describe probe.

// Region markers.
const (
	Marker  = "// port:generated "
	End     = "// port:end"
	Body    = "// port:body "
	BodyEnd = "// port:end-body"
)

// Compilers are porter_gate.COMPILERS.
var Compilers = []string{"dmd", "ldc2"}

// DigestText is porter_gate.digest_text: a region's text as its digest covers it.
func DigestText(body string) string {
	var b strings.Builder
	inside := false
	for _, line := range py.SplitLines(body, false) {
		trimmed := py.Strip(line)
		switch {
		case strings.HasPrefix(trimmed, Body), strings.HasPrefix(trimmed, HandMarker): // P4: a hand block too
			inside = true
		case trimmed == BodyEnd, trimmed == HandEnd:
			inside = false
		case !inside:
			b.WriteString(line + "\n")
		}
	}
	return b.String()
}

// Sha256 is hashlib.sha256(text.encode()).hexdigest().
func Sha256(text string) string {
	sum := sha256.Sum256([]byte(text))
	return hex.EncodeToString(sum[:])
}

// Region is one generated region: (line number, version, upstream, type, digest, body).
type Region struct {
	Line                         int
	Version, Upstream, Type, Hex string
	Body                         string
}

// Regions is porter_gate.regions; an error for a malformed region.
func Regions(text string) ([]Region, error) {
	lines := py.SplitLines(text, true)
	var found []Region
	open := strings.TrimSpace(Marker) + " "
	for i := 0; i < len(lines); i++ {
		stripped := py.Strip(lines[i])
		if !strings.HasPrefix(stripped, open) {
			continue
		}
		parts := strings.Split(stripped[len(Marker):], " ")
		if len(parts) != 4 || !strings.HasPrefix(parts[3], "sha256:") {
			return nil, fmt.Errorf("line %d: malformed generated-region marker", i+1)
		}
		j := i + 1
		for j < len(lines) && py.Strip(lines[j]) != End {
			if strings.HasPrefix(py.Strip(lines[j]), open) {
				return nil, fmt.Errorf("line %d: generated region opened inside another", j+1)
			}
			j++
		}
		if j == len(lines) {
			return nil, fmt.Errorf("line %d: generated region has no %s", i+1, End)
		}
		found = append(found, Region{i + 1, parts[0], parts[1], parts[2], parts[3][len("sha256:"):],
			strings.Join(lines[i+1:j], "")})
		i = j
	}
	return found, nil
}

// RedigestRegions is text with each generated region's marker carrying the digest of the region's body as it now
// stands (C12): the whole-library writer edits a printed region after RegionText digested it (CL48's body-scoped
// imports), so the digest is taken again from the final text with the gate's own DigestText. A malformed region
// leaves the text as it is.
func RedigestRegions(text string) string {
	regions, err := Regions(text)
	if err != nil || len(regions) == 0 {
		return text
	}
	lines := py.SplitLines(text, true)
	for _, r := range regions {
		want := Sha256(DigestText(r.Body))
		if want != r.Hex {
			lines[r.Line-1] = strings.Replace(lines[r.Line-1], "sha256:"+r.Hex, "sha256:"+want, 1)
		}
	}
	return strings.Join(lines, "")
}

// mustRegions is Regions where Python lets the ValueError end the run.
func mustRegions(text string) []Region {
	r, err := Regions(text)
	if err != nil {
		panic(err)
	}
	return r
}

// Repo is the repository the porter works on: its D packages, module index and DUB import paths.
type Repo struct {
	Root string

	subOnce     sync.Once
	subPackages []string
	importMu    sync.Mutex
	importPaths map[string][]string
	nativeFlags map[string][]string
	localFlags  map[string][2][]string
	textMu      sync.Mutex
	texts       map[string]string
}

// NewRepo wraps a checkout.
func NewRepo(root string) *Repo {
	return &Repo{Root: root, importPaths: map[string][]string{}, nativeFlags: map[string][]string{},
		texts: map[string]string{}}
}

var subPackageRe = regexp.MustCompile(`(?m)^subPackage "([^"]+)"`)

// SubPackages is porter_gate.sub_packages.
func (r *Repo) SubPackages() []string {
	r.subOnce.Do(func() {
		text, err := py.ReadText(filepath.Join(r.Root, "dub.sdl"))
		if err != nil {
			panic(err)
		}
		for _, m := range subPackageRe.FindAllStringSubmatch(text, -1) {
			r.subPackages = append(r.subPackages, filepath.Clean(filepath.Join(r.Root, m[1])))
		}
	})
	return r.subPackages
}

// ImportRoots is porter_gate.import_roots.
func (r *Repo) ImportRoots() []string {
	var out []string
	for _, p := range r.SubPackages() {
		if st, err := os.Stat(filepath.Join(p, "source")); err == nil && st.IsDir() {
			out = append(out, filepath.Join(p, "source"))
		}
	}
	return out
}

// Index is porter_gate.module_index: {module: [(root, path)]}.
type Index map[string][]Place

var moduleRe = py.Re(`(?m)^\s*module\s+([\w.]+)\s*;`)

// pathLess orders paths as pathlib does: by their parts.
func pathLess(a, b string) bool {
	pa, pb := strings.Split(a, "/"), strings.Split(b, "/")
	for i := 0; i < len(pa) && i < len(pb); i++ {
		if pa[i] != pb[i] {
			return pa[i] < pb[i]
		}
	}
	return len(pa) < len(pb)
}

// ModuleIndex is porter_gate.module_index over source roots.
func (r *Repo) ModuleIndex(roots []string) Index {
	index := Index{}
	for _, root := range roots {
		var paths []string
		filepath.WalkDir(root, func(path string, d os.DirEntry, err error) error {
			if err == nil && !d.IsDir() && strings.HasSuffix(d.Name(), ".d") {
				paths = append(paths, path)
			}
			return nil
		})
		sort.Slice(paths, func(i, j int) bool { return pathLess(paths[i], paths[j]) })
		modules := make([]string, len(paths))
		parallel(len(paths), func(i int) {
			text, err := py.ReadTextReplace(paths[i])
			if err != nil {
				return
			}
			if m := moduleRe.FindStringSubmatch(py.Head(text, 8192)); m != nil {
				modules[i] = m[1]
			}
		})
		for i, path := range paths {
			if modules[i] != "" {
				index[modules[i]] = append(index[modules[i]], Place{root, path})
			}
		}
	}
	return index
}

// SortedModules is sorted(index).
func (ix Index) SortedModules() []string {
	out := make([]string, 0, len(ix))
	for m := range ix {
		out = append(out, m)
	}
	sort.Strings(out)
	return out
}

// CompilerEnv is porter_gate.compiler_env.
func CompilerEnv() []string {
	var env []string
	for _, kv := range os.Environ() {
		key, _, _ := strings.Cut(kv, "=")
		if key == "FLINT_DMD_SERVER" || key == "FLINT_DMD_SERVER_PRELUDE" || key == "DFLAGS" {
			continue
		}
		env = append(env, kv)
	}
	return append(env, "FLINT_DMD_SERVER=0")
}

// EnvironmentProblem is porter_gate.EnvironmentProblem.
type EnvironmentProblem struct{ Msg string }

func (e *EnvironmentProblem) Error() string { return e.Msg }

// ImportPaths is porter_gate.import_paths: the package's import paths in DUB's order.
func (r *Repo) ImportPaths(pkg string) []string {
	r.importMu.Lock()
	defer r.importMu.Unlock()
	if paths, ok := r.importPaths[pkg]; ok {
		return paths
	}
	cmd := exec.Command("dub", "describe", ":"+pkg, "--import-paths")
	cmd.Dir, cmd.Env = r.Root, CompilerEnv()
	var stdout, stderr bytes.Buffer
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	err := cmd.Run()
	var paths []string
	for _, line := range py.SplitLines(py.Universal(stdout.String()), false) {
		if strings.HasPrefix(py.Strip(line), "/") {
			paths = append(paths, filepath.Clean(py.Strip(line)))
		}
	}
	if err != nil || len(paths) == 0 {
		msg := py.Strip(py.Universal(stderr.String()))
		panic(&EnvironmentProblem{fmt.Sprintf("dub describe :%s failed: %s", pkg, py.Tail(msg, 400))})
	}
	r.importPaths[pkg] = paths
	return paths
}

// NativeLinkFlags are what a package's closure needs to call its native code: the `FlintNative*` versions that
// switch the bindings on (DMD's -version=, LDC's -d-version=) and the linker flags (the native archives, grouped, and
// system libraries). They come from the local native blocks when `tools/local_natives.py run --` has applied them
// (`dub describe --data=versions,lflags`). When a replay needs versions those blocks don't give (need, from
// api/compiler/oracle.json "natives"), they come from `tools/local_natives.py flags`, which builds the same shims and
// writes no recipe, so the result doesn't depend on how the run was started. A needed version neither gives is an
// EnvironmentProblem, never a body's failure.
func (r *Repo) NativeLinkFlags(pkg, compiler string, need []string) []string {
	r.importMu.Lock()
	defer r.importMu.Unlock()
	key := pkg + " " + compiler + " " + strings.Join(need, ",")
	if flags, ok := r.nativeFlags[key]; ok {
		return flags
	}
	describe := func(data string) []string {
		cmd := exec.Command("dub", "describe", ":"+pkg, "--data="+data, "--data-list")
		cmd.Dir, cmd.Env = r.Root, CompilerEnv()
		var stdout bytes.Buffer
		cmd.Stdout = &stdout
		if cmd.Run() != nil {
			return nil
		}
		var out []string
		for _, line := range py.SplitLines(py.Universal(stdout.String()), false) {
			if f := py.Strip(line); f != "" {
				out = append(out, f)
			}
		}
		return out
	}
	var versions []string
	for _, v := range describe("versions") {
		if strings.HasPrefix(v, "FlintNative") {
			versions = append(versions, v)
		}
	}
	lflags := []string(nil)
	if len(versions) > 0 {
		lflags = describe("lflags")
	}
	if missing := missingVersions(need, versions); len(missing) > 0 {
		versions, lflags = r.localNatives(pkg, missing)
	}
	flags := nativeFlags(compiler, versions, lflags)
	if r.nativeFlags == nil {
		r.nativeFlags = map[string][]string{}
	}
	r.nativeFlags[key] = flags
	return flags
}

// localNatives are a package's native versions and linker flags from `tools/local_natives.py flags`, which needs no
// applied block; missing are the versions the replay needs, named in the EnvironmentProblem when they don't come.
func (r *Repo) localNatives(pkg string, missing []string) ([]string, []string) {
	if r.localFlags == nil {
		r.localFlags = map[string][2][]string{}
	}
	if got, ok := r.localFlags[pkg]; ok {
		return got[0], got[1]
	}
	cmd := exec.Command("python3", "tools/local_natives.py", "flags", "--package", pkg)
	cmd.Dir, cmd.Env = r.Root, CompilerEnv()
	var stdout, stderr bytes.Buffer
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	var got struct {
		Versions []string `json:"versions"`
		Lflags   []string `json:"lflags"`
	}
	if err := cmd.Run(); err != nil || json.Unmarshal(stdout.Bytes(), &got) != nil ||
		len(missingVersions(missing, got.Versions)) > 0 {
		panic(&EnvironmentProblem{fmt.Sprintf("the oracle's replays of :%s need %s (api/compiler/oracle.json "+
			"\"natives\"), and tools/local_natives.py flags could not set it up: %s", pkg, strings.Join(missing, ", "),
			py.Tail(py.Strip(stderr.String()), 400))})
	}
	r.localFlags[pkg] = [2][]string{got.Versions, got.Lflags}
	return got.Versions, got.Lflags
}

// missingVersions are the needed versions a set doesn't hold.
func missingVersions(need, have []string) []string {
	var out []string
	for _, v := range need {
		found := false
		for _, h := range have {
			found = found || h == v
		}
		if !found {
			out = append(out, v)
		}
	}
	return out
}

// nativeFlags spells native versions and linker flags for a compiler: each version once, then the linker flags once
// each inside one archive group.
func nativeFlags(compiler string, versions, lflags []string) []string {
	if len(versions) == 0 {
		return nil
	}
	version := "-version="
	if strings.Contains(filepath.Base(compiler), "ldc") {
		version = "-d-version="
	}
	var flags []string
	seen := map[string]bool{}
	for _, v := range versions {
		if !seen[v] {
			seen[v] = true
			flags = append(flags, version+v)
		}
	}
	flags = append(flags, "-L--start-group")
	for _, f := range lflags {
		if !seen[f] {
			seen[f] = true
			flags = append(flags, "-L"+f)
		}
	}
	return append(flags, "-L--end-group")
}

// PrefetchImportPaths runs `dub describe` for several packages, one at a time (DUB shares state on disk).
func (r *Repo) PrefetchImportPaths(pkgs []string) {
	for _, p := range pkgs {
		r.ImportPaths(p)
	}
}

func (r *Repo) bestPackage(path string) string {
	best := ""
	for _, dir := range r.SubPackages() {
		if isRelativeTo(path, dir) && (best == "" || len(strings.Split(dir, "/")) > len(strings.Split(best, "/"))) {
			best = dir
		}
	}
	return best
}

func isRelativeTo(path, dir string) bool {
	return path == dir || strings.HasPrefix(path, strings.TrimSuffix(dir, "/")+"/")
}

var (
	nameRe    = regexp.MustCompile(`(?m)^name "([^"]+)"`)
	licenseRe = regexp.MustCompile(`(?m)^license "([^"]+)"`)
)

// Text reads a file once per run (the D sources the porter only reads).
func (r *Repo) Text(path string) string {
	r.textMu.Lock()
	text, ok := r.texts[path]
	r.textMu.Unlock()
	if ok {
		return text
	}
	text, err := py.ReadText(path)
	if err != nil {
		panic(err)
	}
	r.textMu.Lock()
	r.texts[path] = text
	r.textMu.Unlock()
	return text
}

// PackageOf is porter_gate.package_of: the DUB package name holding a path, or "".
func (r *Repo) PackageOf(path string) string {
	best := r.bestPackage(path)
	if best == "" {
		return ""
	}
	sdl := filepath.Join(best, "dub.sdl")
	if isFile(sdl) {
		if m := nameRe.FindStringSubmatch(r.Text(sdl)); m != nil {
			return m[1]
		}
	}
	return filepath.Base(best)
}

// PackageLicence is skeletons.package_licence: the `license` the DUB package holding a path declares, or "None".
func (r *Repo) PackageLicence(path string) string {
	best := r.bestPackage(path)
	if best != "" {
		sdl := filepath.Join(best, "dub.sdl")
		if isFile(sdl) {
			if m := licenseRe.FindStringSubmatch(r.Text(sdl)); m != nil {
				return m[1]
			}
		}
	}
	return "None"
}

func isFile(path string) bool {
	st, err := os.Stat(path)
	return err == nil && st.Mode().IsRegular()
}

// ---- the describe probe ----

// Describer runs gate/porter_describe.d probes, concurrently and cached within a run.
type Describer struct {
	Repo    *Repo
	Scratch string
	// Cache, when set, reuses a probe whose every input is unchanged (gate_cache.go).
	Cache   *ResultCache
	mu      sync.Mutex
	cache   map[string]*describeResult
	counter int
}

type describeResult struct {
	once  sync.Once
	found map[string]string
	err   string // "" when it compiled
}

// NewDescriber makes a describe runner using a scratch directory.
func NewDescriber(repo *Repo, scratch string) *Describer {
	return &Describer{Repo: repo, Scratch: scratch, cache: map[string]*describeResult{}}
}

var describeOutRe = regexp.MustCompile(`(?s)PORTER-BEGIN (` + py.NS + `+)\n(.*?)PORTER-END`)

// Describe is accessors.describe: {symbol: description} from one probe compile, or the compiler's diagnostics as
// an error. overlayKey names the overlay's content (its digest), so a result is reused only for the same input.
func (d *Describer) Describe(compiler, overlay, overlayKey string, roots, symbols []string) (map[string]string, error) {
	key := strings.Join([]string{compiler, overlayKey, strings.Join(roots, "\x00"), strings.Join(symbols, "\x00")}, "\x01")
	d.mu.Lock()
	r := d.cache[key]
	if r == nil {
		r = &describeResult{}
		d.cache[key] = r
	}
	d.counter++
	n := d.counter
	d.mu.Unlock()
	r.once.Do(func() { r.found, r.err = d.run(compiler, overlay, roots, symbols, n) })
	if r.err != "" {
		return nil, fmt.Errorf("%s", r.err)
	}
	return r.found, nil
}

func (d *Describer) run(compiler, overlay string, roots, symbols []string, n int) (map[string]string, string) {
	dir := filepath.Join(d.Scratch, fmt.Sprintf("describe-%d", n))
	if err := os.MkdirAll(dir, 0o755); err != nil {
		panic(err)
	}
	defer os.RemoveAll(dir)
	probe := filepath.Join(dir, "accessor_probe_"+compiler+".d")
	lines := []string{"module accessor_probe;", "import porter_describe : describe;"}
	modules := map[string]bool{}
	for _, s := range symbols {
		modules[symbolModule(s)] = true
	}
	var sortedModules []string
	for m := range modules {
		sortedModules = append(sortedModules, m)
	}
	sort.Strings(sortedModules)
	for _, m := range sortedModules {
		lines = append(lines, "static import "+m+";")
	}
	for _, s := range symbols {
		lines = append(lines, `pragma(msg, "PORTER-BEGIN `+s+`\n" ~ describe!(`+s+`) ~ "PORTER-END");`)
	}
	if err := os.WriteFile(probe, []byte(strings.Join(lines, "\n")+"\n"), 0o644); err != nil {
		panic(err)
	}
	args := []string{"-o-", "-d", "-preview=dip1000"}
	if overlay != "" {
		args = append(args, "-I"+overlay)
	}
	for _, r := range roots {
		args = append(args, "-I"+r)
	}
	args = append(args, "-I"+filepath.Join(d.Repo.Root, "tools", "port-spring", "gate"), probe)
	run, err := d.Cache.Probe(compiler, args, dir, CompilerEnv(), dir, overlay)
	if err != nil {
		panic(fmt.Sprintf("cannot run %s: %v", compiler, err))
	}
	out, errText := py.Universal(string(run.Stdout)), py.Universal(string(run.Stderr))
	if run.Failed {
		return nil, errText
	}
	found := map[string]string{}
	for _, m := range describeOutRe.FindAllStringSubmatch(errText+out, -1) {
		found[m[1]] = m[2]
	}
	var missing []string
	for _, s := range symbols {
		if _, ok := found[s]; !ok {
			missing = append(missing, s)
		}
	}
	if len(missing) > 0 {
		return nil, "probe printed no description for " + strings.Join(missing, ", ")
	}
	return found, ""
}

var dependencyRe = regexp.MustCompile(`(?m)^\s*dependency\s+"(?:flint)?:([^"]+)"`)

// DirectRoots is the source root of a DUB sub-package and of each sub-package it names as a direct dependency.
// AGENTS.md: a direct import needs a direct DUB dependency even when another dependency already exposes the
// module, so a skeleton may only import from these roots, not from every import path DUB resolves.
func (r *Repo) DirectRoots(pkg string) []string {
	dirs := map[string]string{}
	for _, dir := range r.SubPackages() {
		sdl := filepath.Join(dir, "dub.sdl")
		if !isFile(sdl) {
			continue
		}
		if m := nameRe.FindStringSubmatch(r.Text(sdl)); m != nil {
			dirs[m[1]] = dir
		}
	}
	own, ok := dirs[pkg]
	if !ok {
		return nil
	}
	names := []string{pkg}
	for _, m := range dependencyRe.FindAllStringSubmatch(r.Text(filepath.Join(own, "dub.sdl")), -1) {
		names = append(names, m[1])
	}
	var roots []string
	for _, name := range names {
		if dir, ok := dirs[name]; ok {
			roots = append(roots, filepath.Join(dir, "source"))
		}
	}
	return roots
}
