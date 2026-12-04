// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"math"
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/ir"

	"flint/tools/porter/internal/tables"
)

// The FIR stage-L printer (ADR-037 Phase B, B8; compiler-ir.md 1.6 "Stage L as printed"). It writes the D the
// pre-IR emitter writes, from a stage-L corpus instead of from text the derivation assembled:
//   - one module per D module (a JDK leaf holds one type), with the Java file's licence header, the module line,
//     the selective imports the code names, and `@safe:`;
//   - one `// port:generated` region per top-level type, with its digest;
//   - the type: its documentation, head, mixins, fields, members in D order, R3's `mixin template Defaults`, and a
//     `// port:pending` line per refused member, laid out as the pinned dfmt does (LayOut);
//   - bodies: `// port:translated` statements, `// port:body` regions and `// port:hand` blocks.
//
// The printer decides nothing: every D word comes from a stage-L field. A form with no D spelling is an error.

// Printer prints stage-L FIR as D.
type Printer struct {
	// Root is the repository root: LayOut runs its pinned dfmt for a declaration with a line over 120 columns.
	Root string
	// Verbatim holds the text of declarations the measurement bridge (irbridge.go) carries as the pre-IR derivation
	// wrote them; a node in it prints as its text. It is never serialized, and B3–B6's lowering leaves it empty.
	Verbatim map[*ir.Node]string
	// DefaultsParams (the whole-library compile, ADR-038) gives a generic interface's R3 `mixin template Defaults` the
	// interface's type parameters as its own: a mixin's body is looked up where it is mixed in, which doesn't see the
	// interface's parameters.
	DefaultsParams bool
}

// PrintError is a stage-L form the printer has no D spelling for.
type PrintError struct {
	Kind, Msg string
}

func (e *PrintError) Error() string { return "print " + e.Kind + ": " + e.Msg }

func printFail(n *ir.Node, format string, args ...any) {
	panic(&PrintError{n.K, fmt.Sprintf(format, args...)})
}

// catchPrint turns a PrintError panic into an error.
func catchPrint(err *error) {
	if r := recover(); r != nil {
		if pe, ok := r.(*PrintError); ok {
			*err = pe
			return
		}
		panic(r)
	}
}

// PlaceholderStatement is the statement an unwritten `port:body` region holds.
func PlaceholderStatement(element string) string { return `assert(0, "port:body ` + element + `");` }

// ---- modules ----

// ModuleText prints one D module: the units placed in it, in unit (type id) order. All units must share dModule.
func (p *Printer) ModuleText(units []*ir.Unit) (text string, err error) {
	defer catchPrint(&err)
	if len(units) == 0 {
		return "", &PrintError{"Unit", "no units"}
	}
	sorted := append([]*ir.Unit(nil), units...)
	sort.SliceStable(sorted, func(i, j int) bool { return sorted[i].Name < sorted[j].Name })
	module := sorted[0].DModule
	var regions []string
	used := newUsed()
	for _, u := range sorted {
		if u.DModule != module {
			return "", &PrintError{"Unit", u.Name + " is in " + u.DModule + ", not " + module}
		}
		region, err := p.RegionText(u)
		if err != nil {
			return "", err
		}
		regions = append(regions, region)
	}
	typesText := strings.Join(regions, "\n")
	named := codeIdentifiers(typesText)
	for _, u := range sorted {
		for _, imp := range u.Decls[0].Imports {
			name, symbol, _ := strings.Cut(imp, "=")
			if named[name] {
				used.Set(name, symbol)
			}
		}
	}
	header, err := moduleHeaderOf(sorted)
	if err != nil {
		return "", err
	}
	what := "The Java package `" + sorted[0].Package + "`"
	if sorted[0].Leaf {
		what = "The Java type `" + sorted[0].Name + "`"
	}
	head := header + "/// " + what + ".\nmodule " + module + ";\n\n"
	imports := ImportBlock(head, typesText, used)
	sep := ""
	if imports != "" {
		sep = "\n"
	}
	return head + imports + sep + "@safe:\n\n" + typesText, nil
}

// moduleHeaderOf is ModuleHeader from the units' stage-L header fields.
func moduleHeaderOf(units []*ir.Unit) (string, error) {
	upstream := units[0].Upstream
	files := map[string]bool{}
	for _, u := range units {
		if u.Upstream != upstream {
			return "", Unsupportedf("one module ported from two upstreams")
		}
		files[u.Source] = true
	}
	project, tag, _ := strings.Cut(upstream, "@")
	return moduleHeaderText(units[0].Licence, project, tag, sortedKeys(files), units[0].LicenceLine), nil
}

// RegionText is a unit's `// port:generated` region: marker, type text and end marker (RegionOf).
func (p *Printer) RegionText(u *ir.Unit) (string, error) {
	text, err := p.TypeText(u)
	if err != nil {
		return "", err
	}
	body := text + "\n"
	return Marker + Generator + " " + u.Upstream + " " + u.Name + " sha256:" + Sha256(DigestText(body)) + "\n" +
		body + End + "\n", nil
}

// TypeText is a unit's declarations as Derive's Derived.Text: the laid-out type, then its module-level functions.
func (p *Printer) TypeText(u *ir.Unit) (text string, err error) {
	defer catchPrint(&err)
	if len(u.Decls) == 0 || u.Decls[0].K != "Type" {
		return "", &PrintError{"Unit", u.Name + " holds no Type"}
	}
	text = LayOut(p.Root, p.typeDecl(u.Decls[0], 0, nil))
	for _, d := range u.Decls[1:] {
		if v, ok := p.Verbatim[d]; ok {
			text += v
			continue
		}
		if d.K == "Type" { // O4's engine, beside its façade
			text += "\n\n" + LayOut(p.Root, p.typeDecl(d, 0, nil))
			continue
		}
		member, _ := p.member(d, nil, 0)
		text += "\n\n" + member
	}
	return text, nil
}

