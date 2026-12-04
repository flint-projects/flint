// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"fmt"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"

	"flint/tools/porter/internal/body"

	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/tables"
)

// The body translator's hook into Derive (porter-plan M5): every method or constructor body the rules of
// tools/porter/internal/body translate becomes generated D instead of a `port:body` region, with the attributes the
// body allows (jdk-port.md rule 6). A body that calls a member of its own class that is not declared is dropped, to
// a fixpoint, so a generated body never names a stripped member.

// Translated_ opens a generated body: `// port:translated <element>: <rules>`.
const Translated_ = "// port:translated "

// translatedSpans are the line ranges (1-based, inclusive) of every translated member in a module's text, from the
// blank line before its declaration to its closing brace, with the element.
func translatedSpans(text string) []translatedSpan {
	lines := strings.Split(text, "\n")
	var spans []translatedSpan
	for i, line := range lines {
		trimmed := strings.TrimSpace(line)
		if !strings.HasPrefix(trimmed, Translated_) || i == 0 {
			continue
		}
		element, _, _ := strings.Cut(trimmed[len(Translated_):], ":")
		open := i - 1 // the `{` line
		indent := lines[open][:len(lines[open])-len(strings.TrimLeft(lines[open], " "))]
		start := open
		for start > 0 && strings.TrimSpace(lines[start-1]) != "" {
			start--
		}
		end := i
		for end < len(lines) && lines[end] != indent+"}" {
			end++
		}
		spans = append(spans, translatedSpan{start + 1, end + 1, element})
	}
	return spans
}

type translatedSpan struct {
	start, end int
	element    string
}

// Translated is one generated body.
type Translated struct {
	Lines   []string
	Rules   []string
	Attrs   body.Attrs
	Adapted []string      // mapping rules the body's row cites (R26)
	Access  []*accessNeed // R28's forwarders the body calls
}

// BodyTranslator runs the C helper's --bodies mode once per Java file and records what every derivation translated.
type BodyTranslator struct {
	Helper string
	// Verified, when set, keeps only the bodies whose element it holds (the oracle's passing set).
	Verified map[string]bool
	// Only, when set, translates only the bodies whose element it holds and refuses the rest, in the derivation's
	// fixpoint as the compile check and the oracle refuse them: the gate regenerating pipeline output.
	Only map[string]bool

	mu    sync.Mutex
	files map[string]*bodyFile
	// refused holds bodies the compile check rejected: they stay pending in later derivations.
	refused map[string]string
	// the oracle's state: what each translated body needs to be called, the replays written beside the types, and
	// the bodies whose replay passed on DMD and LDC
	info    map[string]*oracleInfo
	classes map[string]*classInfo
	hand    map[string]*oracleInfo // bodies lanes wrote in port:body regions
	// HandReport is each hand-written body's outcome: "verified", "no oracle: ...", or "oracle: <failure>".
	HandReport map[string]string
	handDone   map[string]bool
	replay     map[string]*replayText
	passed     map[string]bool
	verify     bool
	// Outcome is every body's result in the last derivation of its type: "" when translated, else the refusal.
	outcomeMu sync.Mutex
	Outcome   map[string]string
	Forms     map[string][]string // element -> rules of a translated body
	// Shape is "static" for a body the oracle can sample whatever it reads (static, sampleable parameters).
	Shape map[string]string
	// Unlock, when set, records for every refused body the callees it would need (--unlock): element -> missing
	// element ids, or nil for a body that needs more than callees.
	// DeclaredKind returns the D source of a module ("" when unknown), for value-type detection.
	DeclaredKind func(module string) string
	kinds        map[string]bool
	kindFound    map[string]bool
	batch        map[string]*Row // element -> the row a batch type's derivation gives it
	Unlock       map[string][]string
	UnlockOther  map[string]string // why an --unlock translation failed anyway
	// nullR26 are the bodies whose recorded null-String cases threw NullPointerException on Temurin: R26's
	// documented difference (a null D string is ""), so their rows cite R26
	nullR26 map[string]bool
	// NoOracle are bodies kept without a replay: element -> why the oracle can't check them
	NoOracle map[string]string
	// IR, when set, lowers every candidate body through the FIR body passes too and compares (B4, irbodies.go); it
	// changes nothing the derivation writes.
	IR *IRComparison
}

// adaptedByOracle reports whether the oracle found R26's null-String difference in a body.
func (b *BodyTranslator) adaptedByOracle(element string) bool {
	if b == nil {
		return false
	}
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.nullR26[element]
}

type bodyFile struct {
	once sync.Once
	file *body.File
	err  error
}

// NewBodyTranslator wraps a helper binary that has the --bodies mode.
func NewBodyTranslator(helper string) *BodyTranslator {
	return &BodyTranslator{Helper: helper, files: map[string]*bodyFile{}, refused: map[string]string{},
		info: map[string]*oracleInfo{}, classes: map[string]*classInfo{}, hand: map[string]*oracleInfo{},
		HandReport: map[string]string{}, handDone: map[string]bool{}, kinds: map[string]bool{}, kindFound: map[string]bool{}, batch: map[string]*Row{}, replay: map[string]*replayText{}, passed: map[string]bool{},
		Outcome: map[string]string{}, Shape: map[string]string{},
		Forms: map[string][]string{}, nullR26: map[string]bool{}, NoOracle: map[string]string{}}
}

// Supported reports whether the helper has the --bodies mode.
func (b *BodyTranslator) Supported() bool {
	cmd := exec.Command(b.Helper, "--bodies", "/dev/null")
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	_ = cmd.Run()
	return !strings.Contains(stderr.String(), "usage:")
}

func (b *BodyTranslator) file(path string) (*body.File, error) {
	b.mu.Lock()
	f := b.files[path]
	if f == nil {
		f = &bodyFile{}
		b.files[path] = f
	}
	b.mu.Unlock()
	f.once.Do(func() {
		cmd := exec.Command(b.Helper, "--bodies", path)
		var stdout, stderr bytes.Buffer
		cmd.Stdout, cmd.Stderr = &stdout, &stderr
		if err := cmd.Run(); err != nil {
			f.err = Unsupportedf("the helper cannot read the bodies: %s", strings.TrimSpace(stderr.String()))
			return
		}
		f.file, f.err = body.Parse(stdout.Bytes())
	})
	return f.file, f.err
}

// Refuse keeps a body pending from now on (the compile check rejected it).
func (b *BodyTranslator) Refuse(element, reason string) {
	b.mu.Lock()
	b.refused[element] = reason
	b.mu.Unlock()
	b.invalidate(element)
}

func (b *BodyTranslator) refusal(element string) (string, bool) {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.Only != nil && !b.Only[element] {
		return "not translated in the committed region", true
	}
	r, ok := b.refused[element]
	return r, ok
}

