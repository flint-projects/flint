// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/buildinit"
	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/tables"
)

// The whole-library compile's back end (ADR-038): one leaf module per top-level type under the tree's prefix, the
// generated stub helper, and the DUB layout. Java's packages import each other in cycles, which DUB packages can't,
// so a DUB package holds one strongly connected component of the Java package graph the printed imports give.

// LibraryModule is one printed D module.
type LibraryModule struct {
	Module   string   `json:"module"`
	Java     string   `json:"java"`              // the top-level Java type
	Package  string   `json:"package"`           // the Java package
	DUB      string   `json:"dub"`               // the DUB sub-package that holds it
	Path     string   `json:"path"`              // relative to the tree
	Bytes    int      `json:"bytes"`             // D source bytes
	Compiled int      `json:"compiled"`          // bodies the IR lowered
	Stubbed  int      `json:"stubbed"`           // bodies that are stubs
	Imports  []string `json:"imports,omitempty"` // the compiled modules it imports
	External []string `json:"external,omitempty"`
	Conflict []string `json:"conflicts,omitempty"` // a name two imports would bind
}

// LibraryPackage is one DUB sub-package of the tree.
type LibraryPackage struct {
	Name         string   `json:"name"`
	JavaPackages []string `json:"javaPackages"`
	Modules      int      `json:"modules"`
	Depends      []string `json:"depends,omitempty"`  // sub-packages of the tree
	External     []string `json:"external,omitempty"` // flint:* packages
}

// write prints the tree, its DUB layout and its census.
func (l *library) write() error {
	out := l.opts.Out
	if err := os.RemoveAll(filepath.Join(out, "packages")); err != nil {
		return err
	}
	p := &Printer{Root: l.root, DefaultsParams: true, Library: true, Verbatim: map[*ir.Node]string{}}
	var modules []*LibraryModule
	texts := map[string]string{}
	units := map[string]*ir.Unit{}
	upstream := ""
	licenceLine := ""
	if entry, err := (&Porter{U: l.u}).LicenceOf(l.opts.Project, l.pinTag()); err == nil {
		licenceLine, _ = LicenceLine(entry)
	}
	upstream = l.opts.Project + "@" + l.pinTag()
	for _, u := range l.final.Corpus.Units {
		if len(u.Decls) == 0 || u.Decls[0].K != "Type" || u.Decls[0].DKind == "" {
			continue
		}
		lt := l.types[libCanonical(u.Name)]
		u.DModule, u.Upstream, u.LicenceLine, u.Leaf = lt.module, upstream, licenceLine, true
		u.Licence = l.licence(u)
		l.placeSnapshots(p, u)
		l.placeRuntime(p, u)
		l.placeAdapters(p, u)
		l.runtimeImports(u)
		l.settlePrint(p, u)
		mod, text, err := l.moduleText(p, u)
		if err != nil {
			l.census.printFailed(lt.id, err.Error())
			continue
		}
		mod.Java, mod.Package = lt.id, u.Package
		modules = append(modules, mod)
		texts[mod.Module] = text
		units[mod.Module] = u
	}
	stub := l.stubModule()
	// the package graph and its components
	compiled := map[string]*LibraryModule{}
	for _, m := range modules {
		compiled[m.Module] = m
	}
	for _, m := range modules {
		var internalImports, external []string
		for _, imp := range importedModules(texts[m.Module]) {
			switch {
			case compiled[imp] != nil:
				internalImports = append(internalImports, imp)
			case imp == stub.module || strings.HasPrefix(imp, l.runtimePrefix()+"."):
				internalImports = append(internalImports, imp) // the generated stub and runtime support
			default:
				external = append(external, imp)
			}
		}
		m.Imports, m.External = internalImports, external
	}
	stubPkg := "java.lang"
	if lt := l.types["java.lang.UnsupportedOperationException"]; lt == nil || l.declaredNode(l.final, lt.id) == nil {
		stubPkg = ""
	}
	pkgs := l.components(modules, stub, stubPkg)
	for _, m := range modules {
		m.Path = filepath.Join("packages", m.DUB, "source", strings.ReplaceAll(m.Module, ".", "/")+".d")
		m.Bytes = len(texts[m.Module])
		if err := writeLibFile(filepath.Join(out, m.Path), texts[m.Module]); err != nil {
			return err
		}
	}
	stubDUB := pkgs[0].Name
	for _, pk := range pkgs {
		for _, jp := range pk.JavaPackages {
			if jp == stubPkg {
				stubDUB = pk.Name
			}
		}
	}
	if err := writeLibFile(filepath.Join(out, "packages", stubDUB, "source", strings.ReplaceAll(stub.module, ".", "/")+
		".d"), stub.text); err != nil {
		return err
	}
	if len(l.snapshots) > 0 {
		path := filepath.Join(out, "packages", stubDUB, "source",
			strings.ReplaceAll(buildinit.SnapshotTagModule, ".", "/")+".d")
		if err := writeLibFile(path, buildinit.SnapshotTagText()); err != nil {
			return err
		}
	}
	if runtime, ok := l.runtimeSources(); ok {
		for module, text := range runtime {
			path := filepath.Join(out, "packages", stubDUB, "source", strings.ReplaceAll(module, ".", "/")+".d")
			if err := writeLibFile(path, text); err != nil {
				return err
			}
		}
	}
	if err := l.writeDUB(pkgs); err != nil {
		return err
	}
	if err := l.writeProbes(modules, units); err != nil {
		return err
	}
	l.census.finish(modules, pkgs)
	if err := l.writeFindings(filepath.Join(out, "findings.json"), units); err != nil {
		return err
	}
	return l.census.write(l.opts.Census, filepath.Join(out, "summary.md"))
}

// pinTag is the corpus project's pinned version.
func (l *library) pinTag() string {
	for k := range l.u.Pins {
		if k.project == l.opts.Project {
			return k.tag
		}
	}
	return ""
}

// settlePrint prints each member of a unit alone first: a member the printer has no spelling for becomes a stub (a
// body) or pending (a field), so one form never drops a type.
func (l *library) settlePrint(p *Printer, u *ir.Unit) {
	var visit func(t *ir.Node)
	visit = func(t *ir.Node) {
		if t.DKind == "" {
			return
		}
		var kept []*ir.Node
		for _, m := range t.Members {
			if m.K != "Field" || m.Storage != "skipped" { // serialVersionUID: no declaration
				kept = append(kept, m)
			}
		}
		t.Members = kept
		for i, m := range t.Members {
			switch m.K {
			case "Type":
				visit(m)
			case "Method":
				if m.Origin == "implicit" || m.Origin == "mandated" {
					continue
				}
				if err := tryPrint(func() { p.member(m, t, 4, nil) }); err != "" {
					if m.Body != nil && m.Body.Kind == "" {
						if l.stubs[m] == "" {
							l.census.uncompiled(t, m)
						}
						l.stub(t, m, "print: "+err)
						if tryPrint(func() { p.member(m, t, 4, nil) }) == "" {
							continue
						}
					}
					t.Members[i] = &ir.Node{K: "Refused", Form: "member", Element: m.Element, Why: "print: " + err,
						Sym: m.Sym, Mods: ir.PendingMods(m), By: "compile-library", Implicit: true}
					l.census.printPending(m.Element, err)
				}
			case "Field":
				if err := tryPrint(func() { p.field(m, nil) }); err != "" {
					t.Members[i] = &ir.Node{K: "Refused", Form: "member", Element: m.Element, Why: "print: " + err,
						Sym: m.Sym, Mods: ir.PendingMods(m), By: "compile-library", Implicit: true}
					l.census.printPending(m.Element, err)
				}
			}
		}
	}
	for _, d := range u.Decls {
		if d.K == "Type" {
			visit(d)
		}
	}
}

// tryPrint runs a printer call, returning its failure ("" when it printed).
func tryPrint(f func()) (msg string) {
	defer func() {
		if r := recover(); r != nil {
			if e, ok := r.(*PrintError); ok {
				msg = e.Error()
			} else {
				msg = fmt.Sprint(r)
			}
		}
	}()
	f()
	return ""
}

