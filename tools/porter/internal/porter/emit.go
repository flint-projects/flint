// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"

	"flint/tools/porter/internal/py"

	"flint/tools/porter/internal/tables"
)

// Emit mode (skeletons.py --emit): the D modules for a batch of Java packages or types, generated together.

// Generator is the porter output version every skeleton region and row carries.
const Generator = "port-skeleton/1"

// GPLCE is OpenJDK's licence.
const GPLCE = "GPL-2.0-only WITH Classpath-exception-2.0"

var placeholderRe = py.Full(`\s*assert\(0, "port:body [^"]*"\);\s*`)

// Porter holds one run's inputs: the universe, the helper, the repository and the describe runner.
type Porter struct {
	U         *Universe
	Helper    *Helper
	Repo      *Repo
	Describer *Describer
	Log       func(string)
	// NestedDropped are nested types (R13) the compile check pointed into, refused with the reason.
	NestedDropped map[string]string
	// Transitive pulls the member types the batch needs into it (transitive.go); EmitMain sets it unless
	// --no-transitive.
	Transitive bool
	// LastEmit is EmitMain's final batch (B3's superset check reads its derivations); Derivations are every type's
	// latest derivation and item across all its attempts and passes (B3's census declares them all).
	LastEmit    *EmitResult
	EmitState   *EmitResult // the current pass's batch (items, order, written bodies)
	EmitSerial  int
	Derivations map[string]*Derived
	DerivedItem map[string]*Item

	indexOnce sync.Once
	index     Index
}

// Index is the module index of the repository's import roots, read once per run.
func (p *Porter) Index() Index {
	p.indexOnce.Do(func() { p.index = p.Repo.ModuleIndex(p.Repo.ImportRoots()) })
	return p.index
}

// Read is skeletons.read: one Java type read through the helper.
func (p *Porter) Read(project, tag, typeID, kind string) (*Item, error) {
	path, nested, err := p.U.Source(project, tag, typeID)
	if err != nil {
		return nil, err
	}
	tree, err := p.Helper.Describe(path)
	if err != nil {
		return nil, err
	}
	decl := tree.Type
	cut := 0
	for _, n := range nested {
		cut += py.Len(n) + 1
	}
	id := py.Head(typeID, py.Len(typeID)-cut)
	chain := []ChainLink{{id, decl}}
	for _, name := range nested {
		var next *TypeDecl
		for _, t := range decl.Types {
			if t.Name == name {
				next = t
				break
			}
		}
		if next == nil {
			panic("StopIteration: no nested type " + name + " in " + id) // Python's next() raises here
		}
		decl = next
		id += "." + name
		chain = append(chain, ChainLink{id, decl})
	}
	return &Item{Type: typeID, Project: project, Tag: tag, Kind: kind, Class: decl,
		Scope: NewScope(p.U, tree, chain), Tree: tree, Chain: chain}, nil
}

// PrefetchSources runs the helper over the source files of several types concurrently.
func (p *Porter) PrefetchSources(types []string) {
	found := make([]string, len(types))
	parallel(len(types), func(i int) {
		entry, ok := p.U.Types[types[i]]
		if !ok {
			return
		}
		if path, _, err := p.U.Source(entry.Project, entry.Tag, types[i]); err == nil {
			found[i] = path
		}
	})
	var paths []string
	seen := map[string]bool{}
	for _, path := range found {
		if path != "" && !seen[path] {
			seen[path] = true
			paths = append(paths, path)
		}
	}
	p.Helper.Prefetch(paths)
}

// DefaultPlan is skeletons.default_plan: the plan a type without a port plan entry gets, its Java kind.
func DefaultPlan(item *Item) *Plan {
	kind := "class"
	if item.Class.Kind == "interface" {
		kind = "interface"
	} else if has(item.Class.Modifiers, "final") {
		kind = "final class"
	}
	return &Plan{Kind: &kind}
}

// ---- licences and destinations ----

func pyStr(v any) string {
	switch x := v.(type) {
	case nil:
		return "None"
	case string:
		return x
	case bool:
		if x {
			return "True"
		}
		return "False"
	default:
		return fmt.Sprint(x)
	}
}

// LicenceLine is skeletons.licence_line; ok is false for None.
func LicenceLine(entry map[string]any) (string, bool) {
	use, licence := entry["use"], entry["licence"]
	if use == "gpl-ce-module" {
		return "", true
	}
	if use == "port-source-bsd-option" {
		return "Licensed under the BSD 3-Clause License", true
	}
	if l, ok := licence.(string); use == "port-source" && ok && strings.HasPrefix(l, "BSD-") {
		return "Licensed under the BSD", true
	}
	if use == "port-source" && licence == "Apache-2.0" {
		return "Licensed under the Apache License, Version 2.0", true
	}
	if use == "port-source" && licence == "MIT" {
		return "Licensed under the MIT License", true
	}
	return "", false
}

// LicenceOf is skeletons.licence_of.
func (p *Porter) LicenceOf(project, tag string) (map[string]any, error) {
	pin := p.U.Pin(project, tag)
	name := pin.MatrixName(project)
	entry, ok := p.U.Matrix()[name]
	if !ok {
		return nil, Unsupportedf("%s has no entry in policy/upstream-licences.json", name)
	}
	if _, ok := LicenceLine(entry); !ok {
		return nil, Unsupportedf("%s is `%s` (%s): skeletons are generated only for source ports into packages "+
			"without a licence of their own", pyStr(entry["name"]), pyStr(entry["use"]), pyStr(entry["licence"]))
	}
	return entry, nil
}

// CheckDestination is skeletons.check_destination: GPL-CE only into a GPL-CE package, never mixed.
func (p *Porter) CheckDestination(entry map[string]any, path string) error {
	gpl := entry["use"] == "gpl-ce-module"
	if gpl != (p.Repo.PackageLicence(path) == GPLCE) {
		return Unsupportedf("%s (%s) may not be ported into a package licensed %s", pyStr(entry["name"]),
			pyStr(entry["licence"]), p.Repo.PackageLicence(path))
	}
	return nil
}

// ---- JDK package modules ----

type leaf struct{ module, name string }

// ownLeaves are the leaves a package module of DUB package `owner` re-exports: those `leafPackage` places in the
// same package (or in an unknown one). A leaf in another package, such as an optional package that depends on the
// owner, stays out, or the package module would import its own dependent.
func ownLeaves(leaves []leaf, leafPackage map[string]string, owner string) []leaf {
	if owner == "" {
		return leaves
	}
	var own []leaf
	for _, l := range leaves {
		if pkg := leafPackage[l.module]; pkg == "" || pkg == owner {
			own = append(own, l)
		}
	}
	return own
}

