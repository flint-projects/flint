// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/ir"
)

// The whole-library compile's oracle (ADR-038): every compiled body is replayed against the pinned Temurin on DMD
// and LDC. Its cases are sampled and recorded on Temurin as the emit path's oracle records them (body.JavaDriver, in
// parallel JVM shards); each module's replays are unittests appended to a scratch copy of the module, so private
// members are reachable, and a runner per module and compiler runs them against the rest of the tree (an archive of
// every module that compiles alone) and the hand-written packages the tree imports. A body passes when its replay
// passes on both compilers; anything that keeps it from being replayed is a noOracle reason the census counts.

// LibraryOracle is the census's oracle section.
type LibraryOracle struct {
	Candidates int               `json:"candidates"` // compiled bodies
	Verified   int               `json:"verified"`
	Failing    int               `json:"failing"`
	NoOracle   int               `json:"noOracle"`
	NoOracleBy map[string]int    `json:"noOracleBy"`
	FailingBy  map[string]int    `json:"failingBy"`
	Modules    int               `json:"modules"`       // modules whose replays ran
	Unbuilt    map[string]string `json:"unbuilt"`       // modules whose runner didn't build, with the first error
	Results    map[string]string `json:"results"`       // element -> "" verified, "fail: ..." or "noOracle: ..."
	Seconds    map[string]int    `json:"seconds"`       // wall time by step
	Shards     int               `json:"temurinShards"` // parallel JVM runs
}

// oracleBody is one compiled body the oracle replays.
type oracleBody struct {
	info   *oracleInfo
	module string
	target body.ReplayTarget
	cases  []body.Case
	reason string // noOracle reason
}

// jtypeOf is a FIR signature as the oracle's Java type: primitives, String, arrays and references (canonical IDs).
func jtypeOf(sig string) body.JType {
	switch sig {
	case "V":
		return body.TVoid
	case "Z":
		return body.TBoolean
	case "B":
		return body.TByte
	case "S":
		return body.TShort
	case "C":
		return body.TChar
	case "I":
		return body.JType{Kind: body.Prim, Name: "int"}
	case "J":
		return body.JType{Kind: body.Prim, Name: "long"}
	case "F":
		return body.JType{Kind: body.Prim, Name: "float"}
	case "D":
		return body.JType{Kind: body.Prim, Name: "double"}
	case "Ljava/lang/String;":
		return body.TString
	}
	if strings.HasPrefix(sig, "[") {
		e := jtypeOf(sig[1:])
		return body.JType{Kind: body.Array, Elem: &e}
	}
	if strings.HasPrefix(sig, "L") && strings.HasSuffix(sig, ";") && !strings.Contains(sig, "<") {
		return body.JType{Kind: body.Ref, Name: libCanonical(strings.ReplaceAll(sig[1:len(sig)-1], "/", "."))}
	}
	return body.JType{Kind: body.Ref, Name: body.Unknown}
}

// simple reports whether the oracle samples a parameter of this type: primitives, String and their arrays.
func simple(t body.JType) bool {
	switch t.Kind {
	case body.Prim, body.Str:
		return true
	case body.Array:
		return t.Elem != nil && (t.Elem.Kind == body.Prim || t.Elem.Kind == body.Str)
	}
	return false
}

// oracleCandidates are every compiled body of the modules that type-check clean on both compilers, with the
// oracle's call shape, or the reason it has none.
func (l *library) oracleCandidates(clean map[string]bool) []*oracleBody {
	var out []*oracleBody
	for _, u := range l.final.Corpus.Units {
		if len(u.Decls) == 0 || u.Decls[0].K != "Type" || u.Decls[0].DKind == "" {
			continue
		}
		module := u.DModule
		var visit func(t *ir.Node)
		visit = func(t *ir.Node) {
			if t.DKind == "" {
				return
			}
			lt := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
			for _, m := range t.Members {
				if m.K == "Type" {
					visit(m)
				}
				if m.K != "Method" || m.Body == nil || m.Body.K != "Block" || m.Body.Kind != "" || lt == nil {
					continue
				}
				out = append(out, l.oracleShape(module, clean[module], t, lt, m))
			}
		}
		for _, d := range u.Decls {
			if d.K == "Type" {
				visit(d)
			}
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].info.element < out[j].info.element })
	return out
}

