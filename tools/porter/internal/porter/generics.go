// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"

	"flint/tools/porter/internal/py"

	"flint/tools/porter/internal/tables"
)

// R27 (docs/spring/api-mapping.md): Java generic types and generic methods, declared the way the JDK hand ports
// declare them.
//
//   - A generic class or interface is a D class or interface template with Java's type parameter names and no
//     constraints (`interface Enumeration(E)`, `abstract class AbstractQueue(E) : AbstractCollection!E, Queue!E`).
//   - A reference to a mapped generic type is its template instance, spelled as the hand ports spell it: `Iterator!E`
//     for one single-token argument, `Map!(K, V)` and `Iterator!(Map.Entry!(K, V))` otherwise. The argument count must
//     fit the D template's parameters, read from its declaration.
//   - An unbounded wildcard argument becomes the type parameter's bound (`ChronoZonedDateTime!ChronoLocalDate`), or
//     D's `Object` when it has none (`Future!Object`, as ExecutorService.submit(Runnable) already returns).
//   - Storage stays erased (jdk-port.md rule 3): an instance field over a type parameter is not declared. A private
//     one refuses the type, which then needs its hand-written erased engine; any other is pending.
//   - A generic method that Java cannot override (static, private, or final) is a member template; a static one binds
//     a type parameter named like one of its type's to that parameter (`static Comparator!T comparing(U)(...)`). A
//     generic method Java dispatches virtually stays pending: D templates are not virtual.

// TypeParameter is one Java type parameter: its name and its first bound's text ("" when it has none).
type TypeParameter struct{ Name, Bound string }

var boundSplitRe = py.Re(`^(\S+)\s+extends\s+(.*)$`)

// TypeParameters parses a Java type-parameter list such as `<K extends Comparable<? super K>, V>`.
func TypeParameters(text string) []TypeParameter {
	text = py.Strip(text)
	text = strings.TrimPrefix(text, "<")
	text = strings.TrimSuffix(text, ">")
	var out []TypeParameter
	for _, part := range SplitArguments(text) {
		part, _ = StripAnnotations(part)
		if m := boundSplitRe.FindStringSubmatch(part); m != nil {
			bound := m[2]
			if parts := splitTopLevel(bound, '&'); len(parts) > 0 {
				bound = parts[0]
			}
			out = append(out, TypeParameter{m[1], py.Strip(bound)})
		} else if part != "" {
			out = append(out, TypeParameter{py.Strip(part), ""})
		}
	}
	return out
}

// TypeParameterNames is the names of TypeParameters(text).
func TypeParameterNames(text string) []string {
	var out []string
	for _, p := range TypeParameters(text) {
		out = append(out, p.Name)
	}
	return out
}

// splitTopLevel splits text at `sep` outside angle brackets and parentheses.
func splitTopLevel(text string, sep byte) []string {
	var parts []string
	depth, start := 0, 0
	for i := 0; i < len(text); i++ {
		switch text[i] {
		case '<', '(', '[', '{':
			depth++
		case '>', ')', ']', '}':
			depth--
		case sep:
			if depth == 0 {
				parts = append(parts, py.Strip(text[start:i]))
				start = i + 1
			}
		}
	}
	return append(parts, py.Strip(text[start:]))
}

// templateParameterList is a D template parameter list for Java type parameter names: "" for none, `(K, V)`.
func templateParameterList(names []string) string {
	if len(names) == 0 {
		return ""
	}
	d := make([]string, len(names))
	for i, n := range names {
		d[i] = DName(n)
	}
	return "(" + strings.Join(d, ", ") + ")"
}

var singleTokenRe = regexp.MustCompile(`^[A-Za-z_][A-Za-z0-9_]*$`)

// templateArguments spells a template instance's arguments the way the hand ports do: `!T` for one single-token
// argument, `!(A, B)` otherwise.
func templateArguments(args []string) string {
	if len(args) == 1 && singleTokenRe.MatchString(args[0]) {
		return "!" + args[0]
	}
	return "!(" + strings.Join(args, ", ") + ")"
}

// ---- references ----

// typeParameterType is the D spelling of a use of one of the scope's type parameters.
func typeParameterType(name string, args []string) (string, error) {
	if len(args) > 0 {
		return "", Unsupportedf("type variable %s with arguments", name)
	}
	return DName(name), nil
}