// PackageModuleText is skeletons.package_module_text.
func PackageModuleText(existing *string, module, javaPackage string, leaves []leaf) string {
	sorted := append([]leaf(nil), leaves...)
	sort.Slice(sorted, func(i, j int) bool {
		if sorted[i].module != sorted[j].module {
			return sorted[i].module < sorted[j].module
		}
		return sorted[i].name < sorted[j].name
	})
	var lines []string
	for _, l := range sorted {
		lines = append(lines, "public import "+l.module+" : "+l.name+";\n")
	}
	if existing == nil {
		return "// SPDX-License-Identifier: " + GPLCE + "\n// Copyright 2026 The Flint authors\n/// The Java package `" +
			javaPackage + "`.\nmodule " + module + ";\n\n" + strings.Join(lines, "") + "\n@safe:\n"
	}
	var missing []string
	for _, line := range lines {
		if !strings.Contains(*existing, line) {
			missing = append(missing, line)
		}
	}
	if len(missing) == 0 {
		return *existing
	}
	return insertImports(*existing, strings.Join(missing, ""))
}

var (
	topImportRe  = py.Re(`(?m)^(?:public\s+)?import\s[^;]*;\n`)
	moduleLineRe = py.Re(`(?m)^module\s+[\w.]+\s*;\n`)
)

// insertImports adds text after the last top-level import, or after the module line with a blank line.
func insertImports(text, imports string) string {
	tops := topImportRe.FindAllStringIndex(text, -1)
	if len(tops) > 0 {
		at := tops[len(tops)-1][1]
		return text[:at] + imports + text[at:]
	}
	m := moduleLineRe.FindStringIndex(text)
	if m == nil {
		panic("AttributeError: no module declaration")
	}
	return text[:m[1]] + "\n" + imports + text[m[1]:]
}

// JDKHandDeclaration is skeletons.jdk_hand_declaration: the module that already declares a JDK type outside its
// leaf (the package module or a sibling leaf), or "".
func (p *Porter) JDKHandDeclaration(index Index, leafModule, name, typeID string) string {
	pkg := headPart(leafModule)
	for _, module := range index.SortedModules() {
		if module == leafModule || (module != pkg && headPart(module) != pkg) {
			continue
		}
		for _, place := range index[module] {
			if HandDeclares(p.Repo.TextReplace(place.Path), typeID, name) {
				return module
			}
		}
	}
	return ""
}

// TextReplace reads a file with errors='replace', once per run.
func (r *Repo) TextReplace(path string) string {
	key := "\x00replace:" + path
	r.textMu.Lock()
	text, ok := r.texts[key]
	r.textMu.Unlock()
	if ok {
		return text
	}
	text, err := py.ReadTextReplace(path)
	if err != nil {
		panic(err)
	}
	r.textMu.Lock()
	r.texts[key] = text
	r.textMu.Unlock()
	return text
}

// ---- module text ----

// WrittenBodies is skeletons.written_bodies: ({element: lines a lane wrote}, {elements still holding the
// placeholder}).
func WrittenBodies(text string) (map[string][]string, map[string]bool) {
	filled, open := map[string][]string{}, map[string]bool{}
	lines := py.SplitLines(text, false)
	for i := 0; i < len(lines); i++ {
		stripped := py.Strip(lines[i])
		if !strings.HasPrefix(stripped, Body) {
			continue
		}
		element := py.Strip(stripped[len(Body):])
		indent := lines[i][:len(lines[i])-len(py.LStrip(lines[i]))]
		j := i + 1
		for j < len(lines) && py.Strip(lines[j]) != BodyEnd {
			j++
		}
		inner := lines[i+1 : j]
		if len(inner) == 1 && placeholderRe.MatchString(inner[0]) {
			open[element] = true
		} else {
			out := make([]string, len(inner))
			for k, line := range inner {
				if strings.HasPrefix(line, indent) {
					out[k] = line[len(indent):]
				} else {
					out[k] = py.Strip(line)
				}
			}
			filled[element] = out
		}
		i = j
	}
	for k, v := range HandBlocks(text) { // P4: a type's hand block is kept like a written body
		filled[k] = v
	}
	return filled, open
}

// Placeholders is skeletons.placeholders.
func Placeholders(text string) []string {
	_, open := WrittenBodies(text)
	out := make([]string, 0, len(open))
	for e := range open {
		out = append(out, e)
	}
	sort.Strings(out)
	return out
}

// PlaceOf is skeletons.place_of: (root, path, exists) of the file that holds a D module.
func PlaceOf(module string, index Index, planned []string) (Place, bool, error) {
	if places, ok := index[module]; ok {
		return places[0], true, nil
	}
	parts := strings.Split(module, ".")
	var root string
	found := false
	for cut := len(parts) - 1; cut > 0; cut-- {
		parent := strings.Join(parts[:cut], ".")
		if places, ok := index[parent]; ok {
			root = places[0].Root
			if filepath.Base(places[0].Path) != "package.d" {
				return Place{}, false, Unsupportedf("%s is declared in %s: a module with children uses package.d "+
					"(AGENTS.md)", parent, filepath.Base(places[0].Path))
			}
			found = true
			break
		}
	}
	if !found {
		return Place{}, false, Unsupportedf("no source root declares a parent module of %s", module)
	}
	base := filepath.Join(append([]string{root}, parts...)...)
	children := false
	for m := range index {
		if strings.HasPrefix(m, module+".") {
			children = true
			break
		}
	}
	for _, m := range planned {
		if strings.HasPrefix(m, module+".") {
			children = true
			break
		}
	}
	if children {
		return Place{root, filepath.Join(base, "package.d")}, false, nil
	}
	return Place{root, base + ".d"}, false, nil
}

// HandDeclares is skeletons.hand_declares: whether a module declares `name` outside the type's own region.
func HandDeclares(text, typeID, name string) bool {
	original := text
	for _, r := range mustRegions(original) {
		if r.Type == typeID {
			lines := py.SplitLines(text, true)
			cut := r.Line + len(py.SplitLines(r.Body, false)) + 1
			head := lines[:min(r.Line-1, len(lines))]
			var tail []string
			if cut < len(lines) {
				tail = lines[cut:]
			}
			text = strings.Join(head, "") + strings.Join(tail, "")
		}
	}
	return cachedRe(py.Before + `(?:class|interface|struct|enum|union|alias|template)\s+` + regexp.QuoteMeta(name) +
		py.After).MatchString(text)
}