// oracleShape is one body's call shape.
func (l *library) oracleShape(module string, clean bool, t *ir.Node, lt *libType, m *ir.Node) *oracleBody {
	ob := &oracleBody{module: module, info: &oracleInfo{element: m.Element, typeID: lt.id, project: l.opts.Project,
		tag: l.pinTag(), name: m.Name, values: map[string]bool{}, names: map[string]string{}}}
	info := ob.info
	noOracle := func(why string) *oracleBody { ob.reason = why; return ob }
	ctor := m.Role == "ctor"
	if ctor {
		info.name = "<init>"
	}
	info.static, info.ctor = hasWord(m.Mods, "static"), ctor
	for _, p := range m.Params {
		if p.Implicit && (p.Local == "F" || p.Local == "N") {
			continue // R8's file and line
		}
		info.params = append(info.params, jtypeOf(p.Type))
	}
	info.returns = body.TVoid
	if !ctor {
		info.returns = jtypeOf(m.Returns)
	}
	spelled, _ := l.calls.spelled(lt)
	info.dClass, info.dMember = spelled, dNameOf(m)
	switch {
	case !clean:
		return noOracle("its module doesn't type-check on both compilers")
	case len(t.TypeParams) > 0 || l.genericOuter(lt):
		return noOracle("a member of a generic class (the oracle samples no type arguments yet)")
	case len(m.TypeParams) > 0:
		return noOracle("a generic method")
	case t.DKind == "interface":
		return noOracle("an interface's default method")
	case hasWord(t.DMods, "abstract") && !info.static:
		return noOracle("a member of an abstract class (no minimal subclass in compiled code yet)")
	case lt.outer != nil && !lt.hoisted && !hasWord(t.DMods, "static") && t.Nesting == "inner":
		return noOracle("a member of an inner class (its outer instance)")
	case blocking(m) != "":
		return noOracle(blocking(m))
	case controlling(lt.id, m) != "":
		return noOracle(controlling(lt.id, m))
	}
	java := 0
	for _, p := range m.Params {
		if p.Implicit && (p.Local == "F" || p.Local == "N") {
			continue
		}
		pt := info.params[java]
		java++
		switch {
		case simple(pt):
		case pt.Kind == body.Ref && pt.Name != body.Unknown && l.types[pt.Name] != nil && p.DType != "" &&
			!strings.ContainsAny(p.DType, "!("):
			info.names[pt.Name] = p.DType // sampled as a typed null (the oracle's reference sample)
		default:
			return noOracle("a parameter the oracle doesn't sample (" + pt.String() + ")")
		}
	}
	if !ctor && info.returns.Kind != body.Void && !body.Comparable(info.returns) {
		return noOracle("a result the oracle doesn't compare (" + info.returns.String() + ")")
	}
	if info.sandbox = sandboxed(m); info.sandbox != "" {
		ob.target.Sandbox = true
	}
	switch {
	case ctor:
		ob.target = body.ReplayTarget{New: spelled, Sandbox: ob.target.Sandbox}
	case info.static:
		ob.target = body.ReplayTarget{Call: spelled + "." + info.dMember, Sandbox: ob.target.Sandbox}
	default:
		// an object made without a constructor, as Temurin's driver makes it (Unsafe.allocateInstance): fields hold
		// their defaults on both sides
		ob.target = body.ReplayTarget{Call: "self." + info.dMember, Sandbox: ob.target.Sandbox,
			Setup: "    auto storage = new void[__traits(classInstanceSize, " + spelled + ")];\n" +
				"    storage[] = __traits(initSymbol, " + spelled + ")[];\n" +
				"    auto self = cast(" + spelled + ") storage.ptr; // no constructor, as Temurin's allocateInstance\n"}
	}
	ob.target.Names, ob.target.Values = info.names, info.values
	return ob
}