// ---- declarations ----

// ddocLines wraps D documentation text as `/// ` lines for a declaration at indent columns (ddoc).
func ddocLines(doc string, indent int) []string {
	if doc == "" {
		return nil
	}
	var out []string
	for _, line := range Wrap(doc, 116-indent) {
		out = append(out, "/// "+line)
	}
	return out
}

// udas are a declaration's printed annotations: `@Name` or `@Name(values)` for each with a D name. A declaration
// writes each on a line of its own, as the pinned dfmt stacks them (+flint.stack-udas); a parameter writes them inline.
func udas(n *ir.Node) []string {
	var out []string
	for _, a := range n.Annotations {
		if a.K != "Annotation" {
			printFail(a, "an annotation list holds a %s", a.K)
		}
		if a.DName == "" {
			continue // no run-time effect (the annotation table's NO_EFFECT)
		}
		if len(a.Values) == 0 {
			out = append(out, "@"+a.DName)
		} else {
			out = append(out, "@"+a.DName+"("+strings.Join(a.Values, ", ")+")")
		}
	}
	return out
}

func dNameOf(n *ir.Node) string {
	if n.DName != "" {
		return n.DName
	}
	return DName(n.Name)
}

func typeParamList(n *ir.Node) string {
	if len(n.TypeParams) == 0 {
		if ir.IsLazy(n) {
			return "()" // O4's façade rule F1: a ()-template, analysed only where called
		}
		return ""
	}
	names := make([]string, len(n.TypeParams))
	for i, tp := range n.TypeParams {
		names[i] = dNameOf(tp)
	}
	return "(" + strings.Join(names, ", ") + ")"
}

// typeDecl is a Type's documentation and body: head, then the blocks one level in. outer is the enclosing method's
// locals for a local class.
func (p *Printer) typeDecl(t *ir.Node, indent int, outer *locals) string {
	head := p.typeHead(t)
	var blocks []string
	for _, m := range t.Mixins {
		blocks = append(blocks, "mixin "+m+";")
	}
	var defaults []string
	var defaultNodes []*ir.Node
	var pending []*ir.Node
	var fields []string
	flush := func() {
		if len(fields) > 0 {
			blocks = append(blocks, strings.Join(fields, "\n"))
			fields = nil
		}
	}
	scope := outer.nested(t)
	for _, m := range t.Members {
		if m.K == "Refused" {
			if m.Element == "" {
				printFail(m, "a refused member without its element")
			}
			pending = append(pending, m)
			continue
		}
		if m.K == "Field" && m.Storage == ir.StorageHandle {
			continue // R29: a VarHandle or Unsafe handle has no declaration
		}
		if m.K == "Field" && m.Storage == ir.StorageLazy && p.Verbatim[m] == "" {
			flush()
			blocks = append(blocks, p.lazyStatic(m, scope))
			continue
		}
		if m.K == "Field" && p.Verbatim[m] == "" {
			fields = append(fields, p.field(m, scope)...)
			continue
		}
		if m.K == "EnumConstant" {
			fields = append(fields, p.enumConstant(m, scope)...) // an enum's members are one block, as fields are
			continue
		}
		flush()
		text, def := p.member(m, t, indent+4, scope)
		if text != "" {
			text = p.instanceConditional(m, t, indent+4, scope, text)
			blocks = append(blocks, text)
		}
		if def != "" {
			defaults = append(defaults, def)
			defaultNodes = append(defaultNodes, m)
		}
	}
	flush()
	if len(defaults) > 0 {
		inner := make([]string, len(defaults))
		for i, b := range defaults {
			if p.DefaultsParams {
				b = withBodyImports(t, defaultNodes[i], b)
			}
			inner[i] = Indented("    "+b, "    ")
		}
		params, aliases := "", ""
		if p.DefaultsParams && len(t.TypeParams) > 0 {
			var names []string
			for i, tp := range t.TypeParams {
				names = append(names, fmt.Sprintf("R3_%d", i))
				// private: D searches a class's inherited members before its own template parameters, so a public
				// alias reaches every subclass and shadows a parameter of the name (SubjectDomainCombiner's
				// WeakKeyValueMap<K, V> extends WeakHashMap<K, WeakReference<V>>, whose Map Defaults alias V)
				aliases += fmt.Sprintf("    private alias %s = R3_%d;\n\n", dNameOf(tp), i)
			}
			params = strings.Join(names, ", ")
		}
		blocks = append(blocks, "/// R3: implementors mix the default methods in with `mixin "+dNameOf(t)+
			".Defaults;`.\nmixin template Defaults("+params+")\n{\n"+aliases+strings.Join(inner, "\n\n")+"\n}")
	}
	sort.SliceStable(pending, func(i, j int) bool { return pending[i].Element < pending[j].Element })
	for _, r := range pending {
		blocks = append(blocks, "// port:pending "+r.Element+": "+r.Why)
	}
	inner := make([]string, len(blocks))
	for i, b := range blocks {
		inner[i] = Indented("    "+b, "    ")
	}
	text := head + "\n{\n}"
	if len(inner) > 0 {
		text = head + "\n{\n" + strings.Join(inner, "\n\n") + "\n}"
	}
	return joinLines(ddocLines(t.Doc, indent), []string{text})
}