// moduleText prints one unit's leaf module with its imports: the NAME=symbol imports every type of the unit records,
// those its text names, and mixin JavaObject's.
func (l *library) moduleText(p *Printer, u *ir.Unit) (*LibraryModule, string, error) {
	region, err := p.RegionText(u)
	if err != nil {
		return nil, "", err
	}
	header, err := moduleHeaderOf([]*ir.Unit{u})
	if err != nil {
		return nil, "", err
	}
	mod := &LibraryModule{Module: u.DModule}
	named := codeIdentifiers(withoutLazyImports(withoutDefaultsBodies(region)))
	imports := map[string]string{}
	forcedNames := map[string]bool{}
	statics := map[string]bool{}
	var visit func(t *ir.Node)
	visit = func(t *ir.Node) {
		for _, imp := range t.Imports {
			forced := strings.HasPrefix(imp, "!") // a mixed-in Defaults body's (CL14i)
			name, symbol, _ := strings.Cut(strings.TrimPrefix(imp, "!"), "=")
			symbol = l.runtimeSymbol(symbol)
			if strings.HasPrefix(name, "#") { // CL18: spelled through its module
				if symbol != u.DModule {
					statics[symbol] = true
				}
				continue
			}
			if !named[name] && !forced || headPart(symbol) == u.DModule {
				continue
			}
			if have, ok := imports[name]; ok && have != symbol {
				mod.Conflict = append(mod.Conflict, name+": "+have+" and "+symbol)
				continue
			}
			imports[name] = symbol
			if forced {
				forcedNames[name] = true
			}
		}
		for _, m := range t.Members {
			if m.K == "Type" {
				visit(m)
			}
		}
	}
	for _, d := range u.Decls {
		if d.K == "Type" {
			visit(d)
		}
	}
	// CL48: an import only function bodies need is declared in those bodies
	movable := map[string]string{}
	for name, symbol := range imports {
		if !forcedNames[name] {
			movable[name] = symbol
		}
	}
	moduleNames, localized := localizeImports(region, movable, forcedNames)
	for name := range movable {
		if !moduleNames[name] {
			delete(imports, name)
			if l.analysis != nil {
				l.analysis.note("CL48", u.Name+": "+name)
			}
		}
	}
	region = localized
	if strings.Contains(region, "mixin JavaObject;") {
		imports["JavaObject"] = "flint.java.lang.javaobject.JavaObject"
	}
	for _, entry := range ruleImports() {
		if named[entry[0]] && imports[entry[0]] == "" && entry[0] != "List" && entry[0] != "Set" &&
			entry[0] != "Collection" && entry[0] != "Map" && entry[0] != "Optional" {
			imports[entry[0]] = entry[1] + "." + entry[0]
		}
	}
	var names []string
	for name := range imports {
		names = append(names, name)
	}
	sort.Strings(names)
	var lines []string
	for _, name := range names {
		lines = append(lines, "import "+headPart(imports[name])+" : "+name+";")
	}
	for _, module := range sortedKeys(statics) {
		lines = append(lines, "static import "+module+";")
	}
	text := header + "/// The Java type `" + u.Name + "`.\nmodule " + u.DModule + ";\n\n"
	if len(lines) > 0 {
		text += strings.Join(lines, "\n") + "\n\n"
	}
	text += "@safe:\n\n" + region
	return mod, text, nil
}

// ruleImports are the rulebook's import table (Nullable from std.typecons, Any from flint.engine.aot.any, ...).
func ruleImports() [][2]string {
	return tables.RulebookImports()
}

// importedModules are the modules a D text imports.
func importedModules(text string) []string {
	seen := map[string]bool{}
	var out []string
	for _, line := range strings.Split(text, "\n") {
		line = strings.TrimSpace(line)
		if !strings.HasPrefix(line, "import ") && !strings.HasPrefix(line, "static import ") {
			continue
		}
		mod := strings.TrimSpace(strings.TrimPrefix(strings.TrimPrefix(line, "static "), "import "))
		if i := strings.IndexAny(mod, " :;"); i >= 0 {
			mod = mod[:i]
		}
		if !seen[mod] {
			seen[mod] = true
			out = append(out, mod)
		}
	}
	sort.Strings(out)
	return out
}

// stubModule is the generated helper every stub calls.
type stubSource struct{ module, text string }

func (l *library) stubModule() stubSource {
	module := l.stubHelper()
	text := "// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0\n" +
		"// Generated by flint-porter compile-library (ADR-038). Do not edit.\n\n" +
		"/// The exception a body the compiler can't compile yet throws.\nmodule " + module + ";\n\n"
	uoe := l.types["java.lang.UnsupportedOperationException"]
	if uoe != nil && l.declaredNode(l.final, uoe.id) != nil {
		text += "import " + uoe.module + " : UnsupportedOperationException;\n\n@safe:\n\n" +
			"/// Java's UnsupportedOperationException with the compiler's refusal (ADR-038's stub body).\n" +
			"Throwable compilerStub(string reason, string file = __FILE__, size_t line = __LINE__)\n{\n" +
			"    return new UnsupportedOperationException(\"compiler: \" ~ reason, file, line);\n}\n" + defaultOfText
	} else {
		text += "@safe:\n\n/// The compiler's refusal (ADR-038's stub body); Java's UnsupportedOperationException " +
			"isn't declared yet.\nThrowable compilerStub(string reason, string file = __FILE__, size_t line = __LINE__)\n" +
			"{\n    return new Exception(\"compiler: \" ~ reason, file, line);\n}\n" + defaultOfText
	}
	return stubSource{module, text}
}

// components groups the modules into DUB packages: the strongly connected components of the Java package graph
// (Tarjan), each named after its packages.
func (l *library) components(modules []*LibraryModule, stub stubSource, stubPkg string) []*LibraryPackage {
	pkgOf := map[string]string{}
	edges := map[string]map[string]bool{}
	var nodes []string
	for _, m := range modules {
		pkgOf[m.Module] = m.Package
	}
	pkgOf[stub.module] = stubPkg
	for _, m := range modules {
		if edges[m.Package] == nil {
			edges[m.Package] = map[string]bool{}
			nodes = append(nodes, m.Package)
		}
		for _, imp := range m.Imports {
			if q := pkgOf[imp]; q != "" && q != m.Package {
				edges[m.Package][q] = true
			}
		}
	}
	// a stub caller depends on the stub helper's package
	sort.Strings(nodes)
	index, low := map[string]int{}, map[string]int{}
	onStack := map[string]bool{}
	var stack []string
	var comps [][]string
	n := 0
	var strong func(v string)
	strong = func(v string) {
		index[v], low[v] = n, n
		n++
		stack = append(stack, v)
		onStack[v] = true
		for _, w := range sortedKeys(edges[v]) {
			if _, ok := index[w]; !ok {
				strong(w)
				if low[w] < low[v] {
					low[v] = low[w]
				}
			} else if onStack[w] && index[w] < low[v] {
				low[v] = index[w]
			}
		}
		if low[v] == index[v] {
			var comp []string
			for {
				w := stack[len(stack)-1]
				stack = stack[:len(stack)-1]
				onStack[w] = false
				comp = append(comp, w)
				if w == v {
					break
				}
			}
			sort.Strings(comp)
			comps = append(comps, comp)
		}
	}
	for _, v := range nodes {
		if _, ok := index[v]; !ok {
			strong(v)
		}
	}
	compOf := map[string]int{}
	for i, c := range comps {
		for _, p := range c {
			compOf[p] = i
		}
	}
	pkgs := make([]*LibraryPackage, len(comps))
	for i, c := range comps {
		name := strings.ReplaceAll(c[0], ".", "-")
		if len(c) > 1 {
			name = "core"
			if len(c) < 8 {
				name = strings.ReplaceAll(c[0], ".", "-") + "-scc"
			}
		}
		pkgs[i] = &LibraryPackage{Name: name, JavaPackages: c}
	}
	// a stub caller's package depends on the helper's
	helperComp := -1
	if stubPkg != "" {
		helperComp = compOf[stubPkg]
	}
	deps := make([]map[string]bool, len(comps))
	ext := make([]map[string]bool, len(comps))
	for i := range comps {
		deps[i], ext[i] = map[string]bool{}, map[string]bool{}
	}
	for _, m := range modules {
		i := compOf[m.Package]
		m.DUB = pkgs[i].Name
		pkgs[i].Modules++
		for _, imp := range m.Imports {
			j := -1
			if imp == stub.module || strings.HasPrefix(imp, l.runtimePrefix()+".") {
				j = helperComp
			} else if q, ok := pkgOf[imp]; ok {
				j = compOf[q]
			}
			if j >= 0 && j != i {
				deps[i][pkgs[j].Name] = true
			}
		}
		for _, imp := range m.External {
			if pkg := l.repoPackage(imp); pkg != "" {
				ext[i][pkg] = true
			}
		}
	}
	for i := range pkgs {
		pkgs[i].Depends = sortedKeys(deps[i])
		pkgs[i].External = sortedKeys(ext[i])
	}
	sort.Slice(pkgs, func(i, j int) bool {
		return pkgs[i].Modules > pkgs[j].Modules || pkgs[i].Modules ==
			pkgs[j].Modules && pkgs[i].Name < pkgs[j].Name
	})
	return pkgs
}

// repoPackage is the flint:* DUB package of the repository that holds a D module ("" for druntime, Phobos or an
// unknown module).
func (l *library) repoPackage(module string) string {
	places := l.calls.index[module]
	if len(places) == 0 {
		return ""
	}
	dir := filepath.Dir(places[0].Root)
	data, err := os.ReadFile(filepath.Join(dir, "dub.sdl"))
	if err != nil {
		return ""
	}
	for _, line := range strings.Split(string(data), "\n") {
		if strings.HasPrefix(line, "name ") {
			return "flint:" + strings.Trim(strings.TrimSpace(strings.TrimPrefix(line, "name ")), `"`)
		}
	}
	return ""
}