// RegionOf is skeletons.region_of: marker, skeleton text and end marker.
func RegionOf(item *Item, d *Derived) string {
	body := d.Text + "\n"
	return Marker + Generator + " " + item.Project + "@" + item.Tag + " " + item.Type + " sha256:" +
		Sha256(DigestText(body)) + "\n" + body + End + "\n"
}

// ModuleHeader is skeletons.module_header: the new module's licence header.
func (p *Porter) ModuleHeader(group []*Item) (string, error) {
	items := append([]*Item(nil), group...)
	sort.SliceStable(items, func(i, j int) bool { return items[i].Type < items[j].Type })
	project, tag := items[0].Project, items[0].Tag
	for _, it := range items {
		if it.Project != project || it.Tag != tag {
			return "", Unsupportedf("one module ported from two upstreams")
		}
	}
	entry, err := p.LicenceOf(project, tag)
	if err != nil {
		return "", err
	}
	source, _, err := p.U.Source(project, tag, items[0].Type)
	if err != nil {
		return "", err
	}
	java, err := py.ReadText(source)
	if err != nil {
		panic(err)
	}
	fileSet := map[string]bool{}
	for _, it := range items {
		fileSet[str(p.U.Types[it.Type].T.File)] = true
	}
	licence, _ := LicenceLine(entry)
	return moduleHeaderText(LicenceHeader(java), project, tag, sortedKeys(fileSet), licence), nil
}

// LicenceHeader is a Java file's leading licence comments, as a ported module's header repeats them.
func LicenceHeader(java string) string {
	java = py.LStrip(java)
	var header string
	if strings.HasPrefix(java, "/*") {
		// Every leading block comment: OpenJDK's JSR-166 files follow Oracle's notice with a second one (Doug
		// Lea's public-domain note) that the ported-header check reads.
		rest := java
		for strings.HasPrefix(rest, "/*") {
			end := strings.Index(rest, "*/")
			if end < 0 {
				panic("ValueError: substring not found")
			}
			if header != "" {
				header += "\n\n"
			}
			header += rest[:end+2]
			rest = py.LStrip(rest[end+2:])
			if strings.HasPrefix(rest, "/**") {
				break // Javadoc, not a licence notice
			}
		}
	} else {
		for _, line := range py.SplitLines(java, false) {
			if strings.HasPrefix(line, "//") {
				header += line + "\n"
			}
		}
	}
	return header
}

// moduleHeaderText is a new module's licence header: the Java files' licence comments, the files it is ported from
// (sorted), the upstream's licence line and the modification notice.
func moduleHeaderText(header, project, tag string, files []string, licence string) string {
	dirOf := func(f string) string {
		if i := strings.LastIndex(f, "/"); i >= 0 {
			return f[:i]
		}
		return f
	}
	directory := dirOf(files[0])
	for _, f := range files {
		if dirOf(f) != directory {
			directory = ""
			break
		}
	}
	names := files
	if directory != "" {
		names = nil
		for _, f := range files {
			i := strings.LastIndex(f, "/")
			if i < 0 {
				panic("IndexError: list index out of range")
			}
			names = append(names, f[i+1:])
		}
	}
	var lines []string
	for _, line := range Wrap(strings.Join(names, ", "), 113) {
		lines = append(lines, "// "+line)
	}
	marker := "// Ported from " + project + " " + tag + ": "
	if directory != "" {
		marker += directory + "/"
	}
	out := strings.TrimRight(header, "\n") + "\n" + marker + "\n" + strings.Join(lines, "\n") + "\n"
	if licence != "" {
		out += "// " + licence + "\n"
	}
	return out + "// Modified by the Flint authors.\n\n"
}

var (
	ownModuleRe        = py.Re(`(?m)^module\s+([\w.]+)\s*;`)
	javaObjectImportRe = regexp.MustCompile(py.Before + `import` + py.S + `+(?:[^;]*[^;` + `\p{L}\p{N}_` + `])?JavaObject` + py.After)
)

// WithImports is skeletons.with_imports: the type text behind the selective imports it needs that `module` lacks.
func WithImports(text, module string, used *Used) string {
	own := ownModuleRe.FindStringSubmatch(module)
	var lines []string
	if used != nil {
		names := append([]string(nil), used.Keys...)
		sort.Strings(names)
		for _, name := range names {
			symbol := used.M[name]
			home := headPart(symbol)
			if tables.DruntimeClass(name) {
				continue // druntime's own, visible everywhere
			}
			if (own != nil && own[1] == home) || importsName(module, name) ||
				cachedRe(py.Before+`(?:class|interface|struct|enum|alias)\s+`+name+py.After).MatchString(module) {
				continue
			}
			lines = append(lines, "import "+home+" : "+name+";\n")
		}
	}
	if strings.Contains(text, "mixin JavaObject;") && !javaObjectImportRe.MatchString(module) {
		lines = append(lines, "import flint.java.lang.javaobject : JavaObject;\n")
	}
	return strings.Join(lines, "") + BeanWithImports(text, module)
}

// ImportBlock is skeletons.import_block: the selective imports typesText needs that moduleText lacks.
func ImportBlock(moduleText, typesText string, used *Used) string {
	full := WithImports(typesText, moduleText, used)
	return full[:len(full)-len(typesText)]
}

// Merged is skeletons.merged: an existing module with each type's region replaced, new regions appended and
// missing imports added. regions are in order.
func Merged(existing string, regionKeys []string, regions map[string]string, imports string) string {
	text := existing
	for _, typeID := range regionKeys {
		region := regions[typeID]
		lines := py.SplitLines(text, true)
		replaced := false
		for _, r := range mustRegions(text) {
			if r.Type == typeID {
				end := r.Line + len(py.SplitLines(r.Body, false))
				var tail []string
				if end+1 < len(lines) {
					tail = lines[end+1:]
				}
				text = strings.Join(lines[:r.Line-1], "") + region + strings.Join(tail, "")
				replaced = true
				break
			}
		}
		if !replaced {
			text = strings.TrimRight(text, "\n") + "\n\n" + region
		}
	}
	if imports != "" {
		text = insertImports(text, imports)
	}
	return text
}