func (p *Printer) typeHead(t *ir.Node) string {
	parts := append([]string(nil), t.DMods...)
	switch t.DKind {
	case "class", "interface", "struct", "union":
		parts = append(parts, t.DKind, dNameOf(t)+typeParamList(t))
	case "enum":
		parts = append(parts, "enum", dNameOf(t))
	default:
		printFail(t, "dKind %q", t.DKind)
	}
	head := strings.Join(parts, " ")
	if len(t.Bases) > 0 {
		head += " : " + strings.Join(t.Bases, ", ")
	}
	return stacked(t, head)
}

// stacked is a declaration's text behind its UDAs, one per line.
func stacked(n *ir.Node, text string) string {
	lines := udas(n)
	if len(lines) == 0 {
		return text
	}
	return strings.Join(lines, "\n") + "\n" + text
}

// field is a Field's lines in the type's field block: its documentation, then `mods type name = init;`.
func (p *Printer) field(f *ir.Node, scope *locals) []string {
	parts := append([]string(nil), f.DMods...)
	if f.DType == "" {
		printFail(f, "%s without its D type", f.Sym)
	}
	decl := f.DType + " " + dNameOf(f)
	if f.Init != nil {
		decl += " = " + p.expr(f.Init, scope.method(f)).text
	}
	return append(append(ddocLines(f.Doc, 4), udas(f)...), strings.Join(append(parts, decl+";"), " "))
}

// lazyStatic is B45's static final with a non-constant initializer: its ProcessSlot, and the getter of the field's
// name that publishes the initializer's value once, computed in a nested `pure nothrow` function.
func (p *Printer) lazyStatic(f *ir.Node, scope *locals) string {
	if f.DType == "" || f.Init == nil {
		printFail(f, "%s: a lazy static without its D type or initializer", f.Sym)
	}
	name, slot := dNameOf(f), dNameOf(f)+"_"
	init := p.expr(f.Init, scope.method(f)).text
	lines := append(ddocLines(f.Doc, 4), udas(f)...)
	lines = append(lines, strings.Join(append(append([]string(nil), f.DMods...), f.DType+" "+name+"() @property nothrow"),
		" "),
		"{",
		"    static "+f.DType+" initial() pure nothrow",
		"    {",
		"        return "+init+";",
		"    }",
		"",
		"    auto value = "+slot+".get();",
		"    return value is null ? "+slot+".setIfAbsent(initial()) : value;",
		"}",
		"",
		"private static shared ProcessSlot!("+f.DType+") "+slot+";")
	return strings.Join(lines, "\n")
}

// enumConstant is an enum member's lines: its documentation, then `NAME = value,`.
func (p *Printer) enumConstant(m *ir.Node, scope *locals) []string {
	text := dNameOf(m)
	if m.Init != nil {
		text += " = " + p.expr(m.Init, scope.method(m)).text
	}
	return append(ddocLines(m.Doc, 4), text+",")
}

// member is one member's block text, and for an interface's default method the definition R3's `mixin template
// Defaults` carries.
func (p *Printer) member(m *ir.Node, owner *ir.Node, indent int, scopes ...*locals) (string, string) {
	if v, ok := p.Verbatim[m]; ok {
		return v, ""
	}
	var scope *locals
	if len(scopes) > 0 {
		scope = scopes[0]
	}
	switch m.K {
	case "Method":
		if vars := ir.LazyUnlessScalar(m); len(vars) > 0 {
			return p.lazyUnlessScalar(m, owner, scope, vars), ""
		}
		return p.method(m, owner, scope)
	case "Field":
		return strings.Join(p.field(m, scope), "\n"), ""
	case "Type":
		if m.DKind == "" {
			return "", "" // a refused nested type (B3): its pending line is the Refused member beside it
		}
		return p.typeDecl(m, 4, scope), ""
	case "Alias":
		return "alias " + m.Name + " = " + m.Target + ";", ""
	case "HandBlock":
		if m.Kind != "" {
			printFail(m, "a %s block among members", m.Kind)
		}
		owner := m.Type
		if strings.HasPrefix(owner, "L") && strings.HasSuffix(owner, ";") {
			// B3 writes the owner as a type signature (I3 checks it): its canonical Java ID keys the block
			owner = strings.ReplaceAll(strings.ReplaceAll(owner[1:len(owner)-1], "/", "."), "$", ".")
		}
		return handText(owner, strings.Split(m.Text, "\n")), ""
	case "Init":
		if !m.Static {
			printFail(m, "an instance initializer (lowering folds it into the constructors)")
		}
		return "static this()\n{\n" + p.statements(m.Body, scope.method(m), "    ") + "}", ""
	}
	printFail(m, "no D form for a %s member", m.K)
	return "", ""
}

// lazyUnlessScalar is a member O4's F1 made a ()-template for non-scalar instances only: a function under
// `static if (__traits(isScalar, V))`, the template otherwise, each with the member's documentation.
func (p *Printer) lazyUnlessScalar(m, owner *ir.Node, scope *locals, vars []string) string {
	eager, lazy := *m, *m
	eager.Facts, lazy.Facts = map[string]string{}, map[string]string{ir.O4Name: ir.O4Lazy}
	for k, v := range m.Facts {
		if k != ir.O4Name {
			eager.Facts[k], lazy.Facts[k] = v, v
		}
	}
	function, _ := p.method(&eager, owner, scope)
	template, _ := p.method(&lazy, owner, scope)
	tests := make([]string, len(vars))
	for i, v := range vars {
		tests[i] = "__traits(isScalar, " + v + ")"
	}
	return "// O4 (F1): IFTI applies no literal narrowing, so a scalar instance keeps a function.\nstatic if (" +
		strings.Join(tests, " || ") + ")\n{\n" + Indented("    "+function, "    ") + "\n}\nelse\n{\n" +
		Indented("    "+template, "    ") + "\n}"
}