// writeDUB writes the tree's root dub.sdl and one per sub-package.
func (l *library) writeDUB(pkgs []*LibraryPackage) error {
	out := l.opts.Out
	var root strings.Builder
	root.WriteString("name \"flint-jdk\"\ndescription \"The OpenJDK library compiled by flint-porter compile-library " +
		"(ADR-038), a parallel tree until cutover\"\nlicense \"GPL-2.0-only WITH Classpath-exception-2.0\"\n" +
		"targetType \"none\"\n")
	for _, pk := range pkgs {
		root.WriteString("subPackage \"packages/" + pk.Name + "\"\n")
	}
	if err := writeLibFile(filepath.Join(out, "dub.sdl"), root.String()); err != nil {
		return err
	}
	for _, pk := range pkgs {
		var b strings.Builder
		b.WriteString("name \"" + pk.Name + "\"\ndescription \"Compiled Java packages: " +
			strings.Join(pk.JavaPackages, ", ") + "\"\nlicense \"GPL-2.0-only WITH Classpath-exception-2.0\"\n" +
			"targetType \"library\"\nsourcePaths \"source\"\nimportPaths \"source\"\n" +
			"dflags \"-preview=dip1000\"\n")
		for _, d := range pk.Depends {
			b.WriteString("dependency \"flint-jdk:" + d + "\" path=\"../..\"\n")
		}
		for _, d := range pk.External {
			b.WriteString("dependency \"" + d + "\" path=\"" + l.root + "\"\n")
		}
		if err := writeLibFile(filepath.Join(out, "packages", pk.Name, "dub.sdl"), b.String()); err != nil {
			return err
		}
	}
	data, err := json.MarshalIndent(pkgs, "", " ")
	if err != nil {
		return err
	}
	return writeLibFile(filepath.Join(out, "packages.json"), string(data)+"\n")
}

// LibraryProbe is one generic type the build instantiates (a D template's members compile only when instantiated):
// over its parameters' bounds where the library declares them, else Object.
type LibraryProbe struct {
	DUB    string   `json:"dub"`
	Import string   `json:"import"` // module : name
	Type   string   `json:"type"`   // the D template instance
	Java   string   `json:"java"`
	Static []string `json:"static,omitempty"` // modules its arguments need (static imports)
}

// writeProbes writes probes.json: every declared generic type's instantiation.
func (l *library) writeProbes(modules []*LibraryModule, units map[string]*ir.Unit) error {
	var probes []LibraryProbe
	for _, m := range modules {
		u := units[m.Module]
		var visit func(t *ir.Node)
		visit = func(t *ir.Node) {
			if t.DKind == "" {
				return
			}
			lt := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
			if lt != nil && len(t.TypeParams) > 0 {
				spelled, imp := l.calls.spelled(lt)
				spelled = headPart(strings.SplitN(imp, "=", 2)[1]) + "." + spelled // probes spell it fully
				name, symbol, _ := strings.Cut(imp, "=")
				var args, imports []string
				info := (&libraryInputs{l: l, cache: map[string]*ir.TypeInfo{}}).Type(lt.id)
				for i := range t.TypeParams {
					arg := "Object"
					if info != nil && i < len(info.Params) && info.Params[i].Bound != "" &&
						!strings.HasSuffix(info.Params[i].Bound, "<>") {
						if b := l.types[info.Params[i].Bound]; b != nil && b.refused == "" && b.lang == "" &&
							len(b.node.TypeParams) == 0 && b.outer == nil {
							arg = b.d
							imports = append(imports, b.module)
						}
					}
					args = append(args, arg)
				}
				if l.boundViolated(t, args) {
					// G9 (CL39): Object breaks a type parameter's Java bound, so the Object instance is no program
					// Java admits; the tree's own instances check the template's text (when it has any)
					l.analysis.note("CL39", lt.id)
					return
				}
				// ADR-038 decision 2: Java's Object is the compiled root class, the instance compiled code makes (a
				// druntime Object argument is an instance no program has: Collection!(Object) declares no toString)
				if root := l.types["java.lang.Object"]; root != nil && l.declaredNode(l.final, root.id) != nil {
					for i, a := range args {
						if a == "Object" {
							args[i] = root.d
							if !hasWord(imports, root.module) {
								imports = append(imports, root.module)
							}
						}
					}
				}
				imports = append(imports, headPart(symbol))
				probes = append(probes, LibraryProbe{DUB: m.DUB, Import: headPart(symbol) + " : " + name,
					Type: spelled + "!(" + strings.Join(args, ", ") + ")", Java: lt.id, Static: imports})
			}
			for _, x := range t.Members {
				if x.K == "Type" {
					visit(x)
				}
			}
		}
		for _, d := range u.Decls {
			if d.K == "Type" {
				visit(d)
			}
		}
	}
	data, err := json.MarshalIndent(probes, "", " ")
	if err != nil {
		return err
	}
	return writeLibFile(filepath.Join(l.opts.Out, "probes.json"), string(data)+"\n")
}

// defaultOfText is the stub helper's default value of a type (CL13's base constructor arguments).
const defaultOfText = "\n/// A type's default value: the arguments a stub constructor passes its base " +
	"constructor (CL13).\n" +
	"T defaultOf(T)() pure nothrow @nogc\n{\n    return T.init;\n}\n"

// runtimeModules are the body passes' helper modules (api/compiler/helpers.json) that throw Java's exceptions: the
// compiled tree has its own (CL52), throwing the compiled exception classes, so a replay's thrown class is the one
// compiled code throws everywhere. The exception-free helpers (primitives, integers) stay flint:java's.
var runtimeModules = map[string]string{"flint.java.internal.division": "division",
	"flint.java.internal.arrays": "arrays", "flint.java.internal.nullcheck": "nullcheck",
	ir.LibraryStringModule: "strings", ir.LibraryCastModule: "casts", "flint.java.internal.arraystore": "arraystore"}

// runtimeImports maps every type's helper imports onto the tree's runtime (CL52) before printing: a default method's
// body imports its own names (withBodyImports, CL14i), from these entries, so `checkSize` in an interface's default
// method threw flint:java's exception, and CL79's `zeroed`, which only the tree's runtime has, didn't resolve.
func (l *library) runtimeImports(u *ir.Unit) {
	for _, d := range u.Decls {
		ir.Visit(d, func(n *ir.Node) bool {
			if n.K == "Type" {
				for i, imp := range n.Imports {
					forced := strings.HasPrefix(imp, "!")
					name, symbol, ok := strings.Cut(strings.TrimPrefix(imp, "!"), "=")
					if !ok {
						continue
					}
					if mapped := l.runtimeSymbol(symbol); mapped != symbol {
						n.Imports[i] = name + "=" + mapped
						if forced {
							n.Imports[i] = "!" + n.Imports[i]
						}
					}
				}
			}
			return true
		})
	}
}

// runtimeSymbol maps a helper's symbol onto the compiled tree's runtime support.
func (l *library) runtimeSymbol(symbol string) string {
	if leaf, ok := runtimeModules[headPart(symbol)]; ok {
		return l.runtimePrefix() + "." + leaf + "." + lastPart(symbol)
	}
	return symbol
}