// javaTypeParameters is the manifest's type parameters of a pinned type (nil when it has none or is unknown).
func javaTypeParameters(u *Universe, typeID string) []TypeParameter {
	entry, ok := u.Types[typeID]
	if !ok {
		return nil
	}
	var out []TypeParameter
	for _, p := range entry.T.TypeParameters {
		if parsed := TypeParameters("<" + p + ">"); len(parsed) == 1 {
			out = append(out, parsed[0])
		}
	}
	return out
}

// dTemplateArity is (fewest, most, known) template arguments of a mapped type's D symbol: a type the batch generates
// takes its Java parameters; a hand port's are read from its declaration. most is -1 for a variadic template, 0 for a
// symbol that is not a template.
func dTemplateArity(u *Universe, typeID string, row *Row) (int, int, bool) {
	if row.Predicted {
		n := len(javaTypeParameters(u, typeID))
		return n, n, true
	}
	if u.shared != nil && u.shared.Root == u.Root {
		return u.shared.templates.arity(u.shared, row.DName())
	}
	return u.templates.arity(u, row.DName())
}

func arityText(min, max int) string {
	switch {
	case max < 0:
		return fmt.Sprintf("at least %d", min)
	case min == max:
		return fmt.Sprint(min)
	}
	return fmt.Sprintf("%d to %d", min, max)
}

// genericReference is DType for a mapped generic type with arguments (R27): its D template instance.
func genericReference(full, base string, args []string, nullable, element bool, scope *Scope, rules Rules,
	throwables bool) (string, error) {
	u := scope.U
	row := scopeRow(scope, full)
	if row == nil {
		if category := u.Exclusion(full); category != "" {
			return "", &Unsupported{Msg: "type " + full + " is excluded (" + category + ")", Kind: KindExcluded}
		}
		return "", Unsupportedf("type %s is not mapped to a D symbol", full)
	}
	plan := u.Plans[full]
	if !plan.erased() {
		return "", Unsupportedf("type %s has templated storage", full)
	}
	if min, max, ok := dTemplateArity(u, full, row); ok {
		if max == 0 {
			return "", Unsupportedf("generic type %s<...>: %s is not a D template", base, row.DName())
		}
		if len(args) < min || (max >= 0 && len(args) > max) {
			return "", Unsupportedf("generic type %s<...>: %s takes %s template arguments, not %d", base, row.DName(),
				arityText(min, max), len(args))
		}
	}
	params := javaTypeParameters(u, full)
	dargs := make([]string, len(args))
	for i, a := range args {
		if stripped, _ := StripAnnotations(a); stripped == "?" {
			d, err := wildcardBound(u, full, params, i, scope, rules)
			if err != nil {
				return "", err
			}
			dargs[i] = d
			continue
		}
		d, err := DType(a, false, scope, rules, true, throwables)
		if err != nil {
			return "", err
		}
		dargs[i] = d
	}
	if err := reachGuard(scope, full, row.DName()); err != nil {
		return "", err
	}
	target, name, symbol := NestedRef(u, full, row) // R13: a nested type through its outer type
	useSymbol(scope, name, symbol)
	text := target + templateArguments(dargs)
	if nullable && !element && tables.ValueKind(plan.kind()) {
		d, added := tables.NullableValue(text)
		rules.add(added)
		return d, nil
	}
	return text, nil
}