func (b *BodyTranslator) record(element, outcome string, rules []string) {
	b.outcomeMu.Lock()
	defer b.outcomeMu.Unlock()
	b.Outcome[element] = outcome
	if outcome == "" {
		b.Forms[element] = rules
	} else {
		delete(b.Forms, element)
	}
}

// ---- the environment of one type ----

type sibling struct {
	method  *Callable
	ctor    bool
	virtual bool // D dispatches it: inferred attributes would bind every override, so it carries none
	element string
	static  bool
	params  []body.JType
	returns body.JType
	err     error // the parameter or return type does not resolve
}

type typeEnv struct {
	u             *Universe
	ctx           *context
	names         map[string]string
	pendingFields map[string]string
	siblings      map[string][]*sibling
	available     map[string]bool
	attrs         map[string]body.Attrs
	assume        bool                   // the --unlock pass: pending fields read as missing elements
	access        map[string]*accessNeed // R28's forwarders the bodies may call, by call text
	// generics is set while the IR's bridge asks for a callee (B7): a parameter or result typed by a generic type or
	// one of the declaring type's type variables (R27) reads as an unresolved reference, not a refusal. javac's
	// typed tree types the call; the translator itself never sets it.
	generics bool
}

// memberType is a manifest member's parameter or result type (typeIn), with generics' leniency (typeEnv.generics).
func (e *typeEnv) memberType(text, from string) (body.JType, error) {
	t, err := e.typeIn(text, from)
	if err != nil && e.generics && genericText(e.u, text, from) {
		return body.JType{Kind: body.Ref, Name: body.Unknown}, nil
	}
	return t, err
}

// genericText reports whether a manifest type text is R27's: a parameterized type, a wildcard, or one of the
// declaring type's type variables (arrays of them included).
func genericText(u *Universe, text, from string) bool {
	text, _ = StripAnnotations(text)
	text = strings.TrimSuffix(strings.TrimSpace(text), "...")
	for strings.HasSuffix(text, "[]") {
		text = strings.TrimSuffix(text, "[]")
	}
	if strings.ContainsAny(text, "<?") {
		return true
	}
	for _, tp := range javaTypeParameters(u, from) {
		if tp.Name == text {
			return true
		}
	}
	return false
}

func (e *typeEnv) field(name string) (*Field, *Declarator) {
	for _, f := range e.ctx.decl.Fields {
		for i := range f.Declarators {
			if f.Declarators[i].Name == name {
				return f, &f.Declarators[i]
			}
		}
	}
	return nil, nil
}

// atomicField reports whether a field is decision 4's atomic storage in the emitted tree: a volatile instance field
// of an integral or boolean type (ProcessWord), or of a reference once ir.AtomicSlots lands ProcessSlot.
func atomicField(f *Field, d *Declarator) bool {
	return has(f.Modifiers, "volatile") && !has(f.Modifiers, "static") &&
		(ir.AtomicSlots || tables.Primitive(str(f.Type)+str(d.Dimensions)) != nil)
}

func (e *typeEnv) Field(name string) (*body.Var, error) {
	f, d := e.field(name)
	if f == nil {
		return e.inheritedField(name)
	}
	element := e.ctx.typeID + "#" + name
	if atomicField(f, d) {
		// decision 4: an atomic load or store, which only the FIR body passes lower (B46)
		return nil, body.Refuse("volatile field", "%s (B46: the FIR passes lower it)", name)
	}
	if reason, ok := e.pendingFields[element]; ok {
		if !e.assume {
			return nil, body.Refuse("pending field", "%s: %s", name, reason)
		}
		jt, _ := e.looseType(str(f.Type) + str(d.Dimensions))
		return &body.Var{D: DName(name), Type: jt, Static: has(f.Modifiers, "static"), Missing: element,
			Owner: e.ctx.typeID}, nil
	}
	jt, err := e.Type(str(f.Type) + str(d.Dimensions))
	if err != nil {
		return nil, err
	}
	if jt.Kind == body.Ref && jt.Name == "java.lang.Object" {
		jt = body.JType{Kind: body.Ref, Name: body.AnyName()} // R23: the field is declared Any
	}
	static := e.ctx.javaInterface || has(f.Modifiers, "static")
	if static {
		if name == "serialVersionUID" {
			return nil, body.Refuse("serialVersionUID", "")
		}
		return &body.Var{D: DName(name), Type: jt, Final: true, Static: true, Member: element, Owner: e.ctx.typeID}, nil
	}
	return &body.Var{D: e.names[name], Type: jt, Final: has(f.Modifiers, "final"), Member: element,
		Owner: e.ctx.typeID}, nil
}

func (e *typeEnv) StaticField(typeID, name string) (*body.Var, error) {
	if typeID == e.ctx.typeID {
		v, err := e.Field(name)
		if err == nil && !v.Static {
			return nil, body.Refuse("instance field through the type", "%s", name)
		}
		return v, err
	}
	entry, ok := e.u.Types[typeID]
	if !ok {
		return nil, body.Refuse("unpinned type", "%s", typeID)
	}
	for _, m := range entry.T.Members {
		if (m.Kind != "field" && m.Kind != "constant") || m.Name != name {
			continue
		}
		var jt body.JType
		if m.Kind == "constant" { // an enum constant: static, final, of the enum type
			jt = body.JType{Kind: body.Ref, Name: typeID}
		} else {
			if !has(m.Modifiers, "static") || !has(m.Modifiers, "final") {
				return nil, body.Refuse("mutable static of another type", "%s.%s", typeID, name)
			}
			var err error
			if jt, err = e.typeIn(str(m.Type), typeID); err != nil {
				return nil, err
			}
		}
		spelled, err := e.mapped(entry, typeID+"#"+name)
		if err != nil {
			return nil, err
		}
		return &body.Var{D: spelled, Type: jt, Final: true, Static: true, Owner: typeID}, nil
	}
	return nil, body.Refuse("unknown static field", "%s.%s", typeID, name)
}

// mapped spells a mapped member of another type in D and records its import.
func (e *typeEnv) mapped(entry *TypeEntry, element string) (string, error) {
	row := e.u.Row(entry.Project, entry.Tag, element)
	if row == nil || (row.Status != "ported" && row.Status != "adapted") || row.DName() == "" {
		// a member the same batch declares (its body derived or translated in an earlier pass) maps as it will
		// land
		batch := e.u.Bodies.batchRow(element)
		if batch == nil {
			return "", body.Refuse("unmapped callee", "%s", element)
		}
		row = batch
	}
	for _, r := range row.Rules {
		switch r {
		case "R1", "R7", "R14", "R19", "R26":
		case "R20":
			// an enum's method is a same-module free function with Java's call shape (UFCS, api-mapping.md
			// R20): spelled by its own name and imported below, as any function outside the type
		default:
			return "", body.Refuse("callee adapted by "+r, "%s", element)
		}
	}
	symbol := row.DName()
	parent := headPart(symbol)
	typeID, _, _ := strings.Cut(element, "#")
	if typeRow := MappedRow(e.u, typeID); typeRow != nil && typeRow.DName() == parent {
		spelled, name, imported := NestedRef(e.u, typeID, typeRow)
		e.ctx.scope.Used.Set(name, imported)
		return spelled + "." + lastPart(symbol), nil
	}
	e.ctx.scope.Used.Set(lastPart(symbol), symbol)
	return lastPart(symbol), nil
}