func (p *Printer) params(m *ir.Node) string {
	parts := make([]string, len(m.Params))
	for i, prm := range m.Params {
		if prm.DType == "" {
			printFail(prm, "%s without its D type", prm.Name)
		}
		words := append(udas(prm), prm.DMods...)
		text := strings.Join(append(words, prm.DType+" "+dNameOf(prm)), " ")
		if prm.Init != nil {
			text += " = " + p.expr(prm.Init, nil).text
		}
		parts[i] = text
	}
	return strings.Join(parts, ", ")
}

// r8DefaultCtor reports whether a constructor is R8's no-argument one (a Throwable's, whose only parameters are
// R8's file and line): printed as r8Default's template and protected (line, file) constructor.
func r8DefaultCtor(m *ir.Node) bool {
	return m.Role == "ctor" && len(m.Params) == 2 && m.Params[0].Implicit && m.Params[0].DName == "file" &&
		m.Params[1].Implicit && m.Params[1].DName == "line"
}

// signature is a function's declaration without its body.
func (p *Printer) signature(m *ir.Node) string {
	parts := append([]string(nil), m.DMods...)
	if r8DefaultCtor(m) {
		return stacked(m, strings.Join(append(parts, r8DefaultHead), " "))
	}
	var head string
	if m.Role == "ctor" {
		head = "this(" + p.params(m) + ")"
	} else {
		if m.DType == "" {
			printFail(m, "%s without its D result type", m.Sym)
		}
		head = m.DType + " " + dNameOf(m) + typeParamList(m) + "(" + p.params(m) + ")"
	}
	text := strings.Join(append(parts, head), " ")
	if len(m.Attrs) > 0 {
		text += " " + strings.Join(m.Attrs, " ")
	}
	return stacked(m, text)
}

func (p *Printer) method(m *ir.Node, owner *ir.Node, scope *locals) (string, string) {
	if m.Origin == "implicit" {
		return "", "" // D's implicit default constructor: a row, no text
	}
	sig := p.signature(m)
	if m.Body == nil {
		return joinLines(ddocLines(m.Doc, 4), []string{sig + ";"}), ""
	}
	inner := scope.method(m)
	if spec := ir.Spec(m.Body.K); spec != nil && spec.Category == ir.Expr {
		return joinLines(ddocLines(m.Doc, 4), []string{sig + " => " + p.expr(m.Body, inner).text + ";"}), ""
	}
	full := sig + "\n{\n" + p.functionBody(m, inner) + "}"
	if r8DefaultCtor(m) {
		prefix := strings.Join(m.DMods, " ")
		if prefix != "" {
			prefix += " "
		}
		full = r8Default(prefix, p.functionBody(m, inner))
	}
	if owner != nil && owner.DKind == "interface" && hasMod(m.Mods, "default") {
		// R3: the interface declares it, and `mixin template Defaults` carries the body for implementors
		return joinLines(ddocLines(m.Doc, 4), []string{sig + ";"}), joinLines(ddocLines(m.Doc, 8), []string{full})
	}
	return joinLines(ddocLines(m.Doc, 4), []string{full}), ""
}

func hasMod(mods []string, m string) bool {
	for _, x := range mods {
		if x == m {
			return true
		}
	}
	return false
}

// functionBody is the lines inside a function's braces: a `port:body` region, or translated statements under
// their `// port:translated` line.
func (p *Printer) functionBody(m *ir.Node, scope *locals) string {
	const indent = "    "
	b := m.Body
	switch b.K {
	case "HandBlock":
		if b.Kind != "body" {
			printFail(b, "a function body is a body region, not a %q block", b.Kind)
		}
		return BodyRegionText(m.Element, b.Text, indent)
	case "Block":
		if b.Kind == "lines" { // the whole-library compile's generated forwarder (CL21)
			text := indent + "// compiler:forward " + m.Element + "\n"
			for _, line := range b.Names {
				text += indent + line + "\n"
			}
			return text
		}
		if b.Kind == "stub" {
			// the whole-library compile's stub (ADR-038): the body's first refusal, thrown as Java's
			// UnsupportedOperationException
			text := indent + "// compiler:stub " + m.Element + "\n"
			for _, line := range b.Names { // CL13: the base constructor call a stub constructor needs first
				text += indent + line + "\n"
			}
			return text + indent + "throw compilerStub(" + strconv.Quote(b.Text) + ");\n"
		}
		if m.Element == "" {
			return p.statements(b, scope, indent) // a member of B50's class: no element, no marker of its own
		}
		rules := strings.Join(BodyRules(b), " ")
		head := strings.TrimRight(indent+Translated_+m.Element+": "+rules, " ") + "\n"
		if cond := m.Facts[objectIfFact]; cond != "" {
			// CL55: the body in the instances it compiles in, the stub in the others
			return head + indent + "static if (" + cond + ")\n" + indent + "{\n" + p.statements(b, scope, indent+"    ") +
				indent + "}\n" + indent + "else\n" + indent + "    throw compilerStub(" + strconv.Quote("CL55: "+
				"a type argument with no D conversion to Object_ (a String, an array or a druntime Throwable, R23)") +
				");\n"
		}
		return head + p.statements(b, scope, indent)
	}
	printFail(b, "a function body is a Block or a body region, not a %s", b.K)
	return ""
}