// runtimeSources are the compiled tree's runtime support modules (CL52): HotSpot's checks the body passes call,
// throwing the compiled exception classes. ok is false when an exception class they need isn't declared.
func (l *library) runtimeSources() (map[string]string, bool) {
	cls := func(id string) (string, string, bool) {
		lt := l.types[id]
		if lt == nil || l.declaredNode(l.final, id) == nil {
			return "", "", false
		}
		return lt.module, lt.dname, true
	}
	head := "// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0\n" +
		"// Generated by flint-porter compile-library (ADR-038, CL52). Do not edit.\n\n"
	out := map[string]string{}
	am, an, ok1 := cls("java.lang.ArithmeticException")
	xm, xn, ok2 := cls("java.lang.ArrayIndexOutOfBoundsException")
	sm, sn, ok3 := cls("java.lang.NegativeArraySizeException")
	nm, nn, ok4 := cls("java.lang.NullPointerException")
	if !(ok1 && ok2 && ok3 && ok4) {
		return nil, false
	}
	p := l.runtimePrefix() + "."
	out[p+"division"] = head + "/// Java's integer division and remainder (B20).\nmodule " + p + "division;\n\n" +
		"import " + am + " : " + an + ";\n\n@safe:\n\n" +
		"/// `a / b` as Java: ArithmeticException for a zero divisor, `int.min / -1 == int.min`.\n" +
		"int idiv(int a, int b) pure\n{\n    if (b == 0)\n        throw divideByZero();\n    return b == -1 ? -a : a / b;\n}\n\n" +
		"/// `a % b` as Java.\nint irem(int a, int b) pure\n{\n    if (b == 0)\n        throw divideByZero();\n" +
		"    return b == -1 ? 0 : a % b;\n}\n\n" +
		"/// `a / b` on long.\nlong ldiv(long a, long b) pure\n{\n    if (b == 0)\n        throw divideByZero();\n" +
		"    return b == -1 ? -a : a / b;\n}\n\n" +
		"/// `a % b` on long.\nlong lrem(long a, long b) pure\n{\n    if (b == 0)\n        throw divideByZero();\n" +
		"    return b == -1 ? 0 : a % b;\n}\n\n" +
		"pragma(inline, false) private Throwable divideByZero() pure\n{\n    return new " + an + "(\"/ by zero\");\n}\n"
	out[p+"arraystore"] = head + arrayStoreText(p)
	out[p+"arrays"] = head + "/// Java's array index and size checks (B31).\nmodule " + p + "arrays;\n\n" +
		"import " + xm + " : " + xn + ";\nimport " + sm + " : " + sn + ";\n\n@safe:\n\n" +
		"/// `index` when it is within `length`, else ArrayIndexOutOfBoundsException with HotSpot's message.\n" +
		"int checkIndex(int index, size_t length) pure\n{\n    if (cast(uint) index >= length)\n" +
		"        throw new " + xn + "(\"Index \" ~ decimal(index) ~ \" out of bounds for length \" ~ " +
		"decimal(cast(int) length));\n    return index;\n}\n\n" +
		arraycopyText(xn) +
		"/// A new float, double or char array zeroed, as Java's starts (D's starts as NaN or U+FFFF; CL79).\n" +
		"T[] zeroed(T)(T[] array) pure nothrow @nogc\n{\n    array[] = 0;\n    return array;\n}\n\n" +
		"/// `size` when it isn't negative, else NegativeArraySizeException.\n" +
		"size_t checkSize(int size) pure\n{\n    if (size < 0)\n        throw new " + sn + "(decimal(size));\n" +
		"    return size;\n}\n\n" +
		"private string decimal(int value) pure nothrow\n{\n    if (value == 0)\n        return \"0\";\n" +
		"    char[12] digits;\n    size_t at = digits.length;\n    long v = value < 0 ? -cast(long) value : value;\n" +
		"    while (v > 0)\n    {\n        digits[--at] = cast(char)('0' + v % 10);\n        v /= 10;\n    }\n" +
		"    if (value < 0)\n        digits[--at] = '-';\n    return digits[at .. $].idup;\n}\n"
	sim, sin, ok5 := cls("java.lang.StringIndexOutOfBoundsException")
	if !ok5 {
		return nil, false
	}
	out[p+"strings"] = head + stringsText(p) + charAtText(sim, sin) + stringBytesText(p)
	out[p+stringMembersModule] = head + stringMembersText(p, sim, sin)
	if iom, ion, ok := cls("java.lang.IndexOutOfBoundsException"); ok {
		out[p+preconditionsModule] = head + preconditionsText(p, [2]string{xm, xn}, [2]string{sim, sin},
			[2]string{iom, ion})
	}
	om, on, ok8 := cls("java.lang.Object")
	if !ok8 {
		return nil, false
	}
	out[p+"names"] = head + namesText(p, l.opts.Prefix+".", om, on)
	cm, cn, ok6 := cls("java.lang.ClassCastException")
	if !ok6 {
		return nil, false
	}
	out[p+"casts"] = head + castsText(p, cm, cn)
	if om, on, ok := cls("java.lang.Object"); ok {
		out[p+"locks"] = head + locksText(p, om, on)
		out[p+"segments"] = head + segmentsText(p, om, on)
	}
	ism, isn, okI := cls("java.lang.IllegalStateException")
	iam, ian, okA := cls("java.lang.IllegalArgumentException")
	if !(okI && okA) {
		return nil, false
	}
	out[p+"throwables"] = head + throwablesText(p) + throwableMembersText([2]string{ism, isn}, [2]string{iam, ian},
		[2]string{nm, nn})
	if em, en, ok := cls("java.lang.Error"); ok {
		xm, xn, ok1 := cls("java.lang.ExceptionInInitializerError")
		dm, dn, ok2 := cls("java.lang.NoClassDefFoundError")
		um, un, ok3 := cls("java.lang.UnsupportedOperationException")
		if ok1 && ok2 && ok3 {
			out[p+"classinit"] = head + classInitText(p, em, en, xm, xn, dm, dn, um, un)
		}
	}
	out[p+"boundary"] = head + l.boundaryText(p, cls)
	out[p+"nullcheck"] = head + "/// R8's one shared cold NullPointerException throw (B22).\nmodule " + p + "nullcheck;\n\n" +
		"import " + nm + " : " + nn + ";\n\n@safe:\n\n" +
		"/// Throws Java's NullPointerException.\npragma(inline, false) noreturn throwNullPointerException() pure\n" +
		"{\n    throw new " + nn + "();\n}\n\n" +
		"/// A binding's write-back before its call (CL71: close0's fd = -1): the field's old value, the new one stored.\n" +
		"T javaExchange(T)(ref T field, T value) pure nothrow @nogc\n{\n    auto old = field;\n    field = value;\n" +
		"    return old;\n}\n\n" +
		"/// A binding's second write-back after its call (CL71: open0's fd.append), skipped when the call throws.\n" +
		"R javaAlso(F, R)(ref F field, F value, R result) pure nothrow @nogc\n{\n    field = value;\n" +
		"    return result;\n}\n\n" +
		"/// Java's `Objects.requireNonNull(obj)` (library.json's intrinsic, C11): obj, or NullPointerException.\n" +
		"T javaRequireNonNull(T)(T obj) pure\n{\n    if (obj is null)\n        throwNullPointerException();\n" +
		"    return obj;\n}\n\n" +
		"/// Java's `Objects.requireNonNull(obj, message)`.\nT javaRequireNonNull(T)(T obj, string message) pure\n{\n" +
		"    if (obj is null)\n        throw new " + nn + "(message);\n    return obj;\n}\n"
	return out, true
}

// arrayStoreText is the runtime arraystore module (CL88): a simple array store whose value has an effect, in Java's
// order. It is apart from `arrays` (which flint:java-throwables holds), so only a caller reads it.
func arrayStoreText(p string) string {
	return "/// Java's simple array store whose value has an effect (CL88).\nmodule " + p +
		"arraystore;\n\nimport " + p + "arrays : checkIndex;\n\n@safe:\n\n" +
		"/// `array[index] = value` in Java's order (JLS 15.26.1): the array, the index and the value are evaluated\n" +
		"/// (a call's arguments, left to right), then the index is checked and the element stored.\n" +
		"void javaStore(T, V)(T[] array, int index, V value)\n{\n" +
		"    array[checkIndex(index, array.length)] = value;\n}\n"
}

// arraycopyText is library.json's System.arraycopy intrinsic in the runtime arrays module: HotSpot's checks in its
// order and messages (typeArrayKlass/objArrayKlass::copy_array), throwing the compiled exception class xn; overlapping
// ranges copy as through a temporary. Typed D arrays: no ArrayStoreException; a null array is empty (R26).
func arraycopyText(xn string) string {
	return "/// Java's `System.arraycopy` over typed arrays (library.json's intrinsic).\n" +
		"void arraycopy(S, T)(scope S[] src, int srcPos, scope T[] dest, int destPos, int length) pure\n" +
		"        if (is(S : T))\n{\n" +
		"    if (srcPos < 0 || destPos < 0 || length < 0)\n    {\n" +
		"        if (srcPos < 0)\n            throw new " + xn + "(\"arraycopy: source index \" ~ decimalLong(srcPos) ~ " +
		"\" out of bounds for \" ~ arrayName!S(src.length));\n" +
		"        if (destPos < 0)\n            throw new " + xn + "(\"arraycopy: destination index \" ~ " +
		"decimalLong(destPos) ~ \" out of bounds for \" ~ arrayName!T(dest.length));\n" +
		"        throw new " + xn + "(\"arraycopy: length \" ~ decimalLong(length) ~ \" is negative\");\n    }\n" +
		"    const lastSource = cast(ulong) length + cast(uint) srcPos;\n" +
		"    const lastDestination = cast(ulong) length + cast(uint) destPos;\n" +
		"    if (lastSource > src.length)\n        throw new " + xn + "(\"arraycopy: last source index \" ~ " +
		"decimalLong(lastSource) ~ \" out of bounds for \" ~ arrayName!S(src.length));\n" +
		"    if (lastDestination > dest.length)\n        throw new " + xn + "(\"arraycopy: last destination index \" ~ " +
		"decimalLong(lastDestination) ~ \" out of bounds for \" ~ arrayName!T(dest.length));\n" +
		"    if (length == 0)\n        return;\n" +
		"    auto from = src[srcPos .. srcPos + length];\n    auto to = dest[destPos .. destPos + length];\n" +
		"    if (cast(const(void)*) &to[0] > cast(const(void)*) &from[0])\n" +
		"        foreach_reverse (i; 0 .. length)\n            to[i] = from[i];\n" +
		"    else\n        foreach (i; 0 .. length)\n            to[i] = from[i];\n}\n\n" +
		"// The Java type name HotSpot prints for an array of T: \"int[3]\", or \"object array[3]\" for references.\n" +
		"private string arrayName(T)(size_t length) pure nothrow\n{\n" +
		"    static if (is(T == bool))\n        enum name = \"boolean[\";\n" +
		"    else static if (is(T == byte))\n        enum name = \"byte[\";\n" +
		"    else static if (is(T == wchar))\n        enum name = \"char[\";\n" +
		"    else static if (is(T == short))\n        enum name = \"short[\";\n" +
		"    else static if (is(T == int))\n        enum name = \"int[\";\n" +
		"    else static if (is(T == long))\n        enum name = \"long[\";\n" +
		"    else static if (is(T == float))\n        enum name = \"float[\";\n" +
		"    else static if (is(T == double))\n        enum name = \"double[\";\n" +
		"    else\n        enum name = \"object array[\";\n" +
		"    return name ~ decimalLong(length) ~ \"]\";\n}\n\n" +
		"private string decimalLong(long value) pure nothrow\n{\n    char[20] digits;\n    size_t at = digits.length;\n" +
		"    ulong magnitude = value < 0 ? -cast(ulong) value : value;\n    do\n    {\n" +
		"        digits[--at] = cast(char)('0' + magnitude % 10);\n        magnitude /= 10;\n    }\n" +
		"    while (magnitude != 0);\n    return (value < 0 ? \"-\" : \"\") ~ digits[at .. $].idup;\n}\n\n"
}