// wildcardBound is the D type an unbounded wildcard argument stands for (R27): the type parameter's bound, or D's
// `Object` when it has none.
func wildcardBound(u *Universe, generic string, params []TypeParameter, i int, scope *Scope,
	rules Rules) (string, error) {
	if i >= len(params) {
		return "", Unsupportedf("unbounded wildcard")
	}
	bound := params[i].Bound
	if bound == "" || bound == "Object" || bound == "java.lang.Object" {
		rules["R27"] = true
		return "Object", nil
	}
	if strings.Contains(bound, "<") {
		return "", Unsupportedf("unbounded wildcard over a generic bound %s", bound)
	}
	full := resolveIn(u, generic, bound)
	if full == "" {
		return "", Unsupportedf("unbounded wildcard: bound %s does not resolve to a pinned type", bound)
	}
	if d := tables.Druntime(full); d != "" {
		rules["R27"] = true
		return d, nil
	}
	if len(javaTypeParameters(u, full)) > 0 {
		return "", Unsupportedf("unbounded wildcard over a generic bound %s", bound)
	}
	row := MappedRow(u, full)
	if row == nil {
		return "", Unsupportedf("type %s is not mapped to a D symbol", full)
	}
	if !u.Plans[full].erased() {
		return "", Unsupportedf("type %s has templated storage", full)
	}
	rules["R27"] = true
	if err := reachGuard(scope, full, row.DName()); err != nil {
		return "", err
	}
	target, name, symbol := NestedRef(u, full, row)
	useSymbol(scope, name, symbol)
	return target, nil
}

// resolveIn resolves a simple type name as the source of `typeID` sees it: a nested type, its package, java.lang, or
// the one pinned type of that simple name. "" when nothing matches.
func resolveIn(u *Universe, typeID, name string) string {
	pkg := headPart(typeID)
	if entry, ok := u.Types[typeID]; ok {
		pkg = entry.T.PackageOr(pkg)
	}
	for _, c := range []string{typeID + "." + name, pkg + "." + name, "java.lang." + name} {
		if _, ok := u.Types[c]; ok {
			return c
		}
	}
	var found []string
	for _, f := range u.BySimple[lastPart(name)] {
		if strings.HasSuffix(f, "."+name) {
			found = append(found, f)
		}
	}
	if len(found) == 1 {
		return found[0]
	}
	return ""
}

// rawGeneric refuses a raw use of a Java generic type whose D symbol is a template: D has no raw types.
func rawGeneric(u *Universe, full string, row *Row) error {
	if len(javaTypeParameters(u, full)) == 0 {
		return nil
	}
	if _, max, ok := dTemplateArity(u, full, row); ok && max != 0 {
		return Unsupportedf("raw generic type %s", full)
	}
	return nil
}

// GenericBaseName is BaseName for a generic superclass or interface (R27): `Comparable!CollationKey`.
func GenericBaseName(java string, scope *Scope, rules Rules) (string, error) {
	base, arguments, _ := strings.Cut(java, "<")
	base = py.Strip(base)
	full, err := scope.Resolve(base)
	if err != nil {
		return "", err
	}
	arguments = py.Strip(arguments)
	args := SplitArguments(strings.TrimSuffix(arguments, ">"))
	if len(args) == 0 {
		return "", Unsupportedf("generic base %s", java)
	}
	d, err := genericReference(full, base, args, false, true, scope, rules, false)
	if err != nil {
		if strings.HasPrefix(err.Error(), "generic type ") {
			return "", Unsupportedf("generic base %s", strings.TrimPrefix(err.Error(), "generic type "))
		}
		return "", err
	}
	return d, nil
}

// ---- storage and methods ----

var javaIdentifierRe = regexp.MustCompile(`[A-Za-z_$][A-Za-z0-9_$]*`)

// templatedStorage refuses an instance field whose type mentions one of the scope's type parameters (jdk-port.md
// rule 3: storage stays erased).
func templatedStorage(java string, scope *Scope) error {
	java, _ = StripAnnotations(java)
	for _, word := range javaIdentifierRe.FindAllString(java, -1) {
		if scope.Params[word] {
			return Unsupportedf("templated storage (jdk-port rule 3): a field over %s", word)
		}
	}
	return nil
}

// withTypeParameters is a copy of a scope that also knows `names` as type parameters (sharing its imports).
func withTypeParameters(scope *Scope, names []string) *Scope {
	s := *scope
	s.Params = make(map[string]bool, len(scope.Params)+len(names))
	for k := range scope.Params {
		s.Params[k] = true
	}
	for _, n := range names {
		s.Params[n] = true
	}
	return &s
}