// genericOuter reports whether a member type sits inside a generic type (its D type needs template arguments).
func (l *library) genericOuter(lt *libType) bool {
	for t := lt.outer; t != nil; t = t.outer {
		if len(t.node.TypeParams) > 0 {
			return true
		}
	}
	return false
}

// blocking is why the oracle never calls a body on Temurin: it parks, waits or sleeps (the emit path's
// body.Blocking, read off the lowered calls).
func blocking(m *ir.Node) string {
	why := ""
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if why != "" {
			return false
		}
		text := n.Callee + " " + n.Text + " " + n.Sym
		for _, w := range []string{"parkCurrent", "objectWait", ".park(", ".sleep(", ".join(", "LockSupport", ".wait("} {
			if strings.Contains(text, w) {
				why = "it may block (" + w + ")"
			}
		}
		return why == ""
	})
	return why
}

// sandboxed is why a body's oracle runs in a private directory: it opens or changes files.
func sandboxed(m *ir.Node) string {
	why := ""
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if why == "" && strings.HasPrefix(n.Sym, "M:") && strings.Contains(n.Sym, "java.io.File") {
			why = "it touches files (" + n.Sym + ")"
		}
		return why == ""
	})
	return why
}

// LibraryOracleOptions select an oracle run.
type LibraryOracleOptions struct {
	Clean    map[string]bool // modules that type-check clean on both compilers
	Scratch  string
	Jobs     int
	Shards   int
	Compiler map[string]string // dmd, ldc2 -> binary
}