// stringsText is the runtime strings module: JLS 5.1.11's string conversion of each primitive (String.valueOf).
func stringsText(p string) string {
	return "/// Java's string conversion of a primitive (JLS 5.1.11, String.valueOf), for string concatenation.\n" +
		"module " + p + "strings;\n\n@safe:\n\n" +
		"/// \"true\" or \"false\".\nstring javaString(bool value) pure nothrow\n{\n" +
		"    return value ? \"true\" : \"false\";\n}\n\n" +
		"/// Byte.toString (an exact match: D would take a byte for a char).\nstring javaString(byte value) pure nothrow\n{\n" +
		"    return javaString(cast(long) value);\n}\n\n" +
		"/// Short.toString.\nstring javaString(short value) pure nothrow\n{\n    return javaString(cast(long) value);\n}\n\n" +
		"/// Integer.toString: decimal, a leading - for a negative value.\nstring javaString(int value) pure nothrow\n{\n" +
		"    return javaString(cast(long) value);\n}\n\n" +
		"/// Long.toString.\nstring javaString(long value) pure nothrow\n{\n    char[20] digits;\n" +
		"    size_t at = digits.length;\n    ulong magnitude = value < 0 ? -cast(ulong) value : value;\n    do\n    {\n" +
		"        digits[--at] = cast(char)('0' + magnitude % 10);\n        magnitude /= 10;\n    }\n" +
		"    while (magnitude != 0);\n    return (value < 0 ? \"-\" : \"\") ~ digits[at .. $].idup;\n}\n\n" +
		"/// A char as its UTF-8; a lone surrogate is U+FFFD (R14).\nstring javaString(wchar value) pure nothrow\n{\n" +
		"    uint c = value;\n    if (c >= 0xD800 && c <= 0xDFFF)\n        c = 0xFFFD;\n" +
		"    if (c < 0x80)\n        return [cast(immutable char) c];\n" +
		"    if (c < 0x800)\n        return [cast(immutable char)(0xC0 | c >> 6), cast(immutable char)(0x80 | c & 0x3F)];\n" +
		"    return [cast(immutable char)(0xE0 | c >> 12), cast(immutable char)(0x80 | c >> 6 & 0x3F),\n" +
		"        cast(immutable char)(0x80 | c & 0x3F)];\n}\n\n" +
		"/// Float.toString: the shortest decimal that rounds back (flint:serde's, checked against OpenJDK 21). A\n" +
		"/// template importing flint:serde lazily (C13): only a module that converts a float or double reads it, so\n" +
		"/// the runtime's closure (the compiled throwables') has no flint:serde and none of its native lflags.\n" +
		"string javaFloatingString(F)(F value) pure nothrow\n        if (is(F == float) || is(F == double))\n{\n" +
		"    static if (is(F == float))\n        return imported!\"flint.serde.java_number\".javaFloatString(value);\n" +
		"    else\n        return imported!\"flint.serde.java_number\".javaDoubleString(value);\n}\n"
}

// throwablesText is the runtime throwables module: Java's Throwable.toString of a D throwable (its Java class name
// from the compiled tree's D name), for R8's Throwable(cause) message.
func throwablesText(p string) string {
	return "/// Java's Throwable text for the compiled tree's throwables (R8).\nmodule " + p + "throwables;\n\n" +
		"import " + p + "names : JavaNamed, javaNameOf;\n\n@safe:\n\n" +
		"/// NullPointerException.getExtendedNPEMessage: HotSpot's helpful message exists only for an NPE the VM\n" +
		"/// throws; a compiled NPE is created by code, which has none.\n" +
		"string extendedNPEMessage() pure nothrow @nogc\n{\n    return null;\n}\n\n" +
		"/// Java's Throwable(cause) message: the cause's toString, or null for none.\n" +
		"string causeMessage(Throwable cause) pure nothrow\n{\n" +
		"    return cause is null ? null : javaThrowableString(cause);\n}\n\n" +
		"/// Java's Throwable.toString: the class name, then \": \" and the message when there is one.\n" +
		"string javaThrowableString(Throwable t) pure nothrow\n{\n" +
		"    const name = javaNameOf(t);\n" +
		"    return t.msg is null ? name : name ~ \": \" ~ t.msg;\n}\n"
}

// charAtText is the runtime strings module's String.charAt (R14): the UTF-16 unit at a Java index of a UTF-8 string,
// StringIndexOutOfBoundsException with Java 21's message past either end.
func charAtText(module, name string) string {
	return "\nimport " + module + " : " + name + ";\n\n" +
		"/// Java's `s.charAt(index)`: the UTF-16 code unit at a Java index (R14), a supplementary character's two\n" +
		"/// surrogates in turn; a null String is empty (R26).\n" +
		"wchar javaCharAt(string s, int index) pure\n{\n    int unit;\n    size_t i;\n" +
		"    while (i < s.length)\n    {\n        uint c = s[i];\n        size_t n = 1;\n" +
		"        if (c >= 0xF0)\n            n = 4;\n        else if (c >= 0xE0)\n            n = 3;\n" +
		"        else if (c >= 0xC0)\n            n = 2;\n        if (n > 1)\n        {\n" +
		"            c &= 0x7F >> n;\n            foreach (k; 1 .. n)\n" +
		"                c = c << 6 | (i + k < s.length ? s[i + k] & 0x3F : 0);\n        }\n" +
		"        if (c >= 0x10000)\n        {\n            if (unit == index)\n" +
		"                return cast(wchar)(0xD800 + ((c - 0x10000) >> 10));\n" +
		"            if (unit + 1 == index)\n                return cast(wchar)(0xDC00 + ((c - 0x10000) & 0x3FF));\n" +
		"            unit += 2;\n        }\n        else\n        {\n            if (unit == index)\n" +
		"                return cast(wchar) c;\n            unit++;\n        }\n        i += n;\n    }\n" +
		"    throw new " + name + "(\"Index \" ~ javaString(index) ~ \" out of bounds for length \" ~ javaString(unit));\n}\n"
}