func (e *typeEnv) TypeName(name string) (string, bool) {
	if strings.ContainsAny(name, "<[ ") {
		return "", false
	}
	if f, _ := e.field(name); f != nil {
		return "", false // a variable shadows a type of the same name
	}
	full, err := e.ctx.scope.Resolve(name)
	if err != nil {
		return "", false
	}
	return full, true
}

func (e *typeEnv) Type(text string) (body.JType, error) {
	return e.typeIn(text, "")
}

// typeIn resolves a type's text; from is the type id whose source wrote it ("" for the class being translated).
func (e *typeEnv) typeIn(text, from string) (body.JType, error) {
	text, _ = StripAnnotations(text)
	text = strings.TrimSpace(text)
	if strings.HasSuffix(text, "[]") {
		inner, err := e.typeIn(text[:len(text)-2], from)
		if err != nil {
			return body.JType{}, err
		}
		return body.JType{Kind: body.Array, Elem: &inner}, nil
	}
	if t, ok := body.ParsePrimitive(text); ok {
		return t, nil
	}
	if strings.ContainsAny(text, "<?") || strings.HasSuffix(text, "...") {
		return body.JType{}, body.Refuse("generic type", "%s", text)
	}
	var full string
	if from == "" {
		if e.ctx.scope.TypeVariables[text] {
			return body.JType{}, body.Refuse("type variable", "%s", text)
		}
		f, err := e.ctx.scope.Resolve(text)
		if err != nil {
			return body.JType{}, body.Refuse("unresolved type", "%s", text)
		}
		full = f
	} else {
		// a manifest type text: simple names of java.lang or the declaring package, or qualified
		var ok bool
		full, ok = e.manifestType(text, from)
		if !ok {
			return body.JType{}, body.Refuse("unresolved type", "%s", text)
		}
	}
	if full == "java.lang.String" {
		return body.TString, nil
	}
	return body.JType{Kind: body.Ref, Name: full}, nil
}

func (e *typeEnv) manifestType(text, from string) (string, bool) {
	if _, ok := e.u.Types[text]; ok {
		return text, true
	}
	// javac's resolution of the declaring source's names, when its typed tree is at hand: its imports decide, not
	// the declaring package (KeyStoreSpi's Certificate is java.security.cert.Certificate, not the deprecated
	// java.security.Certificate)
	if q, known := e.u.Jtree.Resolve(e.u, from, text); known {
		if _, ok := e.u.Types[q]; ok || q == "java.lang.String" || q == "java.lang.Object" {
			return q, true
		}
		return "", false
	}
	pkg := ""
	if entry, ok := e.u.Types[from]; ok {
		pkg = str(entry.T.Package)
	}
	for _, c := range []string{"java.lang." + text, pkg + "." + text, from + "." + text} {
		if _, ok := e.u.Types[c]; ok {
			return c, true
		}
	}
	if text == "String" || text == "Object" {
		return "java.lang." + text, true
	}
	return "", false
}

func (e *typeEnv) D(t body.JType) (string, error) {
	switch t.Kind {
	case body.Prim:
		return body.PrimD(t.Name), nil
	case body.Str:
		return "string", nil
	case body.Array:
		inner, err := e.D(*t.Elem)
		if err != nil {
			return "", err
		}
		return inner + "[]", nil
	case body.Ref:
		if t.Name == "java.lang.Object" {
			return "", body.Refuse("Object local", "R23 Any")
		}
		rules := Rules{}
		d, err := DType(t.Name, false, e.ctx.scope, rules, false, true)
		if err != nil {
			return "", body.Refuse("unmapped type", "%s", err.Error())
		}
		if len(rules) > 0 {
			return "", body.Refuse("adapted type", "%s", t.Name)
		}
		return d, nil
	}
	return "", body.Refuse("type", "%s", t)
}

func (e *typeEnv) Methods(typeID, name string, static bool) ([]*body.Callee, error) {
	if typeID == "" || typeID == e.ctx.typeID {
		var out []*body.Callee
		for _, s := range e.siblings[name] {
			if s.ctor || (typeID != "" && static && !s.static) {
				continue
			}
			c := &body.Callee{D: DName(name), Params: s.params, Returns: s.returns, Static: s.static,
				Member: s.element, Element: s.element, Attrs: e.attrs[s.element],
				Varargs: s.method != nil && variadic(s.method)}
			if s.err != nil {
				c.Unmapped, c.Member = s.err.Error(), ""
			}
			out = append(out, c)
		}
		// inherited overloads take part too (B30), through the pinned supertypes; an overridden one is the class's
		seen := map[string]bool{}
		for _, s := range e.siblings[name] {
			if s.method != nil {
				seen[Signature(s.method)] = true
			}
		}
		if typeID == "" && name != "<init>" {
			supers := e.supertypes(e.ctx.typeID, false)
			for _, owner := range supers[1:] {
				entry := e.u.Types[owner]
				for _, m := range entry.T.Members {
					if m.Kind != "method" || m.Name != name || seen[str(m.Signature)] ||
						str(m.Visibility) == "private" {
						continue
					}
					seen[str(m.Signature)] = true
					c := e.callee(entry, owner, m, has(m.Modifiers, "static"))
					if c.Unmapped == "" {
						c.D = lastPart(c.D) // inherited: named unqualified in the class
					}
					c.Inherited = true
					out = append(out, c)
				}
			}
		}
		if len(out) == 0 {
			return nil, body.Refuse("inherited or outer method", "%s", name)
		}
		return out, nil
	}
	if _, ok := e.u.Types[typeID]; !ok {
		return nil, body.Refuse("unpinned type", "%s", typeID)
	}
	var out []*body.Callee
	seen := map[string]bool{}
	for _, owner := range e.supertypes(typeID, static) {
		entry := e.u.Types[owner]
		for _, m := range entry.T.Members {
			if m.Kind != "method" || m.Name != name || has(m.Modifiers, "static") != static || seen[str(m.Signature)] {
				continue
			}
			seen[str(m.Signature)] = true
			out = append(out, e.callee(entry, owner, m, static))
		}
	}
	if len(out) == 0 {
		return nil, body.Refuse("unknown method", "%s.%s", typeID, name)
	}
	return out, nil
}