// BodyRegionText is a `port:body` region holding text (the placeholder statement when nothing is written).
func BodyRegionText(element, text, indent string) string {
	var sb strings.Builder
	sb.WriteString(indent + "// port:body " + element + "\n")
	for _, line := range strings.Split(text, "\n") {
		if line != "" {
			sb.WriteString(indent + line + "\n")
		} else {
			sb.WriteString("\n")
		}
	}
	sb.WriteString(indent + BodyEnd + "\n")
	return sb.String()
}

// BodyRules are the rule IDs of a translated body: the union of its nodes' rules (I6), shortest first.
func BodyRules(b *ir.Node) []string {
	set := map[string]bool{}
	ir.Walk(b, "", func(_ string, n *ir.Node) bool {
		for _, r := range n.Rules {
			set[r] = true
		}
		return n.K != "Type" // a local class's members are its own
	})
	out := make([]string, 0, len(set))
	for r := range set {
		out = append(out, r)
	}
	sort.Slice(out, func(i, j int) bool {
		if len(out[i]) != len(out[j]) {
			return len(out[i]) < len(out[j])
		}
		return out[i] < out[j]
	})
	return out
}

// ---- locals ----

// locals maps a function's local symbols (L<n>, K<n>) to their D names.
type locals struct {
	names map[string]string
	outer *locals
}

// method is the scope of a function, initializer or field: its parameters and every variable its body declares.
func (l *locals) method(m *ir.Node) *locals {
	s := &locals{names: map[string]string{}, outer: l}
	var walk func(n *ir.Node)
	walk = func(n *ir.Node) {
		if n == nil || (n != m && (n.K == "Type" || n.K == "Method")) {
			return
		}
		switch n.K {
		case "Param", "Var", "Hoist":
			if n.Local != "" {
				s.names[n.Local] = dNameOf(n)
			}
		}
		for _, c := range n.Children() {
			walk(c.Node)
		}
	}
	walk(m)
	return s
}

// nested is the scope of a local or anonymous class: K<n> names the n-th captured local of the enclosing function.
func (l *locals) nested(t *ir.Node) *locals {
	if l == nil {
		return nil
	}
	s := &locals{names: map[string]string{}, outer: l}
	for i, c := range t.Captures {
		s.names["K"+strconv.Itoa(i)] = l.name(c)
	}
	return s
}

func (l *locals) name(sym string) string {
	for s := l; s != nil; s = s.outer {
		if d, ok := s.names[sym]; ok {
			return d
		}
	}
	panic(&PrintError{"Local", sym + " is not declared"})
}

// ---- statements ----

type stmtPrinter struct {
	p     *Printer
	scope *locals
	lines []string
	depth int
	base  string
}

// statements prints a Block's statements (or one statement) at indent.
func (p *Printer) statements(b *ir.Node, scope *locals, indent string) string {
	sp := &stmtPrinter{p: p, scope: scope, base: indent}
	if b.K == "Block" {
		sp.list(b.Stmts)
	} else {
		sp.stmt(b)
	}
	var sb strings.Builder
	for _, l := range sp.lines {
		sb.WriteString(l + "\n")
	}
	return sb.String()
}

// emit writes a statement's lines at the current depth (an anonymous class makes an expression span lines).
func (s *stmtPrinter) emit(text string) {
	indent := s.base + strings.Repeat("    ", s.depth)
	for _, line := range strings.Split(text, "\n") {
		if line == "" {
			s.lines = append(s.lines, "")
		} else {
			s.lines = append(s.lines, indent+line)
		}
	}
}

func (s *stmtPrinter) x(n *ir.Node) string { return s.p.expr(n, s.scope).text }

func (s *stmtPrinter) block(b *ir.Node) {
	s.emit("{")
	s.depth++
	s.list(b.Stmts)
	s.depth--
	s.emit("}")
}

// list prints statements in order; dfmt sets a local class off from the statement after it with a blank line.
func (s *stmtPrinter) list(stmts []*ir.Node) {
	for i, st := range stmts {
		s.stmt(st)
		if st.K == "LocalClass" && i+1 < len(stmts) {
			s.lines = append(s.lines, "")
		}
	}
}

// nested is the body of an if, loop or else: a block keeps its braces, a single statement is indented.
func (s *stmtPrinter) nested(n *ir.Node) {
	if n.K == "Block" {
		s.block(n)
		return
	}
	if n.K == "Empty" { // `while (poll() != null);`: D wants a block, not an empty statement
		s.block(&ir.Node{K: "Block", P: n.P, Implicit: true})
		return
	}
	s.depth++
	s.stmt(n)
	s.depth--
}

func (s *stmtPrinter) varDecl(v *ir.Node) string {
	if v.DType == "" {
		printFail(v, "%s without its D type", v.Name)
	}
	text := v.DType + " " + dNameOf(v)
	if v.Init != nil {
		text += " = " + s.x(v.Init)
	}
	return text
}