// boundaryText is the runtime boundary module (M2): an engine call that throws, run so that the engine's exception
// reaches compiled code as the compiled class of the same Java name (flint:java's hand-written classes, named
// flint.<java name>), with its message; a compiled exception, or one of no compiled class, passes as it is. The
// classes are the binding rows' throws that the tree declares.
func (l *library) boundaryText(p string, cls func(string) (string, string, bool)) string {
	names := map[string]bool{}
	for _, b := range l.u.Bindings {
		for _, raw := range b.Throws {
			var t struct {
				Java string `json:"java"`
			}
			if json.Unmarshal(raw, &t) == nil && t.Java != "" {
				names[t.Java] = true
			}
		}
	}
	var imports, cases []string
	for _, java := range sortedKeys(names) {
		module, name, ok := cls(java)
		if !ok {
			continue
		}
		alias := "X" + strconv.Itoa(len(cases))
		imports = append(imports, "import "+module+" : "+alias+" = "+name+";")
		cases = append(cases, "    case \""+java+"\":\n        static if (__traits(compiles, new "+alias+"(e.msg)))\n"+
			"            return new "+alias+"(e.msg);\n        else\n            return e;")
	}
	imports = append(imports, "import "+p+"throwables : JavaThrowable;")
	return "/// The engine-to-compiled exception boundary (M2).\nmodule " + p + "boundary;\n\n" +
		strings.Join(imports, "\n") + "\n\n@safe:\n\n" +
		"/// Calls an engine function; its exception reaches the caller as the compiled class of its Java name.\n" +
		"auto javaBoundary(alias call, Args...)(auto ref Args args)\n{\n" +
		"    try\n        return call(args);\n    catch (Exception e)\n        throw compiled(e);\n}\n\n" +
		"private Exception compiled(Exception e) pure nothrow\n{\n" +
		"    if (cast(JavaThrowable) e !is null)\n        return e; // a compiled throwable (its name may be a hand one, C7)\n" +
		"    const d = typeid(e).name;\n" +
		"    switch (handJavaName(d))\n    {\n" + strings.Join(cases, "\n") + "\n    default:\n        return e;\n    }\n}\n\n" +
		"// flint:java's class flint.java.lang.illegalmonitorstateexception.IllegalMonitorStateException is\n" +
		"// java.lang.IllegalMonitorStateException: the prefix and the type's module segment dropped.\n" +
		"private string handJavaName(string d) pure nothrow\n{\n    enum prefix = \"flint.\";\n" +
		"    if (d.length <= prefix.length || d[0 .. prefix.length] != prefix)\n        return d;\n" +
		"    string[] parts;\n    size_t from = prefix.length;\n    foreach (i; prefix.length .. d.length + 1)\n" +
		"    {\n        if (i == d.length || d[i] == '.')\n        {\n            parts ~= d[from .. i];\n" +
		"            from = i + 1;\n        }\n    }\n    string name;\n    foreach (i, part; parts)\n    {\n" +
		"        if (i + 1 < parts.length && lower(parts[i + 1]) == trim(part))\n            continue;\n" +
		"        name ~= (name.length ? \".\" : \"\") ~ (i + 1 < parts.length ? trim(part) : part);\n    }\n" +
		"    return name;\n}\n\nprivate string trim(string s) pure nothrow @nogc\n{\n" +
		"    return s.length && s[$ - 1] == '_' ? s[0 .. $ - 1] : s;\n}\n\n" +
		"private string lower(string s) pure nothrow\n{\n    char[] out_ = s.dup;\n    foreach (ref c; out_)\n" +
		"        if (c >= 'A' && c <= 'Z')\n            c += 'a' - 'A';\n    return out_.idup;\n}\n"
}

// rootAttrs are JavaThrowable's attributes for one of Java's Throwable members (CL81): library.json's intrinsic row for
// it (getMessage and getLocalizedMessage pure nothrow, getCause pure nothrow @nogc: the hand port's, less const). Every
// override in the corpus is checked against them (throwableOverrides).
func rootAttrs(member string) []string {
	if row := tables.Intrinsic("java.lang.Throwable#" + member + "()"); row != nil {
		return row.Attrs
	}
	return nil
}

// throwableMembersText is C2's runtime: Java's Throwable members on any throwable. The compiled classes over
// druntime's extend JavaThrowable (CL81: ordinary virtual members, no interface every class carries a vtable for); its
// fields are Java's cause and suppressed list, apart from D's next (druntime's collateral chain, cutover-2 item 3). A
// druntime throwable has no Java cause or suppressed list and answers its msg. ise, iae and npe are the compiled
// exceptions' module and name.
func throwableMembersText(ise, iae, npe [2]string) string {
	msg := strings.TrimRight(" "+strings.Join(rootAttrs("getMessage"), " "), " ")
	cause := strings.TrimRight(" "+strings.Join(rootAttrs("getCause"), " "), " ")
	return "\nimport " + ise[0] + " : " + ise[1] + ";\nimport " + iae[0] + " : " + iae[1] + ";\nimport " + npe[0] +
		" : " + npe[1] + ";\n\n" +
		"/// Java's Throwable members on the compiled throwables (C2, CL81): the root every compiled class over\n" +
		"/// druntime's extends, its members ordinary virtuals.\nclass JavaThrowable : JavaNamed\n{\n" +
		"    this(string msg, string file = __FILE__, size_t line = __LINE__, Throwable next = null) pure nothrow @nogc\n" +
		"    {\n        super(msg, file, line, next);\n    }\n\n" +
		"    this(string msg, Throwable next, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc\n" +
		"    {\n        super(msg, next, file, line);\n    }\n\n" +
		"    // Java's cause: null while none was given (initCause may set it), this for a null one\n" +
		"    private Throwable cause_;\n" +
		"    // Java's suppressed list: null while empty and enabled\n    private SuppressedList suppressed_;\n\n" +
		"    /// Java's `getMessage()`: the detail message.\n    string getMessage()" + msg + "\n    {\n" +
		"        return (cast(Throwable) this).msg;\n    }\n\n" +
		"    /// Java's `getLocalizedMessage()`.\n    string getLocalizedMessage()" + msg + "\n    {\n" +
		"        return getMessage();\n    }\n\n" +
		"    /// Java's `getCause()`.\n    Throwable getCause()" + cause + "\n    {\n" +
		"        return cause_ is this ? null : cause_;\n    }\n\n" +
		"    /// Java's `initCause(cause)`.\n    Throwable initCause(Throwable cause)\n    {\n" +
		"        if (cause_ !is null)\n            throw new " + ise[1] + "(\"Can't overwrite cause with \" ~ (cause is null\n" +
		"                    ? \"a null\" : javaToString(cause)), this);\n" +
		"        if (cause is this)\n            throw new " + iae[1] + "(\"Self-causation not permitted\", this);\n" +
		"        cause_ = cause is null ? this : cause;\n        return this;\n    }\n\n" +
		"    /// Java's `addSuppressed(exception)`.\n    final void addSuppressed(Throwable exception)\n    {\n" +
		"        if (exception is this)\n            throw new " + iae[1] + "(\"Self-suppression not permitted\", exception);\n" +
		"        if (exception is null)\n            throw new " + npe[1] + "(\"Cannot suppress a null exception.\");\n" +
		"        if (suppressed_ is null)\n            suppressed_ = new SuppressedList;\n" +
		"        if (!suppressed_.disabled)\n            suppressed_.list ~= exception;\n    }\n\n" +
		"    /// Java's `getSuppressed()`.\n    final Throwable[] getSuppressed()\n    {\n" +
		"        return suppressed_ is null ? null : suppressed_.list.dup;\n    }\n\n" +
		"    /// Java's `toString()`: the class's Java name, then \": \" and the localized message when there is one.\n" +
		"    override string toString()\n    {\n        auto message = getLocalizedMessage();\n" +
		"        auto name = javaNameOf(this);\n        return message is null ? name : name ~ \": \" ~ message;\n    }\n\n" +
		"    /// R8: a druntime super(..., cause) left the cause in D's next; the constructor moves it here.\n" +
		"    protected final void takeCause_() pure nothrow @nogc\n    {\n        auto cause = (cast(Throwable) this).next;\n" +
		"        cause_ = cause is null ? this : cause;\n        (cast(Throwable) this).next = null;\n    }\n\n" +
		"    /// Throwable's four-argument constructor: suppression off, or no stack trace (C10).\n" +
		"    protected final void setSuppression_(bool enableSuppression, bool writableStackTrace) pure nothrow\n    {\n" +
		"        if (!enableSuppression)\n        {\n            suppressed_ = new SuppressedList;\n" +
		"            suppressed_.disabled = true;\n        }\n" +
		"        if (!writableStackTrace)\n            (cast(Throwable) this).info = javaNoTrace();\n    }\n}\n\n" +
		"/// CL81: an exception escaping an override of getMessage, getLocalizedMessage or getCause, which the root\n" +
		"/// declares nothrow: a D Error carrying Java's exception (its message the exception's).\n" +
		"final class JavaNothrowEscape : Error\n{\n    /// The exception Java's member threw.\n    Throwable thrown;\n\n" +
		"    this(Throwable thrown) pure nothrow @nogc\n    {\n        super(thrown.msg);\n        this.thrown = thrown;\n    }\n}\n\n" +
		"/// The JavaNothrowEscape a bridged override throws (CL81).\nError javaNothrowEscape(Throwable thrown) pure nothrow\n{\n" +
		"    return new JavaNothrowEscape(thrown);\n}\n\n" +
		"/// The name the compiled throwables' members had before CL81 (hand code casts to it).\n" +
		"alias ThrowableMembers = JavaThrowable;\n\n" +
		"// a throwable's suppressed list, made by its first addSuppressed (or by suppression turned off)\n" +
		"private final class SuppressedList\n{\n    Throwable[] list;\n    bool disabled;\n}\n\n" +
		"/// A trace that records nothing (C10): set before a throw, druntime captures no stack trace.\n" +
		"private final class NoTrace : Throwable.TraceInfo\n{\n" +
		"    override int opApply(scope int delegate(ref const(char[])) dg) const\n    {\n        return 0;\n    }\n\n" +
		"    override int opApply(scope int delegate(ref size_t, ref const(char[])) dg) const\n    {\n" +
		"        return 0;\n    }\n\n    override string toString() const\n    {\n        return \"\";\n    }\n}\n\n" +
		"/// Java's writableStackTrace = false: the marker a constructor sets as its throwable's info.\n" +
		"Throwable.TraceInfo javaNoTrace() pure nothrow\n{\n    return new NoTrace;\n}\n\n" +
		"/// Java's `t.getMessage()`.\nstring javaGetMessage(Throwable t)" + msg + "\n{\n" +
		"    if (auto j = cast(JavaThrowable) t)\n        return j.getMessage();\n    return t.msg;\n}\n\n" +
		"/// Java's `t.getLocalizedMessage()`.\nstring javaGetLocalizedMessage(Throwable t)" + msg + "\n{\n" +
		"    if (auto j = cast(JavaThrowable) t)\n        return j.getLocalizedMessage();\n    return t.msg;\n}\n\n" +
		"/// Java's `t.getCause()` (a druntime throwable has none: its next is druntime's collateral chain).\n" +
		"Throwable javaGetCause(Throwable t)" + cause + "\n{\n" +
		"    if (auto j = cast(JavaThrowable) t)\n        return j.getCause();\n    return null;\n}\n\n" +
		"/// Java's `t.initCause(cause)`.\nThrowable javaInitCause(Throwable t, Throwable cause)\n{\n" +
		"    if (auto j = cast(JavaThrowable) t)\n        return j.initCause(cause);\n    return t;\n}\n\n" +
		"/// Java's `t.addSuppressed(exception)`.\nvoid javaAddSuppressed(Throwable t, Throwable exception)\n{\n" +
		"    if (auto j = cast(JavaThrowable) t)\n        j.addSuppressed(exception);\n}\n\n" +
		"/// Java's `t.getSuppressed()`.\nThrowable[] javaGetSuppressed(Throwable t)\n{\n" +
		"    if (auto j = cast(JavaThrowable) t)\n        return j.getSuppressed();\n    return null;\n}\n\n" +
		"/// Java's `t.toString()`: the compiled class's own (Java's form), else the Java name and the message.\n" +
		"string javaToString(Throwable t)\n{\n    if (auto j = cast(JavaThrowable) t)\n        return j.toString();\n" +
		"    const name = javaNameOf(t);\n" +
		"    return t.msg is null ? name : name ~ \": \" ~ t.msg;\n}\n"
}