// supertypes is a type and, for instance members, every pinned supertype, nearest first.
func (e *typeEnv) supertypes(typeID string, static bool) []string {
	out := []string{typeID}
	if static {
		return out
	}
	seen := map[string]bool{typeID: true}
	for i := 0; i < len(out); i++ {
		for _, ext := range e.u.Types[out[i]].T.Extends {
			// the manifest spells a supertype as its source does (`Reader`, `Collection<E>`): resolve it from the
			// declaring type, as javac did
			id, _, _ := strings.Cut(ext, "<")
			id, ok := e.manifestType(strings.TrimSpace(id), out[i])
			if _, pinned := e.u.Types[id]; ok && pinned && !seen[id] {
				seen[id] = true
				out = append(out, id)
			}
		}
	}
	return out
}

// callee is one manifest method of owner as the translator sees it: typed, and spelled in D when it is mapped.
func (e *typeEnv) callee(entry *TypeEntry, typeID string, m Member, static bool) *body.Callee {
	{
		c := &body.Callee{Static: static, Element: typeID + "#" + str(m.Signature)}
		if len(m.TypeParameters) > 0 {
			c.Unmapped = "a generic callee"
		}
		ret, err := e.memberType(str(m.Type), typeID)
		if err != nil {
			ret = body.JType{Kind: body.Ref, Name: body.Unknown}
			if c.Unmapped == "" {
				c.Unmapped = err.Error()
			}
		}
		c.Returns = ret
		for _, p := range m.Parameters {
			text := strings.TrimSpace(p)
			if i := strings.LastIndex(text, " "); i >= 0 {
				text = text[:i]
			}
			if strings.HasSuffix(text, "...") {
				c.Varargs = true
			}
			pt, err := e.memberType(text, typeID)
			if err != nil {
				pt = body.JType{Kind: body.Ref, Name: body.Unknown}
				if c.Unmapped == "" {
					c.Unmapped = err.Error()
				}
			}
			c.Params = append(c.Params, pt)
		}
		if c.Unmapped == "" {
			spelled, err := e.mapped(entry, typeID+"#"+str(m.Signature))
			if err != nil {
				c.Unmapped = err.Error()
			}
			if !static {
				spelled = lastPart(spelled) // called through the receiver
			}
			c.D = spelled
			if need := e.protectedAccess(typeID, m, c); need != nil { // R28
				c.Access = need.call()
				if e.access == nil {
					e.access = map[string]*accessNeed{}
				}
				e.access[need.call()+"("+strings.Join(need.params, ",")+")"] = need
			}
		}
		return c
	}
}

func (e *typeEnv) ValueType(typeID string) bool {
	plan := e.u.Plans[typeID]
	if plan != nil && tables.ValueKind(plan.kind()) {
		return true
	}
	row := MappedRow(e.u, typeID)
	b := e.u.Bodies
	if row != nil && row.DName() != "" && b != nil && b.DeclaredKind != nil {
		if value, found := b.declaredKind(b.DeclaredKind, row.DName()); found {
			return value
		}
	}
	return javaValueEnum(e.u, typeID)
}

// javaValueEnum reports whether a Java enum the tree doesn't declare yet becomes a D value type: a D enum (R15's
// constants-only and R20 cases, R18's option values) or an R15 struct. Only R18's singleton strategy enum that
// implements an interface is a class.
func javaValueEnum(u *Universe, typeID string) bool {
	entry, ok := u.Types[typeID]
	if !ok || entry.T.Kind != "enum" {
		return false
	}
	return len(entry.T.Extends) == 0 || len(enumConstants(u, typeID)) > 1
}

var valueDeclRe = regexp.MustCompile(`(?m)^\s*(?:(?:public|private|package|protected|final|static)\s+)*(struct|enum|class|interface|union)\s+(\w+)\b`)

// valueKind reports whether the D declaration of a symbol is a struct, enum or union, reading its module's source
// once (DeclaredKind finds the text of a module).
func (b *BodyTranslator) valueKind(source func(module string) string, symbol string) bool {
	value, _ := b.declaredKind(source, symbol)
	return value
}

// declaredKind is valueKind, and whether the tree declares the symbol at all.
func (b *BodyTranslator) declaredKind(source func(module string) string, symbol string) (bool, bool) {
	b.mu.Lock()
	if v, ok := b.kinds[symbol]; ok {
		f := b.kindFound[symbol]
		b.mu.Unlock()
		return v, f
	}
	b.mu.Unlock()
	name := lastPart(symbol)
	value, found := false, false
	for _, module := range []string{headPart(symbol), symbol} {
		for _, m := range valueDeclRe.FindAllStringSubmatch(source(module), -1) {
			if m[2] == name {
				value, found = m[1] == "struct" || m[1] == "enum" || m[1] == "union", true
			}
		}
	}
	b.mu.Lock()
	b.kinds[symbol], b.kindFound[symbol] = value, found
	b.mu.Unlock()
	return value, found
}

func (e *typeEnv) NullCheck() (string, string) {
	h := tables.HelperOf("throwNullPointerException")
	return h.Module, h.Function
}

func (e *typeEnv) Constructors(typeID string) ([]*body.Callee, error) {
	entry, ok := e.u.Types[typeID]
	if !ok {
		return nil, body.Refuse("unpinned type", "%s", typeID)
	}
	row := MappedRow(e.u, typeID)
	var out []*body.Callee
	for _, m := range entry.T.Members {
		if m.Kind != "constructor" {
			continue
		}
		c := &body.Callee{Ctor: true, Returns: body.JType{Kind: body.Ref, Name: typeID},
			Element: typeID + "#" + str(m.Signature)}
		if row == nil || row.DName() == "" {
			c.Unmapped = "unmapped type " + typeID
		}
		for _, p := range m.Parameters {
			text := strings.TrimSpace(p)
			if i := strings.LastIndex(text, " "); i >= 0 {
				text = text[:i]
			}
			if strings.HasSuffix(text, "...") {
				c.Varargs = true
			}
			pt, err := e.memberType(text, typeID)
			if err != nil {
				pt = body.JType{Kind: body.Ref, Name: body.Unknown}
				if c.Unmapped == "" {
					c.Unmapped = err.Error()
				}
			}
			c.Params = append(c.Params, pt)
		}
		if c.Unmapped == "" {
			r := e.u.Row(entry.Project, entry.Tag, typeID+"#"+str(m.Signature))
			if r == nil || (r.Status != "ported" && r.Status != "adapted") {
				// the batch fixpoint: a constructor another type of the same batch declares (derived in an earlier
				// pass) is called as it will land, as mapped does for methods
				r = e.u.Bodies.batchRow(typeID + "#" + str(m.Signature))
			}
			if r == nil || (r.Status != "ported" && r.Status != "adapted") {
				c.Unmapped = "unmapped constructor " + typeID + "#" + str(m.Signature)
			}
			for _, rule := range r.rulesOrNil() {
				if rule != "R26" && rule != "R1" {
					c.Unmapped = "constructor adapted by " + rule
				}
			}
		}
		if row != nil {
			c.D, _, _ = NestedRef(e.u, typeID, row)
		}
		if Throwable(e.u, typeID) || tables.Druntime(typeID) != "" {
			// R8's message constructors are `pure nothrow` in every Flint exception family
			stringsOnly := true
			for _, p := range c.Params {
				stringsOnly = stringsOnly && p.Kind == body.Str
			}
			c.Attrs = body.Attrs{Pure: stringsOnly, Nothrow: stringsOnly}
		}
		out = append(out, c)
	}
	if len(out) == 0 {
		return nil, body.Refuse("no constructor", "%s", typeID)
	}
	if row != nil && row.DName() != "" {
		_, name, imported := NestedRef(e.u, typeID, row)
		e.ctx.scope.Used.Set(name, imported)
	}
	return out, nil
}