// ---- the batch ----

// Files are rendered modules by place.
type Files map[Place]string

func (f Files) equal(g Files) bool {
	if f == nil || g == nil || len(f) != len(g) {
		return false
	}
	for k, v := range f {
		if w, ok := g[k]; !ok || w != v {
			return false
		}
	}
	return true
}

// Render is skeletons.render: {place: module text} for every derived type, grouped by destination file.
func (p *Porter) Render(items []*Item, derived map[string]*Derived) (Files, error) {
	byPlace := map[Place][]*Item{}
	var places []Place
	for _, item := range items {
		if _, ok := derived[item.Type]; ok {
			if _, seen := byPlace[item.Place]; !seen {
				places = append(places, item.Place)
			}
			byPlace[item.Place] = append(byPlace[item.Place], item)
		}
	}
	sort.SliceStable(places, func(i, j int) bool { return places[i].Path < places[j].Path })
	out := Files{}
	for _, place := range places {
		group := append([]*Item(nil), byPlace[place]...)
		sort.SliceStable(group, func(i, j int) bool { return group[i].Type < group[j].Type })
		regions := map[string]string{}
		var keys []string
		used := newUsed()
		var texts []string
		for _, item := range group {
			region := RegionOf(item, derived[item.Type])
			if _, ok := regions[item.Type]; !ok {
				keys = append(keys, item.Type)
			}
			regions[item.Type] = region
		}
		for _, k := range keys {
			texts = append(texts, regions[k])
		}
		typesText := strings.Join(texts, "\n")
		// Only names the code uses: a member left pending (or stripped) resolved its types too, but its
		// `// port:pending` line needs no import.
		named := codeIdentifiers(typesText)
		for _, item := range group {
			imports := derived[item.Type].Imports
			for _, k := range imports.Keys {
				if named[k] {
					used.Set(k, imports.M[k])
				}
			}
		}
		module := group[0].Module
		if isFile(place.Path) {
			existing := p.Repo.Text(place.Path)
			// a name the module imports from a package module (an aggregate from before the leaf split) is imported
			// from its leaf now, and the aggregate keeps only names the module still uses and nothing else imports
			stale, rest := p.packageImports(existing)
			merged := Merged(existing, keys, regions, ImportBlock(rest, typesText, used))
			out[place] = pruneImports(merged, stale)
			continue
		}
		javaPackage := str(p.U.Types[group[0].Type].T.Package)
		what := "The Java package `" + javaPackage + "`"
		if group[0].JDK {
			what = "The Java type `" + group[0].Type + "`"
		}
		header, err := p.ModuleHeader(group)
		if err != nil {
			return nil, err
		}
		head := header + "/// " + what + ".\nmodule " + module + ";\n\n"
		imports := ImportBlock(head, typesText, used)
		sep := ""
		if imports != "" {
			sep = "\n"
		}
		out[place] = head + imports + sep + "@safe:\n\n" + typesText
	}
	// JDK package modules re-export their leaves (rule 1).
	byModule := map[string][]leaf{}
	leafPackage := map[string]string{}
	for _, item := range items {
		if _, ok := derived[item.Type]; ok && item.JDK {
			pm := headPart(item.Module)
			byModule[pm] = append(byModule[pm], leaf{item.Module, lastPart(item.Symbol)})
			leafPackage[item.Module] = item.Package
		}
	}
	var modules []string
	for m := range byModule {
		modules = append(modules, m)
	}
	sort.Strings(modules)
	for _, module := range modules {
		leaves := byModule[module]
		planned := make([]string, len(leaves))
		for i, l := range leaves {
			planned[i] = l.module
		}
		place, exists, err := PlaceOf(module, p.Index(), planned)
		if err != nil {
			return nil, err
		}
		// a package module re-exports only the leaves of its own DUB package: a leaf another package holds (an
		// optional package that depends on this one) would make the package module import its dependent
		if leaves = ownLeaves(leaves, leafPackage, p.Repo.PackageOf(place.Path)); len(leaves) == 0 {
			continue
		}
		javaPackage := ""
		for _, i := range items {
			if i.JDK && headPart(i.Module) == module {
				javaPackage = str(p.U.Types[i.Type].T.Package)
				break
			}
		}
		var current *string
		if text, ok := out[place]; ok && text != "" {
			current = &text
		} else if exists {
			text := p.Repo.Text(place.Path)
			current = &text
		}
		out[place] = PackageModuleText(current, module, javaPackage, leaves)
	}
	return out, nil
}

var selectiveImportRe = regexp.MustCompile(`^import\s+([\w.]+)\s*:\s*([^;=]+);\s*$`)

// packageImports are a module's top-level selective imports from package modules (a package.d that re-exports
// leaves), by line, and the module text without them.
func (p *Porter) packageImports(text string) (map[string]bool, string) {
	stale := map[string]bool{}
	var rest []string
	for _, line := range strings.Split(text, "\n") {
		if m := selectiveImportRe.FindStringSubmatch(line); m != nil {
			if places := p.Index()[m[1]]; len(places) > 0 && filepath.Base(places[0].Path) == "package.d" {
				stale[line] = true
				continue
			}
		}
		rest = append(rest, line)
	}
	return stale, strings.Join(rest, "\n")
}

// pruneImports drops from each stale import line the names no other code of the module uses, or that another
// import already brings in, and the line once it names nothing.
func pruneImports(text string, stale map[string]bool) string {
	if len(stale) == 0 {
		return text
	}
	lines := strings.Split(text, "\n")
	var code []string
	imported := map[string]int{}
	for _, line := range lines {
		if m := selectiveImportRe.FindStringSubmatch(line); m != nil {
			for _, name := range strings.Split(m[2], ",") {
				imported[strings.TrimSpace(name)]++
			}
			continue
		}
		if !strings.HasPrefix(strings.TrimSpace(line), "import ") {
			code = append(code, line)
		}
	}
	used := codeIdentifiers(strings.Join(code, "\n"))
	var out []string
	for _, line := range lines {
		m := selectiveImportRe.FindStringSubmatch(line)
		if m == nil || !stale[line] {
			out = append(out, line)
			continue
		}
		var keep []string
		for _, name := range strings.Split(m[2], ",") {
			name = strings.TrimSpace(name)
			if used[name] && imported[name] == 1 {
				keep = append(keep, name)
			} else {
				imported[name]--
			}
		}
		if len(keep) > 0 {
			out = append(out, "import "+m[1]+" : "+strings.Join(keep, ", ")+";")
		}
	}
	return strings.Join(out, "\n")
}