func (s *stmtPrinter) stmt(n *ir.Node) {
	switch n.K {
	case "Block":
		s.block(n)
	case "Empty":
	case "Var":
		s.emit(s.varDecl(n) + ";")
	case "Hoist":
		t := n.DType
		if t == "" {
			t = "auto"
		}
		s.emit(t + " " + dNameOf(n) + " = " + s.x(n.Init) + ";")
	case "ExprStmt":
		s.emit(s.x(n.X) + ";")
	case "If":
		s.emit("if (" + s.x(n.Cond) + ")")
		s.nested(n.Then)
		if n.Else != nil {
			if n.Else.K == "If" {
				// else if: one line, as Java and dfmt write it
				before := len(s.lines)
				s.stmt(n.Else)
				first := strings.TrimLeft(s.lines[before], " ")
				s.lines[before] = s.base + strings.Repeat("    ", s.depth) + "else " + first
				return
			}
			s.emit("else")
			s.nested(n.Else)
		}
	case "While":
		s.emit("while (" + s.x(n.Cond) + ")")
		s.nested(n.Body)
	case "DoWhile":
		s.emit("do")
		if n.Body.K != "Block" {
			printFail(n, "a do body that is not a block")
		}
		s.block(n.Body)
		s.emit("while (" + s.x(n.Cond) + ");")
	case "For":
		var inits []string
		for _, i := range n.Inits {
			if i.K == "Var" {
				inits = append(inits, s.varDecl(i))
			} else {
				inits = append(inits, s.x(i.X))
			}
		}
		if len(inits) > 1 {
			printFail(n, "D's for takes one initializer")
		}
		cond := ""
		if n.Cond != nil {
			cond = s.x(n.Cond)
		}
		var updates []string
		for _, u := range n.Update {
			if u.K == "ExprStmt" {
				u = u.X
			}
			updates = append(updates, s.x(u))
		}
		head := "for (" + strings.Join(inits, "") + "; " + cond + "; " + strings.Join(updates, ", ") + ")"
		s.emit(strings.Replace(head, "; ; ", ";; ", 1))
		s.nested(n.Body)
	case "Labeled":
		if n.Body.K == "Block" && len(n.Body.Stmts) == 0 {
			// B55's label after a labelled block: dfmt sets a label before a block one level out, on its own line
			s.depth--
			s.emit(n.Label + ":")
			s.depth++
			s.block(n.Body)
			return
		}
		before := len(s.lines)
		s.stmt(n.Body)
		indent := s.base + strings.Repeat("    ", s.depth)
		s.lines[before] = indent + n.Label + ": " + strings.TrimPrefix(s.lines[before], indent) // dfmt's layout
	case "Break", "Continue":
		word := strings.ToLower(n.K)
		if n.Label != "" {
			word += " " + n.Label
		}
		s.emit(word + ";")
	case "Return":
		if n.X == nil {
			s.emit("return;")
		} else {
			s.emit("return " + s.x(n.X) + ";")
		}
	case "Throw":
		s.emit("throw " + s.x(n.X) + ";")
	case "Try":
		if len(n.Resources) > 0 {
			printFail(n, "try-with-resources (lowering desugars it)")
		}
		s.emit("try")
		s.block(n.Body)
		for _, c := range n.Catches {
			if c.Var == nil || c.Var.DType == "" {
				printFail(c, "a catch without its D variable")
			}
			s.emit("catch (" + c.Var.DType + " " + dNameOf(c.Var) + ")")
			s.block(c.Body)
		}
		if n.Finally != nil {
			s.emit("finally")
			s.block(n.Finally)
		}
	case "Switch":
		s.emit("switch (" + s.x(n.X) + ")")
		s.emit("{")
		for _, c := range n.Cases {
			for _, l := range c.Labels {
				if l.K == "Default" {
					s.emit("default:")
				} else {
					s.emit("case " + s.x(l) + ":")
				}
			}
			if c.Guard != nil || c.Body != nil || c.Arrow {
				printFail(c, "an arrow or guarded case (lowering desugars it)")
			}
			s.depth++
			s.list(c.Stmts)
			s.depth--
		}
		s.emit("}")
	case "CtorCall":
		if n.Outer != nil {
			printFail(n, "a qualified super call")
		}
		s.emit(n.Kind + "(" + s.p.args(n.Args, s.scope) + ");")
	case "LocalClass":
		s.emit(s.p.typeDecl(n.Decl, 0, s.scope))
	case "NullCheck":
		s.emit("if (" + s.x(n.X) + " is null)")
		s.depth++
		s.emit(n.Callee + "();")
		s.depth--
	case "ScopeExit":
		kind := "exit"
		if n.Kind != "" {
			kind = n.Kind // B54's success
		}
		s.emit("scope (" + kind + ")")
		s.nested(n.Body)
	case "GotoCase":
		if n.X != nil {
			s.emit("goto case " + s.x(n.X) + ";")
		} else {
			s.emit("goto case;")
		}
	case "GotoDefault":
		s.emit("goto default;")
	case "Goto":
		s.emit("goto " + n.Label + ";")
	case "DSynchronized":
		s.emit("synchronized (" + s.x(n.Lock) + ")")
		s.block(n.Body)
	case "DForeach":
		if n.Var == nil || n.Var.DType == "" {
			printFail(n, "a foreach without its D variable")
		}
		s.emit("foreach (" + n.Var.DType + " " + dNameOf(n.Var) + "; " + s.x(n.X) + ")")
		s.nested(n.Body)
	case "Yield":
		printFail(n, "no D form (lowering turns a switch expression into statements)")
	case "Refused":
		printFail(n, "%s: %s (the member is pending)", n.Form, n.Why)
	default:
		printFail(n, "no D statement form")
	}
}

// ---- expressions ----

// dexpr is a printed expression; atom marks text that needs no parentheses as an operand (body.expr's rule).
type dexpr struct {
	text string
	atom bool
}

func parenOf(e dexpr) string {
	if e.atom {
		return e.text
	}
	return "(" + e.text + ")"
}

func (p *Printer) args(list []*ir.Node, scope *locals) string {
	parts := make([]string, len(list))
	for i, a := range list {
		parts[i] = p.expr(a, scope).text
	}
	return strings.Join(parts, ", ")
}