func (r *Row) rulesOrNil() []string {
	if r == nil {
		return nil
	}
	return r.Rules
}

func (e *typeEnv) Import(module, name string) { e.ctx.scope.Used.Set(name, module+"."+name) }

func variadic(m *Callable) bool {
	for _, p := range m.Parameters {
		if p.Variadic {
			return true
		}
	}
	return false
}

// ---- the fixpoint ----

// translateBodies is every body of the type the rules translate, given the members that are declared whatever
// their bodies (declared) and the D field names. It returns element -> translation.
func (b *BodyTranslator) translateBodies(ctx *context, names map[string]string, pendingFields map[string]string,
	declared map[string]bool, candidates []*sibling) map[string]*Translated {
	path, _, err := ctx.u.Source(ctx.item.Project, ctx.item.Tag, ctx.item.Type)
	if err != nil {
		return nil
	}
	file, err := b.file(path)
	if err != nil {
		for _, c := range candidates {
			b.record(c.element, "helper: "+err.Error(), nil)
		}
		return nil
	}
	env := &typeEnv{u: ctx.u, ctx: ctx, names: names, pendingFields: pendingFields, siblings: map[string][]*sibling{},
		available: map[string]bool{}, attrs: map[string]body.Attrs{}}
	for _, m := range ctx.decl.Methods {
		s := &sibling{method: m, element: ctx.typeID + "#" + Signature(m), static: has(m.Modifiers, "static"),
			virtual: virtualIn(ctx, m)}
		s.returns, s.err = env.looseType(str(m.Type) + str(m.Dimensions))
		for _, p := range m.Parameters {
			pt, err := env.looseType(p.TypeText())
			if p.Variadic && err == nil {
				// a varargs parameter is an array inside the member and to a caller that passes one (javac:
				// String... is String[]); callees carry Varargs for the other form
				pt = body.JType{Kind: body.Array, Elem: &pt}
			}
			if s.err == nil {
				s.err = err
			}
			s.params = append(s.params, pt)
		}
		if str(m.TypeParameters) != "" {
			s.err = body.Refuse("generic sibling", "%s", m.Name)
		}
		env.siblings[m.Name] = append(env.siblings[m.Name], s)
	}
	for _, c := range ctx.decl.Constructors {
		s := &sibling{method: c, ctor: true, element: ctx.typeID + "#" + ctorSignature(c), returns: body.TVoid}
		for _, p := range c.Parameters {
			pt, err := env.looseType(p.TypeText())
			if p.Variadic && err == nil {
				// a varargs parameter is an array inside the member and to a caller that passes one (javac:
				// String... is String[]); callees carry Varargs for the other form
				pt = body.JType{Kind: body.Array, Elem: &pt}
			}
			if s.err == nil {
				s.err = err
			}
			s.params = append(s.params, pt)
		}
		env.siblings["<init>"] = append(env.siblings["<init>"], s)
	}
	for el := range declared {
		env.available[el] = true
	}
	// every field the skeleton declares (those not pending): a body may read and write it
	for _, f := range ctx.decl.Fields {
		for _, d := range f.Declarators {
			if el := ctx.typeID + "#" + d.Name; pendingFields[el] == "" {
				env.available[el] = true
			}
		}
	}
	results := map[string]*body.Result{}
	refusals := map[string]string{}
	for _, c := range candidates {
		if c.err != nil {
			refusals[c.element] = c.err.Error()
			continue
		}
		if reason, ok := b.refusal(c.element); ok {
			refusals[c.element] = reason
			continue
		}
		results[c.element] = nil
		env.attrs[c.element] = body.All // optimistic: the greatest fixpoint
		if c.virtual {
			env.attrs[c.element] = body.Attrs{}
		}
		env.available[c.element] = true
	}
	for round := 0; round < 32; round++ {
		changed := false
		for _, c := range candidates {
			if _, live := results[c.element]; !live {
				continue
			}
			ast := file.Find(c.line(), c.name())
			if ast == nil {
				refusals[c.element] = "no body in the helper's output"
				delete(results, c.element)
				env.available[c.element] = false
				changed = true
				continue
			}
			params := make([]body.Param, len(c.params))
			for i, p := range c.method.Parameters {
				params[i] = body.Param{Name: p.Name, D: DName(p.Name), Type: c.params[i]}
				if !c.ctor && Signature(c.method) == "equals(Object)" {
					params[i].D = "other" // R11's declaration names it
				}
			}
			var check body.Checker
			var types body.Typed
			if ctx.u.Jtree != nil {
				if jc := ctx.u.Jtree.Body(path, c.element, ctx.typeID, c.line(), c.name(), ast); jc != nil {
					check = jc
					if ctx.u.Jtree.Typed {
						types = jc.Types()
					}
				}
			}
			res, err := body.Translate(env, ast, body.Member{Params: params, Returns: c.returns, Static: c.static,
				Ctor: c.ctor, This: ctx.typeID, Synchronized: has(c.method.Modifiers, "synchronized"), Check: check,
				Types: types})
			if err == nil && c.ctor && ctx.throwable && !hasRule(res.Rules, body.B23) {
				err = body.Refuse("Throwable constructor without this(...) or super(...)", "R8's file and line")
			}
			if err == nil {
				for _, ref := range res.Refs {
					if !env.available[ref] {
						err = body.Refuse("calls a pending member", "%s", ref)
						break
					}
				}
			}
			if err == nil {
				var lines []string
				if lines, err = formatFitted(ctx.u.Root, res.Lines); err == nil {
					res.Lines = lines
				}
			}
			if err != nil {
				refusals[c.element] = err.Error()
				delete(results, c.element)
				env.available[c.element] = false
				changed = true
				continue
			}
			if c.virtual {
				res.Attrs = body.Attrs{}
			}
			if env.attrs[c.element] != res.Attrs {
				env.attrs[c.element] = res.Attrs
				changed = true
			}
			results[c.element] = res
		}
		if !changed {
			break
		}
	}
	if b.Unlock != nil {
		b.unlockPass(env, file, candidates, results, refusals)
	}
	if b.IR != nil {
		for _, c := range candidates {
			_, forced := b.refusal(c.element) // a compile or oracle failure of an earlier pass: never adopted again
			if adopt := b.IR.compare(env, c, results[c.element], refusals[c.element], !forced); adopt != nil {
				results[c.element] = adopt // --ir-adopt: the IR's body, for the oracle to verify
				delete(refusals, c.element)
			}
		}
	}
	out := map[string]*Translated{}
	elements := make([]string, 0, len(candidates))
	bySibling := map[string]*sibling{}
	for _, c := range candidates {
		elements = append(elements, c.element)
		bySibling[c.element] = c
	}
	sort.Strings(elements)
	for _, el := range elements {
		b.noteShape(bySibling[el])
		if res, ok := results[el]; ok && res != nil {
			if b.Verified != nil && !b.Verified[el] {
				b.record(el, "not oracle-verified", nil)
				continue
			}
			out[el] = &Translated{Lines: res.Lines, Rules: res.Rules, Attrs: res.Attrs, Adapted: res.Adapted}
			text := strings.Join(res.Lines, "\n")
			accessed := map[string]bool{}
			for _, a := range res.Accessed {
				accessed[a] = true
			}
			for _, need := range env.access {
				// the overloads the body resolved to, not every overload of the forwarded name (a resolved
				// AlgorithmParameterSpec overload would otherwise forward beside the byte[] one the body calls)
				if accessed[need.element] && strings.Contains(text, need.call()+"(") {
					out[el].Access = append(out[el].Access, need)
				}
			}
			b.remember(ctx, bySibling[el], res, file)
			b.record(el, "", res.Rules)
		} else if reason, ok := refusals[el]; ok {
			b.record(el, reason, nil)
		}
	}
	return out
}