// BatchItems is skeletons.batch_items: the items with their destinations, and the types that can't be emitted.
func (p *Porter) BatchItems(typeIDs []string, index Index) (map[string]*Item, []string, map[string]string) {
	u := p.U
	u.Predict = true
	u.Batch = map[string]bool{}
	for _, t := range typeIDs {
		u.Batch[t] = true
	}
	items, rejected := map[string]*Item{}, map[string]string{}
	var order []string
	planned := map[string]bool{}
	for _, t := range typeIDs {
		if row := MappedRow(u, t); row != nil {
			planned[headPart(row.DName())] = true
		}
	}
	leaves := map[string][2]string{}
	for _, t := range typeIDs {
		entry, ok := u.Types[t]
		if !ok || !IsJDK(u, t) {
			continue
		}
		pkg := str(entry.T.Package)
		name := sliceFrom(t, py.Len(pkg)+1)
		if strings.Contains(name, ".") {
			continue
		}
		m, s := JDKLeaf(pkg, name)
		leaves[t] = [2]string{m, s}
	}
	for _, l := range leaves {
		planned[l[0]] = true
		planned[headPart(l[0])] = true
	}
	var plannedList []string
	for m := range planned {
		plannedList = append(plannedList, m)
	}
	sorted := append([]string(nil), typeIDs...)
	sort.Strings(sorted)
	p.PrefetchSources(sorted)
	for _, typeID := range sorted {
		item, err := func() (*Item, error) {
			entry, ok := u.Types[typeID]
			if !ok {
				return nil, Unsupportedf("not a type of a pinned manifest")
			}
			licence, err := p.LicenceOf(entry.Project, entry.Tag)
			if err != nil {
				return nil, err
			}
			item, err := p.Read(entry.Project, entry.Tag, typeID, entry.T.Kind)
			if err != nil {
				return nil, err
			}
			row := MappedRow(u, typeID)
			if l, ok := leaves[typeID]; ok {
				d := l[1]
				row = &Row{D: &d}
			}
			if row == nil {
				return nil, Unsupportedf("no D module: no enclosing Java package is mapped (R1)")
			}
			module := headPart(row.DName())
			place, _, err := PlaceOf(module, index, plannedList)
			if err != nil {
				return nil, err
			}
			if err := p.CheckDestination(licence, place.Path); err != nil {
				return nil, err
			}
			pkg := p.Repo.PackageOf(place.Path)
			if pkg == "" {
				return nil, Unsupportedf("no DUB package holds %s", place.Path)
			}
			name := lastPart(row.DName())
			if isFile(place.Path) && HandDeclares(p.Repo.Text(place.Path), typeID, name) {
				return nil, Unsupportedf("%s already declares %s by hand; map its rows instead", module, name)
			}
			if _, ok := leaves[typeID]; ok {
				if hand := p.JDKHandDeclaration(index, module, name, typeID); hand != "" {
					return nil, Unsupportedf("%s already declares %s by hand; classify its rows instead", hand, name)
				}
			}
			item.DefaultPlan = DefaultPlan(item)
			item.Module, item.Symbol, item.Place, item.Package = module, row.DName(), place, pkg
			item.Scope.SelfRow = &Row{Status: "predicted", D: &item.Symbol, Predicted: true} // R27
			_, item.JDK = leaves[typeID]
			return item, nil
		}()
		if err != nil {
			if AsUnsupported(err) == nil {
				panic(err)
			}
			rejected[typeID] = err.Error()
			continue
		}
		items[typeID] = item
		order = append(order, typeID)
		p.NestItems(item) // R13
		for _, n := range item.Descendants() {
			if _, dropped := p.NestedDropped[n.Type]; !dropped { // a dropped nested type is not predicted
				u.Batch[n.Type] = true
			}
		}
	}
	return items, order, rejected
}

// EmitResult is skeletons.emit's result.
type EmitResult struct {
	Files    Files
	Derived  map[string]*Derived
	Items    map[string]*Item
	Order    []string // item type ids in batch order
	Rejected map[string]string
	Overlay  string
	// Filled are the written bodies and port:hand blocks the derivations read.
	Filled map[string][]string
}

// overlayKey names the content written to an overlay, for the describe cache.
func overlayKey(files Files) string {
	var keys []string
	for k := range files {
		keys = append(keys, k.Path)
	}
	sort.Strings(keys)
	byPath := map[string]string{}
	for k, v := range files {
		byPath[k.Path] = v
	}
	var b strings.Builder
	for _, k := range keys {
		b.WriteString(k + "\x00" + byPath[k] + "\x00")
	}
	return Sha256(b.String())
}

func writeOverlay(overlay string, files Files) {
	for place, text := range files {
		rel, err := filepath.Rel(place.Root, place.Path)
		if err != nil {
			panic(err)
		}
		dest := filepath.Join(overlay, rel)
		if err := os.MkdirAll(filepath.Dir(dest), 0o755); err != nil {
			panic(err)
		}
		if err := os.WriteFile(dest, []byte(text), 0o644); err != nil {
			panic(err)
		}
	}
}

type packageGroup struct {
	pkg   string
	items []*Item
	roots []string
}