// genericMethod is (the scope a method's signature resolves in, its D template parameters) under R27: nil
// parameters for a method that is not generic, an empty list for a static one whose parameters all bind to its
// type's.
func genericMethod(method *Callable, ctx *context, plan *Plan) (*Scope, []string, error) {
	text := str(method.TypeParameters)
	if text == "" {
		return ctx.scope, nil, nil
	}
	names := TypeParameterNames(text)
	static, private := has(method.Modifiers, "static"), has(method.Modifiers, "private")
	final := has(method.Modifiers, "final") && !ctx.javaInterface
	if !static {
		if Overrides(ctx.u, ctx.typeID, Signature(method)) || annotated(method.Annotations, "Override") {
			return nil, nil, Unsupportedf("a generic method that overrides (R27: D templates are not virtual)")
		}
		if !private && !final && !ctx.finalClass && plan.kind() != "final class" {
			return nil, nil, Unsupportedf("a generic virtual method (R27: D templates are not virtual)")
		}
	}
	if str(method.Body) == "" {
		return nil, nil, Unsupportedf("a generic method without a body")
	}
	own := []string{}
	for _, n := range names {
		if static && ctx.scope.Params[n] {
			continue // R27: a static method's parameter named like its type's binds to it
		}
		own = append(own, n)
	}
	return withTypeParameters(ctx.scope, names), own, nil
}

// probeMember is a member template the compile check instantiates: its D name and template parameter count.
type probeMember struct {
	name  string
	arity int
}

// ---- D template declarations ----

// templateIndex reads the template parameters of hand-ported D symbols from their declarations, once per symbol.
type templateIndex struct {
	once  sync.Once
	index Index
	mu    sync.Mutex
	cache map[string][3]int // min, max, known
}

func (t *templateIndex) arity(u *Universe, symbol string) (int, int, bool) {
	t.once.Do(func() {
		t.cache = map[string][3]int{}
		if u.Root == "" {
			return
		}
		if _, err := os.Stat(filepath.Join(u.Root, "dub.sdl")); err != nil {
			return
		}
		r := NewRepo(u.Root)
		t.index = r.ModuleIndex(r.ImportRoots())
	})
	t.mu.Lock()
	hit, ok := t.cache[symbol]
	t.mu.Unlock()
	if !ok {
		min, max, known := declaredArity(t.index, headPart(symbol), lastPart(symbol), 0)
		hit = [3]int{min, max, 0}
		if known {
			hit[2] = 1
		}
		t.mu.Lock()
		t.cache[symbol] = hit
		t.mu.Unlock()
	}
	return hit[0], hit[1], hit[2] == 1
}

const declAttributes = `(?:public|private|package|protected|export|abstract|final|static|override|shared|immutable|` +
	`const|synchronized|scope|extern(?:\([^)]*\))?|deprecated(?:\([^)]*\))?|@\w+(?:\([^)]*\))?)`

var publicImportRe = regexp.MustCompile(`(?m)^\s*public\s+import\s+([^;]+);`)

// declaredArity finds `name`'s declaration in a module (following public imports) and counts its template
// parameters. known is false for an alias or a symbol it can't find.
func declaredArity(index Index, module, name string, depth int) (int, int, bool) {
	re := regexp.MustCompile(`(?m)^[ \t]*(?:` + declAttributes +
		`\s+)*(class|interface|struct|union|enum|template|alias)\s+` + regexp.QuoteMeta(name) + `\b[ \t]*(\()?`)
	var texts []string
	for _, place := range index[module] {
		data, err := os.ReadFile(place.Path)
		if err != nil {
			continue
		}
		text := string(data)
		texts = append(texts, text)
		m := re.FindStringSubmatchIndex(text)
		if m == nil {
			continue
		}
		kind := text[m[2]:m[3]]
		if kind == "alias" {
			return 0, 0, false
		}
		if m[4] < 0 || kind == "enum" {
			return 0, 0, true
		}
		inner, ok := balanced(text[m[4]:])
		if !ok {
			return 0, 0, false
		}
		min, max := 0, 0
		for _, p := range splitTopLevel(inner, ',') {
			switch {
			case p == "":
			case strings.HasSuffix(p, "..."):
				max = -1
			case strings.Contains(p, "="):
				if max >= 0 {
					max++
				}
			default:
				min++
				if max >= 0 {
					max++
				}
			}
		}
		return min, max, true
	}
	if depth >= 4 {
		return 0, 0, false
	}
	for _, text := range texts {
		for _, m := range publicImportRe.FindAllStringSubmatch(text, -1) {
			modules, names, selective := strings.Cut(m[1], ":")
			if selective {
				listed := false
				for _, n := range strings.Split(names, ",") {
					if py.Strip(n) == name {
						listed = true
					}
				}
				if !listed {
					continue
				}
			}
			for _, mod := range strings.Split(modules, ",") {
				if min, max, ok := declaredArity(index, py.Strip(mod), name, depth+1); ok {
					return min, max, true
				}
			}
		}
	}
	return 0, 0, false
}