func (s *sibling) line() int {
	return s.method.Line
}

func (s *sibling) name() string {
	return s.method.Name
}

// withAttrs adds a translated body's attributes to a plan's per-member extras.
func withAttrs(extra []string, a body.Attrs) []string {
	out := append([]string(nil), extra...)
	for _, w := range strings.Fields(a.AttrText()) {
		if !has(out, w) {
			out = append(out, w)
		}
	}
	return out
}

// derive picks the type's bodies to translate (members that derive whole but whose body would be a placeholder)
// and those declared whatever their body, then runs the fixpoint.
func (b *BodyTranslator) derive(ctx *context, plan *Plan, names map[string]string, fieldPending []pendingEntry,
	computed bool) map[string]*Translated {
	pending := map[string]string{}
	for _, p := range fieldPending {
		pending[p.element] = p.reason
	}
	probe := *ctx
	probe.strip, probe.defaults, probe.generated = false, nil, nil
	saved := ctx.scope.Used.clone()
	declared := map[string]bool{}
	var candidates, hand []*sibling
	env := &typeEnv{u: ctx.u, ctx: ctx}
	plain := func(text string, nullable bool) error {
		rules := Rules{}
		if _, err := DType(text, nullable, ctx.scope, rules, false, true); err != nil {
			return err
		}
		for r := range rules {
			if r != "R14" {
				return body.Refuse("adapted signature type", "%s (%s)", text, r)
			}
		}
		return nil
	}
	typed := func(s *sibling, m *Callable, returns string) {
		if !s.ctor && Signature(m) == "equals(Object)" {
			// R11: `bool equals(Object other)` takes D's Object, not R23's Any
			s.returns, s.params = body.TBoolean, []body.JType{{Kind: body.Ref, Name: "java.lang.Object"}}
			return
		}
		if returns != "" && returns != "void" {
			s.err = plain(returns, nullableDecl(m.Annotations, str(m.Type)))
			if s.err == nil {
				s.returns, s.err = env.Type(returns)
			}
		} else {
			s.returns = body.TVoid
		}
		for _, p := range m.Parameters {
			if s.err != nil {
				return
			}
			if p.Variadic {
				s.err = body.Refuse("varargs member", "")
				return
			}
			stripped, nullable := StripAnnotations(p.TypeText())
			if s.err = plain(stripped, nullable); s.err != nil {
				return
			}
			var pt body.JType
			pt, s.err = env.Type(p.TypeText())
			s.params = append(s.params, pt)
		}
	}
	for _, m := range ctx.decl.Methods {
		element := ctx.typeID + "#" + Signature(m)
		text, err := deriveMethod(m, &probe, plan)
		if err != nil {
			continue
		}
		if !text.pending {
			declared[element] = true
			if _, filled := ctx.filled[element]; filled {
				s := &sibling{method: m, element: element, static: has(m.Modifiers, "static")}
				typed(s, m, str(m.Type)+str(m.Dimensions))
				hand = append(hand, s)
			}
			continue
		}
		if plan.Methods != nil && len(plan.Methods[Signature(m)]) > 0 {
			continue // a plan that chose attributes keeps a hand body
		}
		if text.inherited {
			continue // the D base's types (ubyte for byte): the Java body's arithmetic would change sign
		}
		s := &sibling{method: m, element: element, static: has(m.Modifiers, "static"), virtual: virtualIn(ctx, m)}
		typed(s, m, str(m.Type)+str(m.Dimensions))
		candidates = append(candidates, s)
	}
	for _, c := range ctx.decl.Constructors {
		text, element, err := deriveConstructor(c, &probe, names, computed)
		if err != nil {
			continue
		}
		if !text.pending {
			declared[element] = true
			if _, filled := ctx.filled[element]; filled {
				s := &sibling{method: c, ctor: true, element: element, returns: body.TVoid}
				typed(s, c, "")
				hand = append(hand, s)
			}
			continue
		}
		if computed {
			continue // field initializers and initializer blocks run in Java's constructors: no rule writes them yet
		}
		s := &sibling{method: c, ctor: true, element: element, returns: body.TVoid}
		typed(s, c, "")
		candidates = append(candidates, s)
	}
	b.noteClass(ctx, env)
	b.rememberHand(ctx, hand)
	ctx.scope.Used = saved
	if len(candidates) == 0 {
		return nil
	}
	return b.translateBodies(ctx, names, pending, declared, candidates)
}

// virtualIn reports whether D dispatches a method of the class: not static, private, package or final, in a class
// that is not final.
func virtualIn(ctx *context, m *Callable) bool {
	if has(m.Modifiers, "static") || has(m.Modifiers, "final") || ctx.finalClass {
		return false
	}
	v := visibilityOf(m.Modifiers, ctx.iface)
	return v == "public" || v == "protected"
}

// dfmt lays generated D text out as the quality check's pinned dfmt does (`dfmt --config <checkout>`), so a
// generated body or replay is already the formatter's fixed point. Results are cached by text.
type dfmt struct {
	mu    sync.Mutex
	cache map[string]string
}

var formatter = &dfmt{cache: map[string]string{}}