// baseFacts is skeletons.base_facts for every package of a pass at once: the describe probes run concurrently,
// each package's facts are assembled from its own descriptions exactly as Python does.
func (p *Porter) baseFacts(groups []packageGroup, compiler, overlay, key string) []map[string]Facts {
	type plan struct {
		bases       map[string]string // type id -> D symbol
		implemented map[string]bool
		described   map[string]string
	}
	plans := make([]*plan, len(groups))
	type job struct {
		group  int
		symbol string
	}
	var jobs []job
	for gi, g := range groups {
		pl := &plan{bases: map[string]string{}, implemented: map[string]bool{}, described: map[string]string{}}
		for _, item := range g.items {
			if parent := ParentOf(p.U, item.Type); parent != "" {
				if row := MappedRow(p.U, parent); row != nil {
					pl.bases[item.Type] = describedSymbol(p.U, parent, row) // R27: a template base as an instance
				}
			}
		}
		for _, item := range g.items {
			for _, name := range JavaInterfaces(item.Class, item.Scope) {
				stripped, _ := StripAnnotations(name)
				full, err := item.Scope.Resolve(strings.SplitN(stripped, "<", 2)[0])
				if err != nil {
					continue
				}
				if row := MappedRow(p.U, full); row != nil {
					pl.implemented[describedSymbol(p.U, full, row)] = true
				}
			}
		}
		symbols := map[string]bool{}
		for _, s := range pl.bases {
			symbols[s] = true
		}
		for s := range pl.implemented {
			symbols[s] = true
		}
		for _, s := range sortedKeys(symbols) {
			jobs = append(jobs, job{gi, s})
		}
		plans[gi] = pl
	}
	describeAll := func(jobs []job) {
		results := make([]map[string]string, len(jobs))
		parallel(len(jobs), func(i int) {
			roots := groups[jobs[i].group].roots
			found, err := p.Describer.Describe(compiler, overlay, key, roots, []string{jobs[i].symbol})
			if err != nil && overlay != "" {
				// A broken module of the batch's overlay (one this pass drops) fails every probe that imports its
				// package; a base the tree already declares describes the same without the overlay.
				found, err = p.Describer.Describe(compiler, "", "", roots, []string{jobs[i].symbol})
			}
			if err == nil {
				results[i] = found
			}
		})
		for i, j := range jobs {
			for k, v := range results[i] {
				plans[j.group].described[k] = normalizeDescription(k, v)
			}
		}
	}
	describeAll(jobs)
	jobs = nil
	for gi, pl := range plans {
		ancestors := map[string]bool{}
		for _, text := range pl.described {
			for _, line := range py.SplitLines(text, false) {
				f := py.Fields(line)
				if len(f) == 3 && f[1] == "base" && !strings.HasPrefix(f[2], "object.") {
					if _, ok := pl.described[f[2]]; !ok {
						ancestors[f[2]] = true
					}
				}
			}
		}
		for _, s := range sortedKeys(ancestors) {
			jobs = append(jobs, job{gi, s})
		}
	}
	describeAll(jobs)
	out := make([]map[string]Facts, len(groups))
	for gi, pl := range plans {
		facts := map[string]Facts{}
		dDefaults := map[string]bool{}
		for s := range pl.implemented {
			if text, ok := pl.described[s]; ok && defaultsLineRe.MatchString(text) {
				dDefaults[s] = true
				dDefaults[plainSymbol(s)] = true
			}
		}
		for _, item := range groups[gi].items {
			f := Facts{DDefaults: dDefaults}
			// the signatures an override or implementation takes: the base chain's and the implemented interfaces'
			var signed []string
			for _, name := range JavaInterfaces(item.Class, item.Scope) {
				stripped, _ := StripAnnotations(name)
				if full, err := item.Scope.Resolve(strings.SplitN(stripped, "<", 2)[0]); err == nil {
					if row := MappedRow(p.U, full); row != nil {
						signed = append(signed, describedSymbol(p.U, full, row))
					}
				}
			}
			if symbol, ok := pl.bases[item.Type]; ok {
				if text, ok := pl.described[symbol]; ok {
					f.Overloads = ConstructorParameters(text, lastPart(plainSymbol(symbol)))
					chain := []string{symbol}
					for _, line := range py.SplitLines(text, false) {
						fl := py.Fields(line)
						if len(fl) == 3 && fl[1] == "base" {
							chain = append(chain, fl[2])
						}
					}
					f.Members = map[string]bool{}
					for _, s := range chain {
						if t, ok := pl.described[s]; ok {
							for _, name := range memberNames(t) {
								f.Members[name] = true
							}
						}
					}
					signed = append(chain, signed...)
				}
			}
			// each direct base's members with its own bases', for the aliases that undo D's overload hiding
			direct := append([]string(nil), signed...)
			if symbol, ok := pl.bases[item.Type]; ok {
				direct = append(direct, symbol)
			}
			for _, b := range direct {
				sigs := baseChainSignatures(pl.described, b)
				if len(sigs) == 0 {
					continue
				}
				if f.Bases == nil {
					f.Bases = map[string]map[string][]DSig{}
				}
				f.Bases[b] = sigs
			}
			for _, s := range signed {
				if t, ok := pl.described[s]; ok {
					if f.Methods == nil {
						f.Methods = map[string][]DSig{}
					}
					for name, sigs := range describedSignatures(t) {
						f.Methods[name] = append(f.Methods[name], sigs...)
					}
				}
			}
			facts[item.Type] = f
		}
		out[gi] = facts
	}
	return out
}

var (
	defaultsLineRe = py.Re(`(?m)^\w+\.Defaults[# ]`)
	memberLineRe   = py.Re(`(?m)^\w+\.(\w+)#\d+ `)
)

// memberNames is {m.group(1) for m in re.finditer(r'^\w+\.(\w+)#\d+ (?!private)', text, re.M)}.
func memberNames(text string) []string {
	var out []string
	for _, m := range memberLineRe.FindAllStringSubmatchIndex(text, -1) {
		if strings.HasPrefix(text[m[1]:], "private") {
			continue
		}
		out = append(out, text[m[2]:m[3]])
	}
	return out
}

func sortedKeys(m map[string]bool) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}