// runOracle records and replays every candidate.
func (l *library) runOracle(opts LibraryOracleOptions) *LibraryOracle {
	res := &LibraryOracle{NoOracleBy: map[string]int{}, FailingBy: map[string]int{}, Unbuilt: map[string]string{},
		Results: map[string]string{}, Seconds: map[string]int{}}
	clock := newClock()
	cands := l.oracleCandidates(opts.Clean)
	res.Candidates = len(cands)
	var live []*oracleBody
	for _, ob := range cands {
		if ob.reason == "" {
			live = append(live, ob)
		}
	}
	// Temurin, in parallel shards (each JVM its own scratch); a crash ends only its shard's attempt
	p := &Porter{U: l.u}
	opens := l.oracleOpens()
	shards := opts.Shards
	if shards <= 0 {
		shards = 4
	}
	res.Shards = shards
	caseSets := make([]map[string][]body.Case, shards)
	whySets := make([]map[string]string, shards)
	parallel(shards, func(i int) {
		var calls []body.OracleBody
		for j := i; j < len(live); j += shards {
			calls = append(calls, javaCall(live[j].info))
		}
		caseSets[i], whySets[i] = map[string][]body.Case{}, map[string]string{}
		p.javaRuns(calls, opens, filepath.Join(opts.Scratch, fmt.Sprintf("java-%02d", i)), caseSets[i], whySets[i],
			func(s string) { l.log("%s", s) })
	})
	for _, ob := range live {
		for i := range caseSets {
			if c, ok := caseSets[i][ob.info.element]; ok {
				ob.cases = c
			}
			if w := whySets[i][ob.info.element]; w != "" && ob.reason == "" && ob.cases == nil {
				ob.reason = "Temurin: " + w
			}
		}
		if ob.cases == nil && ob.reason == "" {
			ob.reason = "Temurin recorded no case"
		}
	}
	res.Seconds["temurin"] = clock.lap()
	// replays, per module
	byModule := map[string][]*oracleBody{}
	replays := map[string]string{}
	imports := map[string]map[string]bool{}
	for _, ob := range live {
		if ob.reason != "" {
			continue
		}
		modImports := map[string]bool{}
		exception := func(java string) (string, error) {
			switch java {
			case "java.lang.Throwable", "java.lang.Exception":
				return lastPart(java), nil
			}
			lt := l.types[java]
			if lt == nil || l.declaredNode(l.final, java) == nil {
				return "", fmt.Errorf("the thrown %s is not compiled", java)
			}
			spelled, imp := l.calls.spelled(lt)
			name, symbol, _ := strings.Cut(imp, "=")
			modImports["import "+headPart(symbol)+" : "+name+";"] = true
			return spelled, nil
		}
		text, err := body.DReplay(ob.info.element, ob.target, ob.info.params, ob.info.returns, ob.cases, exception)
		if err != nil {
			ob.reason = "replay: " + err.Error()
			continue
		}
		byModule[ob.module] = append(byModule[ob.module], ob)
		replays[ob.module] += "\n" + text
		if imports[ob.module] == nil {
			imports[ob.module] = map[string]bool{}
		}
		for k := range modImports {
			imports[ob.module][k] = true
		}
	}
	// archives per compiler: the tree's modules that compile alone, and the hand packages it imports
	verdicts := map[string]map[string]string{} // compiler -> element -> "" or failure
	for _, compiler := range []string{"dmd", "ldc2"} {
		bin := opts.Compiler[compiler]
		dir := filepath.Join(opts.Scratch, compiler)
		jdkLib, handLib, err := l.oracleArchives(bin, dir, opts.Jobs)
		res.Seconds["archives-"+compiler] = clock.lap()
		verdicts[compiler] = map[string]string{}
		if err != nil {
			for _, obs := range byModule {
				for _, ob := range obs {
					verdicts[compiler][ob.info.element] = "archive: " + err.Error()
				}
			}
			continue
		}
		var modules []string
		for m := range byModule {
			modules = append(modules, m)
		}
		sort.Strings(modules)
		var mu sync.Mutex
		jobs := opts.Jobs
		if jobs <= 0 {
			jobs = 24
		}
		sem := make(chan struct{}, jobs)
		var wg sync.WaitGroup
		for _, m := range modules {
			wg.Add(1)
			sem <- struct{}{}
			go func(m string) {
				defer wg.Done()
				defer func() { <-sem }()
				var ims []string
				for k := range imports[m] {
					ims = append(ims, k)
				}
				sort.Strings(ims)
				out, unbuilt := l.runModule(bin, filepath.Join(dir, "run", m), m, ims, replays[m], jdkLib, handLib,
					byModule[m])
				mu.Lock()
				defer mu.Unlock()
				if unbuilt != "" {
					res.Unbuilt[compiler+" "+m] = unbuilt
				}
				for el, v := range out {
					verdicts[compiler][el] = v
				}
			}(m)
		}
		wg.Wait()
		res.Seconds["replays-"+compiler] = clock.lap()
	}
	modulesRun := map[string]bool{}
	for _, ob := range cands {
		el := ob.info.element
		switch {
		case ob.reason != "":
			res.NoOracle++
			res.NoOracleBy[oracleForm(ob.reason)]++
			res.Results[el] = "noOracle: " + ob.reason
			continue
		}
		modulesRun[ob.module] = true
		d, dok := verdicts["dmd"][el]
		c, cok := verdicts["ldc2"][el]
		switch {
		case !dok || !cok:
			res.NoOracle++
			res.NoOracleBy["the runner reported nothing"]++
			res.Results[el] = "noOracle: the runner reported nothing"
		case strings.HasPrefix(d, "runner: ") || strings.HasPrefix(c, "runner: "):
			why := d
			if why == "" {
				why = c
			}
			res.NoOracle++
			res.NoOracleBy["the module's runner doesn't build"]++
			res.Results[el] = "noOracle: " + why
		case d == "" && c == "":
			res.Verified++
			res.Results[el] = ""
		default:
			why := "dmd: " + d
			if d == "" {
				why = "ldc2: " + c
			}
			res.Failing++
			res.FailingBy[failForm(why)]++
			res.Results[el] = "fail: " + why
		}
	}
	res.Modules = len(modulesRun)
	return res
}