// memberOf is the D member name a reference names: its dName, else the symbol's Java name through R19.
func memberOf(n *ir.Node) string {
	if n.DName != "" {
		return n.DName
	}
	sym := n.Sym
	if i := strings.IndexAny(sym, ":("); i >= 0 && strings.HasPrefix(sym, "F:") {
		sym = sym[2:]
		if j := strings.Index(sym, ":"); j >= 0 {
			sym = sym[:j]
		}
	} else if strings.HasPrefix(sym, "M:") {
		sym = sym[2:]
		if j := strings.Index(sym, "("); j >= 0 {
			sym = sym[:j]
		}
	}
	if i := strings.LastIndex(sym, "."); i >= 0 {
		sym = sym[i+1:]
	}
	return DName(sym)
}

func (p *Printer) expr(n *ir.Node, scope *locals) dexpr {
	e := p.bareExpr(n, scope)
	if n.Parens > 0 {
		// the parentheses Java wrote (B4): one pair, as the body translator keeps them
		e = dexpr{parenOf(e), true}
	}
	return e
}

// branch is a conditional's operand: a conversion the lowering made explicit is cast unparenthesized, as the
// body translator writes B6's branch casts.
func (p *Printer) branch(n *ir.Node, scope *locals) string {
	if n.K == "Conv" && n.DType != "" && n.Parens == 0 {
		return "cast(" + n.DType + ") " + parenOf(p.expr(n.X, scope))
	}
	return parenOf(p.expr(n, scope))
}

func (p *Printer) bareExpr(n *ir.Node, scope *locals) dexpr {
	x := func(c *ir.Node) dexpr { return p.expr(c, scope) }
	switch n.K {
	case "Lit":
		return literal(n)
	case "Local":
		return dexpr{scope.name(n.Local), true}
	case "This":
		return dexpr{"this" + strings.Repeat(".outer", n.Depth), true}
	case "DSym":
		return dexpr{n.Callee, true}
	case "GetField":
		if n.Recv.K == "This" && n.Recv.Implicit && n.Recv.Depth == 0 {
			return dexpr{memberOf(n), true}
		}
		return dexpr{parenOf(x(n.Recv)) + "." + memberOf(n), true}
	case "GetStatic":
		if n.Callee != "" {
			return dexpr{n.Callee, true}
		}
		return dexpr{memberOf(n), true}
	case "ArrayGet":
		return dexpr{parenOf(x(n.X)) + "[" + x(n.I).text + "]", true}
	case "CheckedIndex":
		a := parenOf(x(n.X))
		return dexpr{a + "[" + tables.HelperOf("checkIndex").Function + "(" + x(n.I).text + ", " + a + ".length)]", true}
	case "ArrayLen":
		return dexpr{"cast(int) " + parenOf(x(n.X)) + ".length", false}
	case "Call":
		head := memberOf(n)
		if n.Callee != "" {
			head = n.Callee
		}
		if n.Recv != nil && !(n.Recv.K == "This" && n.Recv.Implicit) {
			head = parenOf(x(n.Recv)) + "." + head
		}
		return dexpr{head + "(" + p.args(n.Args, scope) + ")", true}
	case "DCall":
		if n.Text != "" {
			return dexpr{p.template(n, scope), true}
		}
		head := n.Callee
		if n.Recv != nil {
			head = parenOf(x(n.Recv)) + "." + head
		}
		return dexpr{head + "(" + p.args(n.Args, scope) + ")", true}
	case "DMember":
		return dexpr{parenOf(x(n.X)) + "." + n.DName, true}
	case "Access":
		callee := n.Callee
		if callee == "" {
			callee = memberOf(n)
		}
		var args []*ir.Node
		if n.Recv != nil {
			args = append(args, n.Recv)
		}
		return dexpr{callee + "(" + p.args(append(args, n.Args...), scope) + ")", true}
	case "New":
		if n.Decl != nil {
			return dexpr{p.anonymous(n, scope), false}
		}
		if n.DType == "" {
			printFail(n, "%s without its D type", n.Sym)
		}
		return dexpr{"new " + n.DType + "(" + p.args(n.Args, scope) + ")", false}
	case "DNew":
		return dexpr{"new " + n.Callee + "(" + p.args(n.Args, scope) + ")", false}
	case "NewArray":
		if len(n.Dims) > 0 {
			if len(n.Dims) != 1 || n.DType == "" {
				printFail(n, "a multidimensional or untyped array creation")
			}
			return dexpr{"new " + n.DType + "[](" + x(n.Dims[0]).text + ")", true}
		}
		return dexpr{"[" + p.args(n.Elems, scope) + "]", true}
	case "Unary":
		return dexpr{n.Op + parenOf(x(n.X)), false}
	case "IncDec":
		if op, ok := strings.CutPrefix(n.Op, "post"); ok {
			return dexpr{parenOf(x(n.X)) + op, false}
		}
		return dexpr{n.Op + parenOf(x(n.X)), false}
	case "Binary":
		return dexpr{parenOf(x(n.L)) + " " + n.Op + " " + parenOf(x(n.R)), false}
	case "Assign":
		return dexpr{x(n.Lhs).text + " = " + x(n.Rhs).text, false}
	case "CompoundAssign":
		return dexpr{x(n.Lhs).text + " " + n.Op + "= " + parenOf(x(n.Rhs)), false}
	case "Cond":
		return dexpr{parenOf(x(n.Cond)) + " ? " + p.branch(n.Then, scope) + " : " + p.branch(n.Else, scope), false}
	case "InstanceOf":
		if n.Var != nil {
			printFail(n, "a pattern instanceof (lowering declares its binding first)")
		}
		return dexpr{"(cast(" + dTypeOf(n) + ") " + parenOf(x(n.X)) + ") !is null", false}
	case "Cast", "DynCast":
		return dexpr{"cast(" + dTypeOf(n) + ") " + parenOf(x(n.X)), false}
	case "Conv":
		switch n.Kind {
		case "widen", "unchecked":
			if n.DType != "" {
				return dexpr{"cast(" + n.DType + ") " + parenOf(x(n.X)), false} // made explicit (B6's branches)
			}
			return x(n.X) // D widens implicitly; an unchecked conversion has no run-time form
		case "narrow":
			return dexpr{"cast(" + dTypeOf(n) + ") " + parenOf(x(n.X)), false}
		}
		printFail(n, "a %s conversion (lowering makes it explicit)", n.Kind)
	case "ClassLit":
		return dexpr{"typeid(" + dTypeOf(n) + ")", true}
	case "Is":
		op := " is "
		if n.Neg {
			op = " !is "
		}
		return dexpr{parenOf(x(n.L)) + op + parenOf(x(n.R)), false}
	case "SliceIsNull":
		op := " is null"
		if n.Neg {
			op = " !is null"
		}
		return dexpr{parenOf(x(n.X)) + op, false}
	case "AnyIsNull":
		if n.Neg {
			return dexpr{"!" + parenOf(x(n.X)) + ".isNull()", false}
		}
		return dexpr{parenOf(x(n.X)) + ".isNull()", false}
	case "AnyOf":
		return dexpr{"Any(" + x(n.X).text + ")", true}
	case "Cat":
		parts := make([]string, len(n.Args))
		for i, a := range n.Args {
			parts[i] = parenOf(x(a))
		}
		return dexpr{strings.Join(parts, " ~ "), false}
	case "Dup":
		return dexpr{parenOf(x(n.X)) + ".dup", true}
	case "Delegate":
		return dexpr{"&" + parenOf(x(n.X)), false}
	case "SwitchExpr":
		printFail(n, "no D form (lowering turns a switch expression into statements)")
	case "Refused":
		printFail(n, "%s: %s (the member is pending)", n.Form, n.Why)
	}
	printFail(n, "no D expression form")
	return dexpr{}
}