// Emit is skeletons.emit: skeletons for a batch of Java types, generated together, the D facts read again with
// the batch's own output overlaid until the output stops changing.
func (p *Porter) Emit(typeIDs []string, scratch string, filled map[string][]string, strip bool, passes int) (*EmitResult, error) {
	index := p.Index()
	items, order, rejected := p.BatchItems(typeIDs, index)
	if filled == nil {
		filled = map[string][]string{}
		var paths []string
		seen := map[string]bool{}
		for _, t := range order {
			path := items[t].Place.Path
			if !seen[path] && isFile(path) {
				seen[path] = true
				paths = append(paths, path)
			}
		}
		sort.Strings(paths)
		for _, path := range paths {
			written, _ := WrittenBodies(p.Repo.Text(path))
			for k, v := range written {
				filled[k] = v
			}
		}
	}
	own := make(map[string][]string, len(filled))
	for k, v := range filled {
		own[k] = v
	}
	filled = own
	p.carryUnmarked(items, order, filled)
	byPackage := map[string][]*Item{}
	for _, t := range order {
		byPackage[items[t].Package] = append(byPackage[items[t].Package], items[t])
	}
	var packages []string
	for pkg := range byPackage {
		packages = append(packages, pkg)
	}
	sort.Strings(packages)
	p.Repo.PrefetchImportPaths(packages)
	groups := make([]packageGroup, len(packages))
	reachable := make([]map[string]bool, len(packages))
	for i, pkg := range packages {
		roots := p.Repo.ImportPaths(pkg)
		groups[i] = packageGroup{pkg, byPackage[pkg], roots}
		inRoots := map[string]bool{}
		for _, r := range p.Repo.DirectRoots(pkg) {
			inRoots[r] = true
		}
		reach := map[string]bool{}
		for m, places := range index {
			for _, pl := range places {
				if inRoots[pl.Root] {
					reach[m] = true
					break
				}
			}
		}
		for _, t := range order {
			if inRoots[items[t].Place.Root] {
				reach[items[t].Module] = true
			}
		}
		reachable[i] = reach
		for _, item := range byPackage[pkg] {
			item.Scope.Unreachable = func(m string) string {
				if reach[m] || len(index[m]) == 0 {
					return ""
				}
				return p.Repo.PackageOf(index[m][0].Path)
			}
		}
	}
	all := make([]*Item, len(order))
	for i, t := range order {
		all[i] = items[t]
	}
	// the base facts of the nested types (R13) are read with their outer types'
	factGroups := make([]packageGroup, len(groups))
	for i, g := range groups {
		factGroups[i] = packageGroup{g.pkg, nil, g.roots}
		for _, item := range g.items {
			factGroups[i].items = append(append(factGroups[i].items, item), item.Descendants()...)
		}
	}
	overlay := filepath.Join(scratch, "emit-overlay")
	var files Files
	derived, reasons := map[string]*Derived{}, map[string]string{}
	overlayContent := ""
	var seen []map[string]bool
	shrinking := false
	for number := 0; number < passes; number++ {
		p.EmitSerial++ // B3 + B5's comparison declares the batch once per pass
		p.EmitState = &EmitResult{Items: items, Order: order, Filled: filled}
		derived, reasons = map[string]*Derived{}, map[string]string{}
		ov, key := "", ""
		if number > 0 {
			ov, key = overlay, overlayContent
		}
		facts := p.baseFacts(factGroups, Compilers[0], ov, key)
		for gi, g := range groups {
			reach := reachable[gi]
			check := func(d *Derived, own string) error {
				modules := map[string]bool{}
				for name, s := range d.Imports.M {
					// druntime's Throwable, Exception, Error and Object need no import, nor does a nested type's
					// own module (its outer types, R13)
					if !tables.DruntimeClass(name) && !strings.HasPrefix(s, own+".") {
						modules[headPart(s)] = true
					}
				}
				for _, entry := range tables.RulebookImports() { // rulebook types the module imports when it renders
					if !strings.HasPrefix(entry[1], "std.") && py.ContainsWord(d.Text, entry[0]) {
						modules[entry[1]] = true
					}
				}
				var unreachable []string
				for m := range modules {
					if !reach[m] {
						unreachable = append(unreachable, m)
					}
				}
				sort.Strings(unreachable)
				if len(unreachable) > 0 {
					return Unsupportedf(":%s has no DUB dependency declaring %s", g.pkg, strings.Join(unreachable, ", "))
				}
				return nil
			}
			for _, item := range g.items {
				f := facts[gi][item.Type]
				d, err := DeriveTree(item, p.U, facts[gi], filled, strip, p.NestedDropped, check)
				if err == nil {
					err = check(d, item.Module)
				}
				if err != nil {
					if AsUnsupported(err) == nil {
						return nil, err
					}
					reasons[item.Type] = err.Error()
					continue
				}
				d.Inputs = [3]any{f.Overloads, f.Members, f.DDefaults}
				d.BaseFacts = f
				derived[item.Type] = d
				if p.Derivations == nil {
					p.Derivations, p.DerivedItem = map[string]*Derived{}, map[string]*Item{}
				}
				p.Derivations[item.Type], p.DerivedItem[item.Type] = d, item
			}
		}
		rendered, err := p.Render(all, derived)
		if err != nil {
			panic(err) // Python lets an Unsupported from render() end the run
		}
		if p.Log != nil {
			p.Log(fmt.Sprintf("pass %d: %d skeletons in %d modules", number+1, len(derived), len(rendered)))
		}
		// A type the batch can't generate gets no predicted row, so its users wait too; one that derives once its
		// base is overlaid gets it back. Two types that each need the other's row (AsynchronousChannelGroup and
		// AsynchronousChannelProvider) can trade places forever, so once a derived set repeats, the batch restarts
		// from the union of the repeating sets and from then on only shrinks: it settles in finitely many passes
		// (skeletons.py's emit, the same rule).
		current := map[string]bool{}
		for t, d := range derived {
			current[t] = true
			for _, n := range d.NestedTypes() { // R13: a nested type keeps its predicted row while it derives
				current[n] = true
			}
		}
		batch := map[string]bool{}
		if shrinking {
			for t := range p.U.Batch {
				if current[t] {
					batch[t] = true
				}
			}
		} else if at := indexOfSet(seen, current); at >= 0 {
			for _, state := range seen[at:] {
				for t := range state {
					batch[t] = true
				}
			}
			shrinking = true
		} else {
			for t := range current {
				batch[t] = true
			}
		}
		seen = append(seen, current)
		changed := !sameSet(p.U.Batch, batch)
		p.U.Batch = batch
		if rendered.equal(files) && !changed {
			break
		}
		files = rendered
		os.RemoveAll(overlay)
		writeOverlay(overlay, files)
		overlayContent = overlayKey(files)
	}
	for k, v := range reasons {
		rejected[k] = v
	}
	if files == nil {
		files = Files{}
	}
	return &EmitResult{Files: files, Derived: derived, Items: items, Order: order, Rejected: rejected,
		Overlay: overlay, Filled: filled}, nil
}

// Problem is one compile failure: (module, compiler, first error, {type id: the first error in its region}).
type Problem struct {
	Module, Compiler, First string
	Culprits                [][2]string // in order of the diagnostics
	Bodies                  [][2]string // translated bodies the diagnostics fall in: (element, error)
}