// oracleForm is a noOracle reason's form.
func oracleForm(why string) string {
	if i := strings.Index(why, " ("); i > 0 {
		why = why[:i]
	}
	if i := strings.Index(why, ": "); i > 0 && !strings.HasPrefix(why, "Temurin") {
		why = why[:i]
	}
	if len(why) > 90 {
		why = why[:90]
	}
	return why
}

// failForm is a failure's form: the compiler and the assertion or exception kind.
func failForm(why string) string {
	compiler, rest, _ := strings.Cut(why, ": ")
	switch {
	case strings.Contains(rest, "core.exception.AssertError"), strings.Contains(rest, "Assertion failure"):
		return compiler + ": a result differs from Temurin's"
	case strings.Contains(rest, "compiler: "):
		return compiler + ": reaches a stub"
	case strings.HasPrefix(rest, "the runner failed"):
		return compiler + ": crashes (a call into an unbuilt or native symbol, or a null dereference)"
	}
	if i := strings.Index(rest, "): "); i > 0 {
		rest = rest[i+3:]
	}
	if len(rest) > 60 {
		rest = rest[:60]
	}
	return compiler + ": " + rest
}

// javaCall is a body's Temurin call.
func javaCall(info *oracleInfo) body.OracleBody {
	call := body.OracleBody{Element: info.element, Type: info.typeID, Name: info.name, Static: info.static,
		Params: info.params, Returns: info.returns, Inputs: body.InputsOf(info.element, info.params, info.values)}
	if info.ctor {
		call.Name, call.Ctor = "<init>", info.params
		if call.Ctor == nil {
			call.Ctor = []body.JType{}
		}
	}
	return call
}

// oracleOpens are the Java module/package pairs the driver opens: every package of the corpus.
func (l *library) oracleOpens() []string {
	seen := map[string]bool{}
	for _, u := range l.final.Corpus.Units {
		if u.Module != "" && u.Package != "" {
			seen[u.Module+"/"+u.Package] = true
		}
	}
	var out []string
	for k := range seen {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}

// importFlags are the -I roots: the tree's packages and the repository's.
func (l *library) importFlags() []string {
	var out []string
	pk, _ := filepath.Glob(filepath.Join(l.opts.Out, "packages", "*", "source"))
	sort.Strings(pk)
	for _, d := range pk {
		out = append(out, "-I"+d)
	}
	for _, r := range NewRepo(l.root).ImportRoots() {
		out = append(out, "-I"+r)
	}
	return out
}

// oracleArchives builds a compiler's archive of every tree module that compiles alone, and one of the hand-written
// modules the tree imports (compiled once with -i, the tree excluded).
func (l *library) oracleArchives(bin, dir string, jobs int) (string, string, error) {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", "", err
	}
	flags := append([]string{"-preview=dip1000"}, l.importFlags()...)
	var sources []string
	filepath.Walk(filepath.Join(l.opts.Out, "packages"), func(path string, info os.FileInfo, err error) error {
		if err == nil && !info.IsDir() && strings.HasSuffix(path, ".d") {
			sources = append(sources, path)
		}
		return nil
	})
	sort.Strings(sources)
	objDir := filepath.Join(dir, "jdk")
	os.MkdirAll(objDir, 0o755)
	objs := make([]string, len(sources))
	n := len(sources)
	if jobs <= 0 {
		jobs = 24
	}
	sem := make(chan struct{}, jobs)
	var wg sync.WaitGroup
	for i := 0; i < n; i++ {
		wg.Add(1)
		sem <- struct{}{}
		go func(i int) {
			defer wg.Done()
			defer func() { <-sem }()
			o := filepath.Join(objDir, fmt.Sprintf("m%04d.o", i))
			cmd := exec.Command(bin, append(append([]string{"-c", "-of=" + o}, flags...), sources[i])...)
			cmd.Env = CompilerEnv()
			if cmd.Run() == nil {
				objs[i] = o
			}
		}(i)
	}
	wg.Wait()
	var built []string
	for _, o := range objs {
		if o != "" {
			built = append(built, o)
		}
	}
	jdkLib := filepath.Join(dir, "libjdk.a")
	os.Remove(jdkLib)
	if out, err := exec.Command("ar", append([]string{"rcs", jdkLib}, built...)...).CombinedOutput(); err != nil {
		return "", "", fmt.Errorf("ar: %v: %s", err, out)
	}
	// the hand-written modules the tree imports, compiled once
	external := map[string]bool{"flint.java.internal.oraclesandbox": true}
	for _, s := range sources {
		data, _ := os.ReadFile(s)
		for _, m := range importedModules(string(data)) {
			if !strings.HasPrefix(m, l.opts.Prefix+".") && !strings.HasPrefix(m, "std.") &&
				!strings.HasPrefix(m, "core.") {
				external[m] = true
			}
		}
	}
	var lines []string
	for _, m := range sortedKeys(external) {
		lines = append(lines, "static import "+m+";")
	}
	dummy := filepath.Join(dir, "handroots.d")
	os.WriteFile(dummy, []byte("module flint_compile_library_handroots;\n\n"+strings.Join(lines, "\n")+"\n"), 0o644)
	// one archive for the hand-written closure (-lib: never -op with absolute paths, which writes each object beside
	// its source in the repository)
	handLib := filepath.Join(dir, "libhand.a")
	os.Remove(handLib)
	cmd := exec.Command(bin, append(append([]string{"-lib", "-of=" + handLib, "-i=-" + l.opts.Prefix}, flags...),
		dummy)...)
	cmd.Dir, cmd.Env = dir, CompilerEnv()
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	if err := cmd.Run(); err != nil {
		return "", "", fmt.Errorf("the hand packages don't compile: %s", FirstError(stderr.String()))
	}
	return jdkLib, handLib, nil
}