// template is an engine binding's call (B12): its template with $N the N-th argument (parenthesized unless it is an
// atom or already starts with one) and $0 the receiver.
func (p *Printer) template(n *ir.Node, scope *locals) string {
	text := n.Text
	for i := len(n.Args) - 1; i >= 0; i-- { // $10 before $1
		a := p.expr(n.Args[i], scope)
		arg := a.text
		if !a.atom && !strings.HasPrefix(arg, "(") {
			arg = "(" + arg + ")"
		}
		text = strings.ReplaceAll(text, "$"+strconv.Itoa(i+1), arg)
	}
	if strings.Contains(text, "$0") {
		if n.Recv == nil {
			printFail(n, "a binding naming its receiver ($0) without one")
		}
		text = strings.ReplaceAll(text, "$0", parenOf(p.expr(n.Recv, scope)))
	}
	return text
}

// dTypeOf is a type-naming node's D spelling.
func dTypeOf(n *ir.Node) string {
	if n.DType == "" {
		printFail(n, "%s without its D type", n.Type)
	}
	return n.DType
}

// anonymous is an anonymous class instance: D's `new class (args) Base { members }`.
func (p *Printer) anonymous(n *ir.Node, scope *locals) string {
	d := n.Decl
	head := "new class"
	if len(n.Args) > 0 {
		head += " (" + p.args(n.Args, scope) + ")"
	}
	if len(d.Bases) > 0 {
		head += " " + strings.Join(d.Bases, ", ")
	}
	text := p.typeDecl(d, 0, scope)
	_, rest, _ := strings.Cut(text, "\n{") // the body after the head the anonymous form replaces
	return head + "\n{" + rest
}

// literal spells a Lit from javac's constant value (c) and its type (t).
func literal(n *ir.Node) dexpr {
	if n.T == "N" {
		return dexpr{"null", true}
	}
	c := n.C
	switch n.T {
	case "Z":
		if c != "true" && c != "false" {
			printFail(n, "boolean constant %q", c)
		}
		return dexpr{c, true}
	case "I", "S", "B", "J":
		v, err := strconv.ParseInt(c, 10, 64)
		if err != nil {
			printFail(n, "integral constant %q", c)
		}
		text := body.SpellInt(v, n.T == "J")
		return dexpr{text, v >= 0 || text == "int.min" || text == "long.min"}
	case "C":
		v, err := strconv.ParseUint(c, 10, 16)
		if err != nil {
			printFail(n, "char constant %q", c)
		}
		return dexpr{body.SpellChar(uint16(v)), true}
	case "F", "D":
		bitsText, ok := strings.CutPrefix(c, strings.ToLower(n.T)+":")
		if !ok {
			printFail(n, "floating constant %q", c)
		}
		bits, err := strconv.ParseInt(bitsText, 10, 64)
		if err != nil {
			printFail(n, "floating constant %q", c)
		}
		// a negative value is an operand in parentheses, as the translator writes `-` before a literal
		if n.T == "F" {
			v := math.Float32frombits(uint32(int32(bits)))
			return dexpr{body.SpellFloat(float64(v), true), !math.Signbit(float64(v))}
		}
		v := math.Float64frombits(uint64(bits))
		return dexpr{body.SpellFloat(v, false), !math.Signbit(v)}
	case "Ljava/lang/String;":
		units, ok := ir.StringUnits(c) // the oracle's text: UTF-16 units in hex, joined by spaces
		if !ok {
			printFail(n, "string constant %q", c)
		}
		return dexpr{body.SpellString(units), true}
	}
	printFail(n, "a constant of type %s", n.T)
	return dexpr{}
}