// CompileCheck is skeletons.compile_check: every emitted module that doesn't compile against its package, the
// compiles run concurrently.
func (p *Porter) CompileCheck(result *EmitResult, scratch string) []Problem {
	type mod struct {
		pkg   string
		place Place
	}
	modules := map[string]mod{}
	for _, t := range result.Order {
		item := result.Items[t]
		if _, ok := result.Derived[t]; ok {
			modules[item.Module] = mod{item.Package, item.Place}
		}
	}
	names := make([]string, 0, len(modules))
	for m := range modules {
		names = append(names, m)
	}
	sort.Strings(names)
	type job struct {
		module, compiler string
	}
	var jobs []job
	for _, m := range names {
		p.Repo.ImportPaths(modules[m].pkg)
		for _, c := range Compilers {
			jobs = append(jobs, job{m, c})
		}
	}
	results := make([]*Problem, len(jobs))
	parallel(len(jobs), func(i int) {
		m := modules[jobs[i].module]
		roots := p.Repo.ImportPaths(m.pkg)
		rel, err := filepath.Rel(m.place.Root, m.place.Path)
		if err != nil {
			panic(err)
		}
		source := filepath.Join(result.Overlay, rel)
		args := []string{"-o-", "-d", "-preview=dip1000", "-I" + result.Overlay}
		for _, r := range roots {
			args = append(args, "-I"+r)
		}
		args = append(args, source)
		probe, probeTypes := instantiationProbe(result, jobs[i].module, scratch, i) // R27: instantiate the templates
		if probe != "" {
			args = append(args, probe)
		}
		cmd := exec.Command(jobs[i].compiler, args...)
		cmd.Dir, cmd.Env = scratch, CompilerEnv()
		var stderr bytes.Buffer
		cmd.Stderr = &stderr
		if err := cmd.Run(); err == nil {
			return
		} else if _, ok := err.(*exec.ExitError); !ok {
			panic(fmt.Sprintf("cannot run %s: %v", jobs[i].compiler, err))
		}
		diagnostics := py.Universal(stderr.String())
		text, err := py.ReadText(source)
		if err != nil {
			panic(err)
		}
		type span struct {
			start, end int
			typeID     string
		}
		var spans []span
		var nested []nestedSpan
		for _, r := range mustRegions(text) {
			spans = append(spans, span{r.Line, r.Line + len(py.SplitLines(r.Body, false)), r.Type})
			nested = append(nested, nestedSpans(text, r.Line, r.Line+len(py.SplitLines(r.Body, false)),
				result.Derived[r.Type])...)
		}
		problem := &Problem{Module: jobs[i].module, Compiler: jobs[i].compiler, First: FirstError(diagnostics)}
		seen := map[string]bool{}
		errorRe := cachedRe(`(?m)^` + regexp.QuoteMeta(source) + `\((\d+)[,\d]*\): (Error: .*)$`)
		bodySpans := translatedSpans(text)
	diagnostic:
		for _, m := range errorRe.FindAllStringSubmatch(diagnostics, -1) {
			n := atoi(m[1])
			for _, b := range bodySpans {
				if b.start <= n && n <= b.end {
					if !seen[b.element] {
						seen[b.element] = true
						problem.Bodies = append(problem.Bodies, [2]string{b.element, py.Strip(m[2])})
					}
					continue diagnostic
				}
			}
			if id := innermostNested(nested, n); id != "" { // R13: the nested type, not its outer one
				if !seen[id] {
					seen[id] = true
					problem.Culprits = append(problem.Culprits, [2]string{id, py.Strip(m[2])})
				}
				continue
			}
			for _, s := range spans {
				if s.start < n && n <= s.end && !seen[s.typeID] {
					seen[s.typeID] = true
					problem.Culprits = append(problem.Culprits, [2]string{s.typeID, py.Strip(m[2])})
				}
			}
		}
		regionAt := func(n int) string {
			for _, s := range spans {
				if s.start < n && n <= s.end {
					return s.typeID
				}
			}
			return ""
		}
		for _, c := range append(probeCulprits(diagnostics, probe, probeTypes),
			indirectCulprits(diagnostics, source, regionAt)...) {
			if !seen[c[0]] {
				seen[c[0]] = true
				problem.Culprits = append(problem.Culprits, c)
			}
		}
		results[i] = problem
	})
	var problems []Problem
	for _, r := range results {
		if r != nil {
			problems = append(problems, *r)
		}
	}
	return problems
}

func atoi(s string) int {
	n := 0
	for _, r := range s {
		n = n*10 + int(r-'0')
	}
	return n
}

// DMember is skeletons.d_member: the D member name an element's description lines sit under.
func DMember(element string) string {
	_, sig, _ := strings.Cut(element, "#")
	if strings.HasPrefix(sig, "<init>") {
		return "__ctor"
	}
	name, _, _ := strings.Cut(sig, "(")
	return DName(name)
}

// MemberSymbol is skeletons.member_symbol.
func MemberSymbol(symbol, element string) string {
	m := DMember(element)
	if m == "__ctor" {
		m = "this"
	}
	return symbol + "." + m
}

// RowsOf is skeletons.rows_of: {repo: {element: row}} for every declared element whose body is derived or
// written, with provenance.
func (p *Porter) RowsOf(result *EmitResult) map[string]*py.Dict {
	out := map[string]*py.Dict{}
	typeIDs := make([]string, 0, len(result.Derived))
	for t := range result.Derived {
		typeIDs = append(typeIDs, t)
	}
	sort.Strings(typeIDs)
	for _, typeID := range typeIDs {
		d := result.Derived[typeID]
		item := result.Items[typeID]
		repo := *p.U.Pin(item.Project, item.Tag).Repo
		elements := append([]string(nil), d.RowKeys...)
		sort.Strings(elements)
		for _, element := range elements {
			if d.IsBody(element) {
				continue
			}
			rs := d.Rows[element]
			row := py.NewDict().Set("status", rs.Status)
			row.Set("d", d.SymbolOf(item.Symbol, typeID, element))
			if len(rs.Rules) > 0 {
				rules := make([]any, len(rs.Rules))
				for i, r := range rs.Rules {
					rules[i] = r
				}
				row.Set("rules", rules)
			}
			row.Set("generated", Generator)
			if out[repo] == nil {
				out[repo] = py.NewDict()
			}
			out[repo].Set(element, row)
		}
	}
	return out
}

// sameSet reports whether two string sets hold the same members.
func sameSet(a, b map[string]bool) bool {
	if len(a) != len(b) {
		return false
	}
	for t := range a {
		if !b[t] {
			return false
		}
	}
	return true
}

// indexOfSet is the index of the first set in `sets` equal to `set`, or -1.
func indexOfSet(sets []map[string]bool, set map[string]bool) int {
	for i, s := range sets {
		if sameSet(s, set) {
			return i
		}
	}
	return -1
}