// libraryRunner is the oracle's runner: it runs the replays of one module, or one replay by its element.
func libraryRunner(module string) string {
	return `module flint_compile_library_oracle_runner;

import core.runtime : Runtime, UnitTestResult;
static import target = ` + module + `;

shared static this()
{
    Runtime.extendedModuleUnitTester = () => UnitTestResult(0, 0, true, false);
}

void main(string[] args) @system
{
    import core.stdc.stdio : printf;

    static foreach (test; __traits(getUnitTests, target))
    {{
        static foreach (uda; __traits(getAttributes, test))
        {
            static if (is(typeof(uda) == string) && uda.length > 12 && uda[0 .. 12] == "port:oracle ")
            if (args.length < 2 || args[1] == uda[12 .. $])
            {
                try
                {
                    test();
                    printf("PASS\t%.*s\n", cast(int) uda.length - 12, uda.ptr + 12);
                }
                catch (Throwable e)
                {
                    printf("FAIL\t%.*s\t%.*s(%d): %.*s\n", cast(int) uda.length - 12, uda.ptr + 12,
                        cast(int) e.file.length, e.file.ptr, cast(int) e.line, cast(int) e.msg.length, e.msg.ptr);
                }
            }
        }
    }}
}
`
}

// runModule builds one module's runner (its scratch copy with the replays, linked before the archives so its
// definitions win) and runs it; a crash reruns each replay alone.
func (l *library) runModule(bin, dir, module string, imports []string, replays, jdkLib, handLib string,
	obs []*oracleBody) (map[string]string, string) {
	out := map[string]string{}
	os.RemoveAll(dir)
	os.MkdirAll(dir, 0o755)
	var source string
	filepath.Walk(filepath.Join(l.opts.Out, "packages"), func(path string, info os.FileInfo, err error) error {
		if err == nil && strings.HasSuffix(path, "/"+strings.ReplaceAll(module, ".", "/")+".d") {
			source = path
		}
		return nil
	})
	text, err := os.ReadFile(source)
	if err != nil {
		return out, "no source"
	}
	copyText := string(text) + "\n" + strings.Join(imports, "\n") + "\n" + replays
	copyPath := filepath.Join(dir, "module.d")
	os.WriteFile(copyPath, []byte(copyText), 0o644)
	runner := filepath.Join(dir, "runner.d")
	os.WriteFile(runner, []byte(libraryRunner(module)), 0o644)
	exe := filepath.Join(dir, "runner")
	args := append([]string{"-unittest", "-preview=dip1000", "-of=" + exe}, l.importFlags()...)
	args = append(args, copyPath, runner, jdkLib, handLib, "-L--unresolved-symbols=ignore-all")
	cmd := exec.Command(bin, args...)
	cmd.Dir, cmd.Env = dir, CompilerEnv()
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	if err := cmd.Run(); err != nil {
		why := "runner: " + FirstError(stderr.String())
		for _, ob := range obs {
			out[ob.info.element] = why
		}
		return out, why
	}
	runOnce := func(only ...string) (string, string, error) {
		run := exec.Command(exe, only...)
		run.Dir = dir
		var so, se bytes.Buffer
		run.Stdout, run.Stderr = &so, &se
		err := run.Run()
		return so.String(), se.String(), err
	}
	read := func(stdout string) {
		for _, line := range strings.Split(stdout, "\n") {
			parts := strings.SplitN(line, "\t", 3)
			switch {
			case len(parts) >= 2 && parts[0] == "PASS":
				out[parts[1]] = ""
			case len(parts) == 3 && parts[0] == "FAIL":
				out[parts[1]] = parts[2]
			}
		}
	}
	stdout, _, err := runOnce()
	if err == nil {
		read(stdout)
		return out, ""
	}
	for _, ob := range obs {
		so, se, err := runOnce(ob.info.element)
		if err != nil {
			out[ob.info.element] = "the runner failed: " + tail(se, 200)
			continue
		}
		read(so)
	}
	return out, ""
}