// balanced is the text inside the parentheses `text` starts with.
func balanced(text string) (string, bool) {
	depth := 0
	for i := 0; i < len(text); i++ {
		switch text[i] {
		case '(':
			depth++
		case ')':
			depth--
			if depth == 0 {
				return text[1:i], true
			}
		}
	}
	return "", false
}

// ---- D facts of template bases ----

// describedSymbol is what base_facts describes for a mapped type: its template instantiated with `Object` for each
// Java type parameter, or the symbol itself.
func describedSymbol(u *Universe, typeID string, row *Row) string {
	n := len(javaTypeParameters(u, typeID))
	if n == 0 {
		return row.DName()
	}
	if _, max, ok := dTemplateArity(u, typeID, row); ok && max == 0 {
		return row.DName()
	}
	objects := make([]string, n)
	for i := range objects {
		objects[i] = "Object"
	}
	return row.DName() + "!(" + strings.Join(objects, ",") + ")"
}

// plainSymbol is a described symbol without its template arguments.
func plainSymbol(symbol string) string {
	if i := strings.Index(symbol, "!("); i >= 0 {
		return symbol[:i]
	}
	return symbol
}

var (
	instanceBaseRe   = py.Re(`^(\S+ (?:base|implements) )(\S+?!\([^()]*\))(?:\.\w+)?$`)
	instanceSpacesRe = regexp.MustCompile(`!\(([^()]*)\)`)
)

// normalizeDescription rewrites the description of a template instance the way base_facts reads plain classes:
// constructors named without their arguments, and base types as describable instances without spaces.
func normalizeDescription(symbol, text string) string {
	if !strings.Contains(symbol, "!(") {
		return text
	}
	name := lastPart(plainSymbol(symbol))
	args := symbol[strings.Index(symbol, "!("):]
	text = strings.ReplaceAll(text, name+args, name)
	text = strings.ReplaceAll(text, name+strings.ReplaceAll(args, ",", ", "), name)
	lines := py.SplitLines(text, true)
	for i, line := range lines {
		body := strings.TrimRight(line, "\n")
		if m := instanceBaseRe.FindStringSubmatch(body); m != nil {
			instance := instanceSpacesRe.ReplaceAllStringFunc(m[2], func(s string) string {
				return strings.ReplaceAll(s, " ", "")
			})
			lines[i] = m[1] + instance + line[len(body):]
		}
	}
	return strings.Join(lines, "")
}

// ---- the compile check's instantiations ----