func (f *dfmt) run(root, text string) (string, error) {
	f.mu.Lock()
	if out, ok := f.cache[text]; ok {
		f.mu.Unlock()
		return out, nil
	}
	f.mu.Unlock()
	cmd := exec.Command(filepath.Join(root, ".tools", "bin", "dfmt"), "--config", root)
	cmd.Stdin = strings.NewReader(text)
	var stdout, stderr bytes.Buffer
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	if err := cmd.Run(); err != nil {
		return "", fmt.Errorf("dfmt: %v: %s", err, strings.TrimSpace(stderr.String()))
	}
	out := stdout.String()
	f.mu.Lock()
	f.cache[text] = out
	f.mu.Unlock()
	return out, nil
}

// formatBody lays a translated body out at a top-level class method's depth and returns it unindented again.
func formatBody(root string, lines []string) ([]string, error) {
	const indent = "        "
	var b strings.Builder
	b.WriteString("module flint_porter_format;\n\nclass C\n{\n    void f()\n    {\n")
	for _, l := range lines {
		b.WriteString(indent + l + "\n")
	}
	b.WriteString("    }\n}\n")
	out, err := formatter.run(root, b.String())
	if err != nil {
		return nil, err
	}
	all := strings.Split(out, "\n")
	start, end := -1, -1
	for i, l := range all {
		if l == "    {" && start < 0 {
			start = i + 1
		}
		if l == "    }" {
			end = i
		}
	}
	if start < 0 || end < start {
		return nil, fmt.Errorf("dfmt: unexpected layout")
	}
	var formatted []string
	for _, l := range all[start:end] {
		if l != "" && !strings.HasPrefix(l, indent) {
			return nil, fmt.Errorf("dfmt: a line left the body's depth")
		}
		formatted = append(formatted, strings.TrimPrefix(l, indent))
	}
	return formatted, nil
}

// formatFitted is formatBody for a translated body whose lines must stay within D-Scanner's 120 columns: where dfmt
// leaves a line over the limit, the body's long string literals are split with `~` (a form dfmt wraps) and it is
// laid out again; a body that still has a long line is refused.
func formatFitted(root string, lines []string) ([]string, error) {
	out, err := formatBody(root, lines)
	if err != nil || !tooLong(out) {
		return out, err
	}
	split := make([]string, len(lines))
	for i, l := range lines {
		split[i] = body.SplitLongStrings(l, 60)
	}
	if out, err = formatBody(root, split); err != nil || !tooLong(out) {
		return out, err
	}
	long := ""
	for _, l := range out {
		if len(body.LongLines("        "+l)) > 0 {
			long = strings.TrimSpace(l)
			break
		}
	}
	return nil, body.Refuse("line layout", "dfmt leaves a line over %d columns: %s", body.LineLimit, head(long, 60))
}

// tooLong reports whether a body laid out at a top-level class method's depth has a code line over the limit.
func tooLong(lines []string) bool {
	return len(body.LongLines(Indented("        "+strings.Join(lines, "\n"), "        "))) > 0
}

// formatTop lays a top-level declaration (a replay unittest) out as dfmt does.
func formatTop(root, text string) (string, error) {
	const head = "module flint_porter_format;\n\n"
	in := head + text + "\n"
	// dfmt isn't always its own fixed point (a wrapped array literal's continuation indent moves on a second run), so
	// it runs until the text stops changing, as the quality gate's dfmt check reads it
	for pass := 0; pass < 3; pass++ {
		out, err := formatter.run(root, in)
		if err != nil {
			return "", err
		}
		if !strings.HasPrefix(out, head) {
			return "", fmt.Errorf("dfmt: unexpected layout")
		}
		if out == in {
			break
		}
		in = out
	}
	return strings.TrimSuffix(in[len(head):], "\n"), nil
}

func (b *BodyTranslator) noteShape(s *sibling) {
	if s == nil || s.err != nil {
		return
	}
	shape := "instance"
	if s.ctor {
		shape = "constructor"
	} else if s.static {
		shape = "static"
		for _, p := range s.params {
			if !body.Sampleable(p) {
				shape = "static-unsampled"
			}
		}
	}
	b.outcomeMu.Lock()
	b.Shape[s.element] = shape
	b.outcomeMu.Unlock()
}

func hasRule(rules []string, rule string) bool {
	for _, r := range rules {
		if r == rule {
			return true
		}
	}
	return false
}

func (e *typeEnv) Delegations(self bool) ([]*body.Callee, func([]string) ([]string, error), error) {
	var complete func([]string) ([]string, error)
	if self {
		var out []*body.Callee
		for _, s := range e.siblings["<init>"] {
			c := &body.Callee{D: "this", Params: s.params, Returns: body.TVoid, Ctor: true, Member: s.element,
				Element: s.element, Attrs: e.attrs[s.element], Varargs: s.method != nil && variadic(s.method)}
			if s.err != nil {
				c.Unmapped, c.Member = s.err.Error(), ""
			}
			out = append(out, c)
		}
		if e.ctx.throwable {
			complete = func(args []string) ([]string, error) {
				if len(args) == 0 {
					return []string{"line", "file"}, nil // R8's no-argument constructor (r8Default)
				}
				return append(args, "file", "line"), nil
			}
		}
		return out, complete, nil
	}
	base := ParentOf(e.u, e.ctx.typeID)
	if base == "" {
		return []*body.Callee{{D: "super", Returns: body.TVoid, Ctor: true, Attrs: body.All}}, nil, nil
	}
	callees, err := e.Constructors(base)
	if err != nil {
		return nil, nil, err
	}
	for _, c := range callees {
		c.D = "super"
	}
	if e.ctx.throwable {
		overloads := e.ctx.baseOverloads
		complete = func(args []string) ([]string, error) {
			out, err := SuperArguments(args, overloads)
			if err != nil {
				return nil, body.Refuse("super(...) of a Throwable", "%s", err.Error())
			}
			return out, nil
		}
	}
	return callees, complete, nil
}

// looseType is Type, with an unresolvable type as body.Unknown so overload resolution still sees the arity.
func (e *typeEnv) looseType(text string) (body.JType, error) {
	t, err := e.Type(text)
	if err != nil {
		return body.JType{Kind: body.Ref, Name: body.Unknown}, err
	}
	return t, nil
}