// namesText is the runtime names module, which imports nothing (C1: the root class Object_ uses it): Java's class
// name of a compiled class (getClass().getName()) and Integer.toHexString, for Object.toString.
func namesText(p, treePrefix, objectModule, object string) string {
	return "/// Java's class names and hexadecimal text, for the root class (C1: no module-level import).\nmodule " + p +
		"names;\n\n@safe:\n\n" +
		"/// A compiled throwable over druntime's (CL81: a class, JavaThrowable's base, no interface): its Java name.\n" +
		"class JavaNamed : Exception\n{\n" +
		"    this(string msg, string file = __FILE__, size_t line = __LINE__, Throwable next = null) pure nothrow @nogc\n" +
		"    {\n        super(msg, file, line, next);\n    }\n\n" +
		"    this(string msg, Throwable next, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc\n" +
		"    {\n        super(msg, next, file, line);\n    }\n\n" +
		"    /// Java's getClass().getName(): the binary name javac gave the class (CL70), null for an object\n" +
		"    /// of a subclass that doesn't declare its own (C14).\n" +
		"    string javaClassName_() pure nothrow @nogc\n    {\n        return null;\n    }\n}\n\n" +
		"/// Java's `o.getClass().getName()`: a compiled class's binary name, else one derived from its D name.\n" +
		"string javaNameOf(Object o) pure nothrow\n{\n    import " + objectModule + " : " + object + ";\n\n" +
		"    string name;\n" +
		"    if (auto j = cast(" + object + ") o)\n        name = j.javaClassName_();\n" +
		"    else if (auto j = cast(JavaNamed) o)\n        name = j.javaClassName_();\n" +
		"    if (name !is null)\n        return name;\n" +
		"    // null: a class that doesn't declare its own (C14), such as a hand-written subclass of a compiled one\n" +
		"    return javaClassName(typeid(o).name);\n}\n\n" +
		"/// Java's Integer.toHexString: the unsigned value in lower-case hexadecimal.\n" +
		"string javaHex(int value) pure nothrow\n{\n    char[8] digits;\n    size_t at = digits.length;\n" +
		"    uint v = value;\n    do\n    {\n        digits[--at] = \"0123456789abcdef\"[v & 15];\n        v >>= 4;\n    }\n" +
		"    while (v != 0);\n    return digits[at .. $].idup;\n}\n\n" +
		"/// A class's Java name from its fully qualified D name (Q14, CL90), for one the tree doesn't name (a hand-written or\n" +
		"/// druntime class), the one derivation Spring-facing code uses too (flint.java.lang's javaClassNameFor):\n" +
		"/// - D's roots are java.lang's: object.Throwable, Exception, Error and Object;\n" +
		"/// - under the tree's prefix (" + treePrefix + ") the rest is the JDK's package; under flint., the root is the\n" +
		"///   upstream's by R1 (javaUpstreamRoot: flint.web is org.springframework.web, flint.jackson\n" +
		"///   com.fasterxml.jackson, flint.java java), and Flint's own runtime keeps its D name;\n" +
		"/// - the module that holds one type is dropped, a nested class follows its outer class after `$`, and a\n" +
		"///   keyword's `_` goes (" + treePrefix + "java.io.ioexception.IOException is java.io.IOException).\n" +
		"string javaClassName(string d) pure nothrow\n{\n" +
		"    enum root = \"object.\";\n" +
		"    if (d.length > root.length && d[0 .. root.length] == root)\n    {\n" +
		"        const rest = d[root.length .. $];\n" +
		"        if (rest == \"Throwable\" || rest == \"Exception\" || rest == \"Error\" || rest == \"Object\")\n" +
		"            return \"java.lang.\" ~ rest;\n        return d;\n    }\n" +
		"    // the tree's parallel prefix, or flint. (a cut-over compiled class, C7, or a hand one)\n" +
		"    string prefix = \"" + treePrefix + "\";\n    bool tree = true;\n" +
		"    if (d.length <= prefix.length || d[0 .. prefix.length] != prefix)\n    {\n" +
		"        prefix = \"flint.\";\n        tree = false;\n    }\n" +
		"    if (d.length <= prefix.length || d[0 .. prefix.length] != prefix)\n        return d;\n" +
		"    size_t at = prefix.length, end = segmentEnd(d, at);\n" +
		"    string name = tree ? d[at .. end] : javaUpstreamRoot(d[at .. end]);\n" +
		"    if (name is null)\n        return d; // Flint's own runtime: no Java counterpart\n" +
		"    bool inClass;\n    while (end < d.length)\n    {\n" +
		"        at = end + 1;\n        end = segmentEnd(d, at);\n        const part = trimKeyword(d[at .. end]);\n" +
		"        if (!inClass && end < d.length && sameLower(trimKeyword(d[end + 1 .. segmentEnd(d, end + 1)]), part))\n" +
		"            continue; // the module that holds one type: Java has no such package\n" +
		"        name ~= inClass ? '$' : '.';\n        name ~= part;\n" +
		"        inClass = inClass || part.length && part[0] >= 'A' && part[0] <= 'Z';\n    }\n" +
		"    return name;\n}\n\n" + upstreamRootText() +
		"private size_t segmentEnd(string d, size_t at) pure nothrow @nogc\n{\n" +
		"    while (at < d.length && d[at] != '.')\n        at++;\n    return at;\n}\n\n" +
		"private string trimKeyword(string s) pure nothrow @nogc\n{\n" +
		"    return s.length && s[$ - 1] == '_' ? s[0 .. $ - 1] : s;\n}\n\n" +
		"// Whether a module segment is a type's name lowered (javac's leaf module of one type, jdk-port rule 1).\n" +
		"private bool sameLower(string type, string segment) pure nothrow @nogc\n{\n" +
		"    if (type.length != segment.length)\n        return false;\n" +
		"    foreach (i, c; type)\n    {\n" +
		"        const s = segment[i];\n        if (s >= 'A' && s <= 'Z' || (c >= 'A' && c <= 'Z' ? c + ('a' - 'A') : c) != s)\n" +
		"            return false;\n    }\n    return true;\n}\n"
}