// clock measures the oracle's steps.
type clock struct{ last int64 }

func newClock() *clock { return &clock{last: nowSeconds()} }

func (c *clock) lap() int {
	now := nowSeconds()
	d := now - c.last
	c.last = now
	return int(d)
}

// writeOracle writes the oracle results beside the census.
func (l *library) writeOracle(res *LibraryOracle) error {
	data, err := json.MarshalIndent(res, "", " ")
	if err != nil {
		return err
	}
	return writeLibFile(filepath.Join(l.opts.Out, "oracle.json"), string(data)+"\n")
}

func nowSeconds() int64 { return time.Now().Unix() }

// controlTypes are the classes whose members control processes, threads or the JVM: a body of theirs, or one that
// calls them, never runs on Temurin. ProcessHandleImpl#destroy on an object made without a constructor is kill(0):
// it terminated the oracle's own process group on 2026-12-04.
var controlTypes = []string{"java.lang.ProcessHandleImpl", "java.lang.ProcessImpl", "java.lang.ProcessBuilder",
	"java.lang.Process", "java.lang.ProcessHandle", "java.lang.ProcessEnvironment", "java.lang.Runtime",
	"java.lang.System", "java.lang.Shutdown", "java.lang.ApplicationShutdownHooks", "java.lang.Terminator",
	"java.lang.Thread", "java.lang.ThreadGroup", "java.lang.VirtualThread", "java.lang.ThreadBuilders",
	"java.util.concurrent.ForkJoinPool", "java.util.concurrent.ThreadPoolExecutor", "java.io.Console"}

// controlling is why a body never runs on Temurin because it controls processes, threads or the JVM ("" if not).
func controlling(typeID string, m *ir.Node) string {
	for _, c := range controlTypes {
		if typeID == c || strings.HasPrefix(typeID, c+".") {
			return "it controls processes, threads or the JVM (" + c + ")"
		}
	}
	why := ""
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if why != "" || !strings.HasPrefix(n.Sym, "M:") {
			return why == ""
		}
		owner := libCanonical(strings.TrimPrefix(n.Sym, "M:"))
		for _, c := range controlTypes {
			if strings.HasPrefix(owner, c+".") {
				why = "it controls processes, threads or the JVM (calls " + c + ")"
			}
		}
		return why == ""
	})
	return why
}