// unlockPass translates every refused body again assuming its missing callees and pending fields exist, and
// records what it would need (Unlock). Members of the class that are themselves pending count as missing.
func (b *BodyTranslator) unlockPass(env *typeEnv, file *body.File, candidates []*sibling,
	results map[string]*body.Result, refusals map[string]string) {
	env.assume = true
	defer func() { env.assume = false }()
	for _, c := range candidates {
		if res, ok := results[c.element]; ok && res != nil {
			continue
		}
		var need []string
		ok := false
		if c.err != nil {
			b.outcomeMu.Lock()
			b.UnlockOther[c.element] = "signature: " + c.err.Error()
			b.outcomeMu.Unlock()
		}
		if c.err == nil {
			if ast := file.Find(c.line(), c.name()); ast != nil {
				params := make([]body.Param, len(c.params))
				for i, p := range c.method.Parameters {
					params[i] = body.Param{Name: p.Name, D: DName(p.Name), Type: c.params[i]}
					if !c.ctor && Signature(c.method) == "equals(Object)" {
						params[i].D = "other"
					}
				}
				res, err := body.Translate(env, ast, body.Member{Params: params, Returns: c.returns, Static: c.static,
					Ctor: c.ctor, This: env.ctx.typeID, Synchronized: has(c.method.Modifiers, "synchronized"),
					Assume: true})
				if err != nil {
					b.outcomeMu.Lock()
					b.UnlockOther[c.element] = err.Error()
					b.outcomeMu.Unlock()
				}
				if err == nil {
					ok = true
					seen := map[string]bool{}
					for _, m := range res.Missing {
						seen[m] = true
					}
					for _, r := range res.Refs {
						if !env.available[r] && r != c.element {
							seen[r] = true
						}
					}
					for m := range seen {
						need = append(need, m)
					}
					sort.Strings(need)
				}
			}
		}
		b.outcomeMu.Lock()
		if ok {
			b.Unlock[c.element] = need
		} else {
			b.Unlock[c.element] = nil
		}
		b.outcomeMu.Unlock()
	}
}

// inheritedField is B30: a public or protected field of a pinned supertype, read through its mapped D symbol (an
// R24 accessor reads the same without parentheses). It is never assignable here.
func (e *typeEnv) inheritedField(name string) (*body.Var, error) {
	supers := e.supertypes(e.ctx.typeID, false)
	for _, owner := range supers[1:] {
		entry := e.u.Types[owner]
		for _, m := range entry.T.Members {
			if m.Kind != "field" || m.Name != name || str(m.Visibility) == "private" {
				continue
			}
			element := owner + "#" + name
			jt, err := e.typeIn(str(m.Type), owner)
			if err != nil {
				jt = body.JType{Kind: body.Ref, Name: body.Unknown}
			}
			static := has(m.Modifiers, "static")
			final := has(m.Modifiers, "final")
			row := e.u.Row(entry.Project, entry.Tag, element)
			if row == nil || (row.Status != "ported" && row.Status != "adapted") || row.DName() == "" {
				// a field another batch type declares (a supertype derived in an earlier pass) maps as it will land,
				// as a member does in mapped
				if batch := e.u.Bodies.batchRow(element); batch != nil {
					row = batch
				}
			}
			if err != nil || row == nil || (row.Status != "ported" && row.Status != "adapted") || row.DName() == "" {
				if e.assume {
					return &body.Var{D: DName(name), Type: jt, Static: static, Final: true, Missing: element,
						Inherited: true, Owner: owner}, nil
				}
				return nil, body.Refuse("unmapped inherited field", "%s", element)
			}
			for _, r := range row.Rules {
				if r != "R24" && r != "R1" && r != "R14" && r != "R19" {
					return nil, body.Refuse("inherited field adapted by "+r, "%s", element)
				}
			}
			if static && !final {
				return nil, body.Refuse("mutable static of a supertype", "%s", element)
			}
			return &body.Var{D: lastPart(row.DName()), Type: jt, Static: static, Final: true, Inherited: true,
				Owner: owner}, nil
		}
	}
	return nil, body.Refuse("inherited or outer field", "%s", name)
}

// noteDeclared records the members a batch type declares in D (an emit's derivation), so other types' bodies in the
// batch can call them before their rows land.
func (b *BodyTranslator) noteDeclared(symbol string, d *Derived) {
	if symbol == "" {
		return
	}
	b.mu.Lock()
	defer b.mu.Unlock()
	for _, el := range d.RowKeys {
		if d.IsBody(el) || !strings.Contains(el, "#") {
			continue
		}
		rs := d.Rows[el]
		member := MemberSymbol(symbol, el)
		b.batch[el] = &Row{Status: rs.Status, D: &member, Rules: rs.Rules}
	}
}

// forgetDeclared drops what noteDeclared recorded of a derivation that is no longer emitted (a pulled member type
// nothing uses, transitive.go), with its nested types.
func (b *BodyTranslator) forgetDeclared(d *Derived) {
	if b == nil || d == nil {
		return
	}
	b.mu.Lock()
	defer b.mu.Unlock()
	for _, el := range d.RowKeys {
		delete(b.batch, el)
	}
}

func (b *BodyTranslator) batchRow(element string) *Row {
	if b == nil {
		return nil
	}
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.batch[element]
}

// rememberHand records the oracle's view of the bodies a lane wrote by hand in `port:body` regions, so --oracle
// records and replays them as it does translated bodies (porter-plan's JDK lane procedure).
func (b *BodyTranslator) rememberHand(ctx *context, hand []*sibling) {
	if len(hand) == 0 {
		return
	}
	path, _, err := ctx.u.Source(ctx.item.Project, ctx.item.Tag, ctx.item.Type)
	if err != nil {
		return
	}
	file, err := b.file(path)
	if err != nil {
		return
	}
	for _, s := range hand {
		ast := file.Find(s.line(), s.name())
		if ast == nil || s.err != nil {
			b.mu.Lock()
			b.hand[s.element] = &oracleInfo{element: s.element, typeID: ctx.typeID, project: ctx.item.Project,
				tag: ctx.item.Tag, hand: true, noOracle: "the signature has types the oracle can't sample"}
			b.mu.Unlock()
			continue
		}
		info := &oracleInfo{element: s.element, typeID: ctx.typeID, project: ctx.item.Project, tag: ctx.item.Tag,
			name: s.method.Name, dClass: replayClass(ctx.item), dMember: DName(s.method.Name), static: s.static,
			receiver: readsReceiver(ctx, ast), ctor: s.ctor, params: s.params, returns: s.returns,
			digest: body.SourceDigest(ast), hand: true, literals: body.Literals(ast), blocks: body.Blocking(ast), sandbox: body.Sandboxed(ast),
			names: paramNames(ctx, s)}
		b.mu.Lock()
		b.info[s.element] = info
		b.hand[s.element] = info
		b.mu.Unlock()
	}
}

// readsReceiver is a conservative scan of a Java body: whether it may read its object (this, super, an instance
// field of the class, or an unqualified call that isn't to a static method of the class).
func readsReceiver(ctx *context, ast *body.Node) bool {
	fields, statics := map[string]bool{}, map[string]bool{}
	for _, f := range ctx.decl.Fields {
		if !has(f.Modifiers, "static") && !ctx.javaInterface {
			for _, d := range f.Declarators {
				fields[d.Name] = true
			}
		}
	}
	for _, m := range ctx.decl.Methods {
		if has(m.Modifiers, "static") {
			statics[m.Name] = true
		}
	}
	reads := false
	ast.Walk(func(n *body.Node) bool {
		switch n.K {
		case "this", "super":
			reads = true
		case "identifier":
			if fields[n.Text()] {
				reads = true
			}
		case "method_invocation":
			if n.Field("object") == nil && !statics[n.Field("name").Text()] {
				reads = true
			}
		}
		return !reads
	})
	return reads
}