// upstreamRootText is names.d's javaUpstreamRoot (Q14, CL90): library.json's javaRoots, the one table of R1's roots
// (flint.java.lang's javaClassNameFor forwards to javaClassName), as static data a loop reads.
func upstreamRootText() string {
	roots := tables.T().Library.JavaRoots
	keys := make([]string, 0, len(roots.Roots))
	for k := range roots.Roots {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	var rows []string
	for _, k := range keys {
		v := "" // Flint's own runtime: no Java name
		if r := roots.Roots[k]; r != nil {
			v = *r
		}
		rows = append(rows, k+"="+v+";")
	}
	return "// R1's roots (library.json javaRoots), `root=upstream;` each: an empty upstream is Flint's own runtime. One\n" +
		"// literal, scanned, is a fraction of a slice table's static data.\nprivate enum javaRoots_ = \"" +
		strings.Join(rows, "") + "\";\n\n" +
		"/// The upstream Java package root of a D root under `flint.` (R1; library.json's javaRoots), null for Flint's\n" +
		"/// own runtime; any other root is Spring's.\nstring javaUpstreamRoot(string root) pure nothrow\n{\n" +
		"    string table = javaRoots_;\n    while (table.length)\n    {\n" +
		"        size_t eq, semi;\n        while (table[eq] != '=')\n            eq++;\n" +
		"        for (semi = eq; table[semi] != ';'; semi++)\n        {\n        }\n" +
		"        if (table[0 .. eq] == root)\n            return semi == eq + 1 ? null : table[eq + 1 .. semi];\n" +
		"        table = table[semi + 1 .. $];\n    }\n" +
		"    return \"" + roots.Default + "\" ~ root;\n}\n\n"
}

// castsText is the runtime casts module: Java's checked reference downcast (B25), D's dynamic cast that throws the
// compiled ClassCastException with HotSpot's message where D's yields null. The value goes through Object first, so
// a cast between an interface and a class D sees as unrelated is the same dynamic cast. An upcast (CL97's erased field
// read where the instance is the erasure itself) is the value, with no check and nothing thrown.
func castsText(p, module, name string) string {
	return "/// Java's reference casts (B25).\nmodule " + p + "casts;\n\nimport " + module + " : " + name + ";\n" +
		"import " + p + "names : javaNameOf;\n\n@safe:\n\n" +
		"/// Java's `(T) value`: the value as a T, null for null, ClassCastException for an object of another class.\n" +
		"T javaCast(T, S)(S value, string target) pure\n{\n" +
		"    static if (is(S : T))\n        return value; // an upcast: an erased field read as its erasure (CL97)\n" +
		"    else\n    {\n        if (value is null)\n            return null;\n" +
		"        auto object = cast(Object) value;\n        auto result = cast(T) object;\n        if (result is null)\n" +
		"            throw new " + name + "(\"class \" ~ javaNameOf(object) ~ " +
		"\" cannot be cast to class \" ~ target ~ \" (\" ~ javaNameOf(object) ~ " +
		"\" and \" ~ target ~ \" are in module java.base of loader 'bootstrap')\");\n        return result;\n    }\n}\n"
}

// locksText is M3's runtime locks module: jdk.internal.misc.InternalLock as the JDK runs it with
// -Djdk.io.useMonitors=true (stub-engines decision 3). No lock is ever made: newLockOrNull() is null and
// newLockOr(o) is o, so the streams and readers take synchronized on the monitor engine (B27), and an InternalLock
// member reached through the null field throws Java's NullPointerException.
func locksText(p, objectModule, object string) string {
	npe := "{\n    import " + p + "nullcheck : throwNullPointerException;\n\n    return throwNullPointerException();\n}\n"
	return "/// jdk.internal.misc.InternalLock under -Djdk.io.useMonitors=true (M3).\nmodule " + p + "locks;\n\n" +
		"import " + objectModule + " : " + object + ";\n\n@safe:\n\n" +
		"/// Never made: a lock field holds null, and an `instanceof InternalLock` test is false.\n" +
		"final class InternalLock : " + object + "\n{\n    private this() pure nothrow @nogc\n    {\n    }\n}\n\n" +
		"/// `InternalLock.newLockOrNull()`: no lock, so the caller synchronizes on its monitor.\n" +
		"InternalLock newLockOrNull() pure nothrow @nogc\n{\n    return null;\n}\n\n" +
		"/// `InternalLock.newLockOr(obj)`: obj itself, which the caller locks with synchronized.\n" +
		"T newLockOr(T)(T obj) pure nothrow @nogc\n{\n    return obj;\n}\n\n" +
		"/// `lock.lock()` on the null field.\nvoid internalLockLock(InternalLock) pure\n" + npe + "\n" +
		"/// `lock.unlock()` on the null field.\nvoid internalLockUnlock(InternalLock) pure\n" + npe + "\n" +
		"/// `lock.tryLock()` on the null field.\nbool internalLockTryLock(InternalLock) pure\n" + npe + "\n" +
		"/// `lock.isHeldByCurrentThread()` on the null field.\nbool internalLockHeld(InternalLock) pure\n" + npe
}

// segmentsText is CL101's runtime segments module: java.lang.foreign.MemorySegment as the compiled library's buffers
// see it. Only java.lang.foreign's MemorySegment.asByteBuffer() gives a buffer a segment, and the library doesn't hold
// java.lang.foreign, so none is ever made: a buffer's segment is null, as a Java heap buffer's is.
func segmentsText(p, objectModule, object string) string {
	return "/// java.lang.foreign.MemorySegment as the compiled buffers see it (CL101).\nmodule " + p + "segments;\n\n" +
		"import " + objectModule + " : " + object + ";\n\n@safe:\n\n" +
		"/// Never made: a buffer's segment holds null, as a Java heap buffer's does.\n" +
		"final class MemorySegment : " + object + "\n{\n    private this() pure nothrow @nogc\n    {\n    }\n}\n"
}

// stringBytesText is the runtime strings module's String internals that AbstractStringBuilder calls (oracle round 4:
// StringBuilder.append(String) stopped at them): coder() and getBytes(byte[], int, byte) over Java's view of a UTF-8
// string, its UTF-16 units (R14), LATIN1 when every unit fits a byte (COMPACT_STRINGS, library.json's constant).
// UTF-16 bytes are in the host's order, as StringUTF16's HI_BYTE_SHIFT gives them.
func stringBytesText(p string) string {
	return "\n/// Java's view of a string: its UTF-16 code units (R14).\nprivate wchar[] javaUnits(string s) pure nothrow\n{\n" +
		"    wchar[] units;\n    size_t i;\n    while (i < s.length)\n    {\n        uint c = s[i];\n        size_t n = 1;\n" +
		"        if (c >= 0xF0)\n            n = 4;\n        else if (c >= 0xE0)\n            n = 3;\n" +
		"        else if (c >= 0xC0)\n            n = 2;\n        if (n > 1)\n        {\n            c &= 0x7F >> n;\n" +
		"            foreach (k; 1 .. n)\n                c = c << 6 | (i + k < s.length ? s[i + k] & 0x3F : 0);\n        }\n" +
		"        if (c >= 0x10000)\n            units ~= [cast(wchar)(0xD800 + ((c - 0x10000) >> 10)),\n" +
		"                cast(wchar)(0xDC00 + ((c - 0x10000) & 0x3FF))];\n        else\n            units ~= cast(wchar) c;\n" +
		"        i += n;\n    }\n    return units;\n}\n\n" +
		"/// Java's `s.coder()`: 0 (LATIN1) when every UTF-16 unit fits a byte, else 1 (UTF16).\n" +
		"byte javaCoder(string s) pure nothrow\n{\n    foreach (u; javaUnits(s))\n        if (u > 0xFF)\n" +
		"            return 1;\n    return 0;\n}\n\n" +
		"/// Java's `s.getBytes(dst, dstBegin, coder)`: the string's value array copied in (System.arraycopy's checks), or\n" +
		"/// a LATIN1 string inflated into a UTF16 destination (StringLatin1.inflate's index checks).\n" +
		"void javaGetBytes(string s, byte[] dst, int dstBegin, byte coder) pure\n{\n" +
		"    import " + p + "arrays : arraycopy, checkIndex;\n\n" +
		"    auto units = javaUnits(s);\n    const own = javaCoder(s);\n" +
		"    if (own == coder)\n    {\n        auto value = new byte[units.length << own];\n" +
		"        foreach (k, u; units)\n        {\n            if (own == 0)\n                value[k] = cast(byte) u;\n" +
		"            else\n                putUnit(value, k << 1, u);\n        }\n" +
		"        arraycopy(value, 0, dst, dstBegin << coder, cast(int) value.length);\n        return;\n    }\n" +
		"    foreach (k, u; units)\n    {\n        const at = (dstBegin + cast(int) k) << 1;\n" +
		"        checkIndex(at, dst.length);\n        checkIndex(at + 1, dst.length);\n        putUnit(dst, at, u);\n    }\n}\n\n" +
		"private void putUnit(byte[] value, size_t at, wchar u) pure nothrow @nogc\n{\n    version (BigEndian)\n    {\n" +
		"        value[at] = cast(byte)(u >> 8);\n        value[at + 1] = cast(byte) u;\n    }\n    else\n    {\n" +
		"        value[at] = cast(byte) u;\n        value[at + 1] = cast(byte)(u >> 8);\n    }\n}\n"
}