// instantiationProbe writes a module that instantiates every generated template of `module` with `Object`
// arguments, so the compile check sees what an uninstantiated template never shows: unresolved names and wrong
// argument counts in signatures. It returns the probe's path ("" when the module declares no template) and the type
// each line instantiates.
func instantiationProbe(result *EmitResult, module, dir string, n int) (string, map[int]string) {
	concrete := func(t string) bool {
		c := result.Items[t].Class
		return c != nil && c.Kind == "class" && !has(c.Modifiers, "abstract")
	}
	var typeIDs []string
	for _, t := range result.Order {
		if result.Items[t].Module == module {
			if d, ok := result.Derived[t]; ok && (len(d.TypeParams) > 0 || len(d.probes) > 0 || concrete(t)) {
				typeIDs = append(typeIDs, t)
			}
		}
	}
	if len(typeIDs) == 0 {
		return "", nil
	}
	sort.Strings(typeIDs)
	objects := func(k int) string {
		o := make([]string, k)
		for i := range o {
			o[i] = "Object"
		}
		return "!(" + strings.Join(o, ", ") + ")"
	}
	lines := []string{"module porter_instances;", "static import " + module + ";"}
	at := map[int]string{}
	for _, t := range typeIDs {
		d := result.Derived[t]
		symbol := result.Items[t].Symbol
		if len(d.TypeParams) > 0 {
			symbol += objects(len(d.TypeParams))
			at[len(lines)+1] = t
			lines = append(lines, fmt.Sprintf("alias __porter_%d = %s;", len(lines), symbol))
		}
		for _, m := range d.probes {
			at[len(lines)+1] = t
			lines = append(lines, fmt.Sprintf("alias __porter_%d = %s.%s%s;", len(lines), symbol, m.name, objects(m.arity)))
		}
		if concrete(t) {
			// a concrete Java class must stay concrete in D: a member --strip-pending left out may have been the
			// implementation of an abstract one (PipedInputStream.read()), which D only reports at `new`
			at[len(lines)+1] = t
			lines = append(lines, fmt.Sprintf("static assert(!__traits(isAbstractClass, %s), \"a concrete Java class "+
				"is abstract in D: a member left out implements an abstract one\");", symbol))
		}
	}
	path := filepath.Join(dir, fmt.Sprintf("porter_instances_%d.d", n))
	if err := os.WriteFile(path, []byte(strings.Join(lines, "\n")+"\n"), 0o644); err != nil {
		panic(err)
	}
	return path, at
}

// probeCulprits are the (type id, error) pairs of errors the compiler reports at the probe's own lines.
func probeCulprits(diagnostics, probe string, at map[int]string) [][2]string {
	if probe == "" {
		return nil
	}
	var out [][2]string
	re := cachedRe(`(?m)^` + regexp.QuoteMeta(probe) + `\((\d+)[,\d]*\): (Error: .*)$`)
	for _, m := range re.FindAllStringSubmatch(diagnostics, -1) {
		if t, ok := at[atoi(m[1])]; ok {
			out = append(out, [2]string{t, py.Strip(m[2])})
		}
	}
	return out
}

// memberTemplateArity is how many template parameters a generic method's D member template declares: its own,
// less those a static method binds to its type's (R27).
func memberTemplateArity(method *Callable, scope *Scope) int {
	n := 0
	for _, name := range TypeParameterNames(str(method.TypeParameters)) {
		if !(has(method.Modifiers, "static") && scope.Params[name]) {
			n++
		}
	}
	return n
}

var diagnosticLineRe = regexp.MustCompile(`^(\S.*?)\((\d+)(?:,\d+)?\): (.*)$`)

// indirectCulprits attributes an error the compiler reports in another file (a hand-written template a generated
// type instantiates, a mixin it mixes in) to the generated region its follow-up lines ("instantiated from here",
// "parent scope from here", "defined here") point at in `source`.
func indirectCulprits(diagnostics, source string, regionAt func(line int) string) [][2]string {
	var out [][2]string
	message, attributed := "", true
	for _, line := range py.SplitLines(diagnostics, false) {
		m := diagnosticLineRe.FindStringSubmatch(line)
		if m == nil {
			continue
		}
		if strings.HasPrefix(m[3], "Error: ") {
			message, attributed = py.Strip(m[3]), m[1] == source
			continue
		}
		if attributed || m[1] != source {
			continue
		}
		if t := regionAt(atoi(m[2])); t != "" {
			out = append(out, [2]string{t, message})
			attributed = true
		}
	}
	return out
}

// scopeRow is MappedRow, except that a type the batch is deriving always maps itself: its own members and generic
// arguments (`Comparable<Chronology>`, `BaseStream<Integer, IntStream>`) never wait for the batch to settle.
func scopeRow(scope *Scope, full string) *Row {
	if row := MappedRow(scope.U, full); row != nil {
		return row
	}
	if full == scope.Self && scope.SelfRow != nil {
		return scope.SelfRow
	}
	return nil
}

// useSymbol records the import a D name needs, unless the rulebook import pass adds it (BeanWithImports: `List`,
// `Set`, `Collection`, `Map` and `Optional` from flint.java.util), which would import it twice.
func useSymbol(scope *Scope, target, symbol string) {
	for _, entry := range tables.RulebookImports() {
		if entry[0] == target && entry[1] == headPart(symbol) {
			return
		}
	}
	scope.Used.Set(target, symbol)
}
