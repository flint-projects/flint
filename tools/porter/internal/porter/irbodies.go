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
	"sync"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/tables"
)

// The body comparison bridge (ADR-037 Phase B, B4). Every body the body translator considers is also lowered
// through the FIR body passes (convert, operators, calls, control; ir.LowerMember) from the same javac tree, with
// the declaration facts the translator's environment gives (B3's passes will give them from the IR), printed by
// the stage-L printer and laid out by the same dfmt. The report compares the two: a body both translate must come
// out byte for byte the same, rule line included; where one refuses, the report says which form and which slice
// takes it. Nothing it does reaches the emitted tree.

// IRBodies is the comparison of one emit run.
type IRBodies struct {
	root    string
	corpus  *ir.Corpus
	byElem  map[string]irMember
	byPlace map[string]irMember // type id + "\x00" + name + "\x00" + line
	printer *Printer
	// Adopt (--ir-adopt, a measurement) emits the bodies only the IR lowers in the translator's place, so the oracle
	// verifies them; nothing it writes is committed.
	Adopt bool
	// elements are the element IDs of the symbols the corpus names (calls are keyed by them)
	elements map[string]string

	mu      sync.Mutex
	results map[string]*IRBodyResult
}

type irMember struct {
	owner, method *ir.Node
}

// IRBodyResult is one body's outcome through the translator and through the IR.
type IRBodyResult struct {
	Element string `json:"element"`
	// Translator is "" when the translator translated the body, else its refusal.
	Translator string `json:"translator"`
	// IR is "" when the FIR passes lowered the body, else the first refusal: "<form> [<slice> <rule>]: <detail>".
	IR      string `json:"ir"`
	IRSlice string `json:"irSlice,omitempty"`
	IRForm  string `json:"irForm,omitempty"`
	// Same reports a body both translate with the same lines, rules, attributes and adapted rules.
	Same bool `json:"same,omitempty"`
	// Differences of a body both translate.
	Lines        []string `json:"lines,omitempty"`
	IRLines      []string `json:"irLines,omitempty"`
	Rules        []string `json:"rules,omitempty"`
	IRRules      []string `json:"irRules,omitempty"`
	Attrs        string   `json:"attrs,omitempty"`
	IRAttrs      string   `json:"irAttrs,omitempty"`
	Adapted      []string `json:"adapted,omitempty"`
	IRAdapted    []string `json:"irAdapted,omitempty"`
	IRImports    []string `json:"irImports,omitempty"`
	MissingInFIR bool     `json:"missingInFIR,omitempty"`
	// Dropped marks a body the translator translated in a type the emit then rejected (not in the written tree).
	Dropped bool `json:"dropped,omitempty"`
	// Adopted marks a body only the IR lowers that --ir-adopt emitted in the translator's place (for the oracle).
	Adopted bool `json:"adopted,omitempty"`
	Written bool `json:"written,omitempty"`
}

// NewIRBodies loads the jtree corpus (load and world) the comparison lowers from.
func NewIRBodies(root, jtreeDir string) (*IRBodies, error) {
	inputs, err := ir.ReadJTreeDir(jtreeDir)
	if err != nil {
		return nil, err
	}
	st := &ir.State{JTree: inputs, API: filepath.Join(root, "api")}
	if _, err := ir.Default().Run(st, ir.Options{Passes: []string{ir.LoadName, ir.WorldName},
		Initial: []string{"jtree"}}); err != nil {
		return nil, err
	}
	b := &IRBodies{root: root, corpus: st.Corpus, byElem: map[string]irMember{}, byPlace: map[string]irMember{},
		printer: &Printer{Root: root}, results: map[string]*IRBodyResult{}, elements: ir.SymElements(st.Corpus)}
	var typeDecl func(t *ir.Node)
	typeDecl = func(t *ir.Node) {
		canonical := strings.ReplaceAll(strings.TrimPrefix(t.Sym, "T:"), "$", ".")
		for _, m := range t.Members {
			switch m.K {
			case "Type":
				typeDecl(m)
			case "Method":
				if m.Element != "" {
					b.byElem[m.Element] = irMember{t, m}
				}
				name := m.Name
				if m.Role == "ctor" {
					name = t.Name
					if i := strings.LastIndexAny(name, ".$"); i >= 0 {
						name = name[i+1:]
					}
				}
				b.byPlace[canonical+"\x00"+name+"\x00"+strconv.Itoa(m.Line)] = irMember{t, m}
			}
		}
	}
	for _, u := range st.Corpus.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				typeDecl(d)
			}
		}
	}
	return b, nil
}

// compare lowers one candidate through the IR and records it against the translator's outcome: res when it
// translated the body, else refusal.
func (b *IRBodies) compare(env *typeEnv, c *sibling, res *body.Result, refusal string, adoptable bool) (
	adopt *body.Result) {
	r := &IRBodyResult{Element: c.element, Translator: refusal}
	if res == nil && refusal == "" {
		r.Translator = "no outcome"
	}
	defer func() {
		b.mu.Lock()
		b.results[c.element] = r
		b.mu.Unlock()
	}()
	member, ok := b.byElem[c.element]
	if !ok {
		member, ok = b.byPlace[env.ctx.typeID+"\x00"+c.name()+"\x00"+strconv.Itoa(c.line())]
	}
	if !ok || member.method.Body == nil {
		r.MissingInFIR = true
		r.IR = "no FIR method"
		return
	}
	if c.err != nil {
		// the member's signature doesn't lower (a type variable, a generic or adapted parameter type): B3's and
		// B7's declaration passes decide it, before any body pass runs
		r.IR, r.IRForm, r.IRSlice = "signature [B3/B7]: "+c.err.Error(), "signature", "B3/B7"
		return
	}
	saved := env.ctx.scope.Used.clone()
	defer func() { env.ctx.scope.Used = saved }()
	env.ctx.scope.Used = saved.clone()
	owner := *member.owner
	owner.Imports = nil
	method := ir.CopyNode(member.method)
	names := make([]string, len(c.method.Parameters))
	for i, p := range c.method.Parameters {
		names[i] = DName(p.Name)
		if !c.ctor && Signature(c.method) == "equals(Object)" {
			names[i] = "other" // R11's declaration names it
		}
	}
	decls := &envDecls{env: env, params: names, virtual: c.virtual, elements: b.elements}
	if first := ir.LowerMember(&owner, method, decls); first != nil {
		ref := ir.RefusalOf(first)
		r.IRForm, r.IRSlice = ref.Form, ref.Slice
		r.IR = ref.Form + " [" + strings.TrimSpace(ref.Slice+" "+ref.Rule) + "]"
		if ref.Detail != "" {
			r.IR += ": " + ref.Detail
		}
		return
	}
	lines, err := b.printer.BodyLines(method)
	if err == nil {
		lines, err = formatFitted(b.root, lines)
	}
	if err != nil {
		r.IR, r.IRForm, r.IRSlice = "print: "+err.Error(), "print", "B4"
		return
	}
	rules := BodyRules(method.Body)
	attrs := strings.Join(ir.BodyAttrs(&owner, method, decls), " ")
	var adapted []string
	for _, rule := range method.Rules {
		if strings.HasPrefix(rule, "R") {
			adapted = append(adapted, rule)
		}
	}
	sort.Strings(adapted)
	r.IRImports = owner.Imports
	r.IRLines, r.IRRules, r.IRAttrs, r.IRAdapted = lines, rules, attrs, adapted
	if res != nil {
		r.Lines, r.Rules, r.Attrs, r.Adapted = res.Lines, res.Rules, res.Attrs.AttrText(), res.Adapted
	}
	if b.Adopt && adoptable && refusal != "" {
		access := false
		ir.Walk(method.Body, "", func(_ string, n *ir.Node) bool {
			access = access || n.K == "Access"
			return !access
		})
		if !access { // an R28 forwarder needs the translator's own record of it
			adopt = &body.Result{Lines: lines, Rules: rules, Adapted: adapted, Attrs: body.Attrs{
				Pure: strings.Contains(attrs, "pure"), Nothrow: strings.Contains(attrs, "nothrow"),
				NoGC: strings.Contains(attrs, "@nogc")}}
			r.Adopted = true
			defer func() {
				for _, imp := range owner.Imports {
					name, symbol, _ := strings.Cut(imp, "=")
					env.ctx.scope.Used.Set(name, symbol)
				}
			}()
		}
	}
	return adopt
}

// Emitted reads the translated bodies the emit wrote (the `// port:translated` regions of every module under dir):
// element -> the body's lines, unindented, and its rules. These are the bodies the summary counts.
func Emitted(dir string) (map[string]*IRBodyResult, error) {
	out := map[string]*IRBodyResult{}
	err := filepath.Walk(dir, func(path string, info os.FileInfo, err error) error {
		if err != nil || info.IsDir() || !strings.HasSuffix(path, ".d") {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		lines := strings.Split(string(data), "\n")
		for i, line := range lines {
			trimmed := strings.TrimSpace(line)
			if !strings.HasPrefix(trimmed, Translated_) {
				continue
			}
			indent := line[:len(line)-len(strings.TrimLeft(line, " "))]
			element, rules, _ := strings.Cut(trimmed[len(Translated_):], ":")
			r := &IRBodyResult{Element: element, Rules: strings.Fields(rules)}
			for _, l := range lines[i+1:] {
				if l != "" && !strings.HasPrefix(l, indent) {
					break // the closing brace, one level out
				}
				r.Lines = append(r.Lines, strings.TrimPrefix(l, indent))
			}
			out[element] = r
		}
		return nil
	})
	return out, err
}

// BodyLines prints a lowered method's body statements, unindented, one line per D line.
func (p *Printer) BodyLines(m *ir.Node) (lines []string, err error) {
	defer catchPrint(&err)
	if m.Body == nil || m.Body.K != "Block" {
		return nil, fmt.Errorf("%s: no lowered block", m.Element)
	}
	scope := (*locals)(nil).method(m)
	text := p.statements(m.Body, scope, "")
	if text == "" {
		return nil, nil
	}
	return strings.Split(strings.TrimSuffix(text, "\n"), "\n"), nil
}

// IRBodiesReport is the comparison's report: flint.fir-bodies/1.
type IRBodiesReport struct {
	Schema string `json:"schema"`
	// Bodies the translator translated, and of those the IR lowered the same, lowered differently, or refused.
	Translated int `json:"translated"`
	Same       int `json:"same"`
	Different  int `json:"different"`
	IRRefused  int `json:"irRefused"`
	// IRAdded are bodies only the IR lowers (the translator refused them).
	IRAdded  int `json:"irAdded"`
	Refused  int `json:"refused"`
	NotInFIR int `json:"notInFIR"`
	// Dropped are bodies translated in types the emit rejected; of those, the IR's lines are the same, or it refused.
	Dropped          int `json:"dropped"`
	DroppedSame      int `json:"droppedSame"`
	DroppedIRRefused int `json:"droppedIRRefused"`
	// AdoptedWritten and AdoptedDropped (--ir-adopt) are the IR-only bodies the emit wrote (compiled, and verified
	// with --oracle unless the oracle can't sample them) and those it dropped.
	AdoptedWritten int `json:"adoptedWritten,omitempty"`
	AdoptedDropped int `json:"adoptedDropped,omitempty"`
	// IRRefusals: the first refusal of each body the translator translated and the IR refused, by slice and form.
	IRRefusals map[string]int `json:"irRefusals"`
	// FirstRefusal of every body each path refuses: translator form -> count, and IR "<slice>: <form>" -> count.
	TranslatorForms map[string]int  `json:"translatorForms"`
	IRForms         map[string]int  `json:"irForms"`
	Bodies          []*IRBodyResult `json:"bodies"`
}

// Report summarizes the comparison. emitted, when set, are the bodies the emit wrote (Emitted): those are the
// translator's translated bodies, compared with the IR's lines and rules as written; without it, the translator's
// last derivation of each body counts.
func (b *IRBodies) Report(emitted map[string]*IRBodyResult) *IRBodiesReport {
	rep := &IRBodiesReport{Schema: "flint.fir-bodies/1", IRRefusals: map[string]int{},
		TranslatorForms: map[string]int{}, IRForms: map[string]int{}}
	var elements []string
	for el := range b.results {
		elements = append(elements, el)
	}
	sort.Strings(elements)
	for _, el := range elements {
		r := b.results[el]
		if r.Adopted {
			// --ir-adopt: an IR-only body the emit wrote in the translator's place; written means it compiled and
			// passed the oracle (or has none)
			if _, ok := emitted[el]; ok {
				rep.AdoptedWritten++
				r.Written = true
			} else {
				rep.AdoptedDropped++
			}
		} else if emitted != nil {
			if e, ok := emitted[el]; ok {
				r.Translator, r.Lines, r.Rules = "", e.Lines, e.Rules
			} else if r.Translator == "" {
				r.Dropped = true // translated, in a type the emit then rejected: compared with the translator's lines
			}
		}
		if r.Dropped {
			rep.Dropped++
			r.Same = r.IR == "" && strings.Join(r.IRLines, "\n") == strings.Join(r.Lines, "\n") &&
				strings.Join(r.IRRules, " ") == strings.Join(r.Rules, " ")
			switch {
			case r.IR != "":
				rep.DroppedIRRefused++
			case r.Same:
				rep.DroppedSame++
			}
			if r.Same {
				r.Lines, r.IRLines, r.Rules, r.IRRules = nil, nil, nil, nil
			}
			rep.Bodies = append(rep.Bodies, r)
			continue
		}
		if r.MissingInFIR {
			rep.NotInFIR++
		}
		if r.Translator == "" {
			rep.Translated++
			r.Same = r.IR == "" && strings.Join(r.IRLines, "\n") == strings.Join(r.Lines, "\n") &&
				strings.Join(r.IRRules, " ") == strings.Join(r.Rules, " ") && r.IRAttrs == r.Attrs &&
				strings.Join(r.IRAdapted, " ") == strings.Join(r.Adapted, " ")
			switch {
			case r.IR != "":
				rep.IRRefused++
				rep.IRRefusals[r.IRSlice+": "+r.IRForm]++
			case r.Same:
				rep.Same++
			default:
				rep.Different++
			}
		} else {
			rep.Refused++
			form, _, _ := strings.Cut(r.Translator, ":")
			rep.TranslatorForms[form]++
			if r.IR == "" {
				rep.IRAdded++
			}
		}
		if r.IR != "" {
			rep.IRForms[r.IRSlice+": "+r.IRForm]++
		}
		if r.Same || r.Translator != "" && r.IR != "" {
			r.Lines, r.IRLines, r.Rules, r.IRRules = nil, nil, nil, nil // nothing to compare: keep the report small
		}
		rep.Bodies = append(rep.Bodies, r)
	}
	for el := range emitted {
		if _, ok := b.results[el]; !ok {
			rep.Translated++
			rep.Bodies = append(rep.Bodies, &IRBodyResult{Element: el, IR: "not compared"})
		}
	}
	return rep
}

// Write writes the report as JSON.
func (b *IRBodies) Write(path string, emitted map[string]*IRBodyResult) error {
	data, err := json.MarshalIndent(b.Report(emitted), "", " ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, append(data, '\n'), 0o644)
}

// ---- the declaration facts, from the translator's environment ----

// envDecls answers the body passes' declaration questions as the translator's environment answers its own (B3's
// passes will answer them from the IR). Each call restores the type's import set: the comparison never changes
// what the emitter writes.
type envDecls struct {
	env      *typeEnv
	params   []string
	virtual  bool
	elements map[string]string
}

func irRefusal(err error) *ir.Refusal {
	if r, ok := err.(*body.Refusal); ok {
		return &ir.Refusal{Form: r.Form, Detail: r.Detail, Slice: "facts"}
	}
	return &ir.Refusal{Form: "env", Detail: err.Error(), Slice: "facts"}
}

// canonical is a binary type name's canonical (source) spelling.
func canonical(binary string) string { return strings.ReplaceAll(binary, "$", ".") }

// imports runs f and returns the NAME=symbol imports it added to the type's scope, which it then takes back out.
func (d *envDecls) imports(f func()) []string {
	before := d.env.ctx.scope.Used.clone()
	f()
	var added []string
	for _, k := range d.env.ctx.scope.Used.Keys {
		if _, had := before.M[k]; !had {
			added = append(added, k+"="+d.env.ctx.scope.Used.M[k])
		}
	}
	d.env.ctx.scope.Used = before
	sort.Strings(added)
	return added
}

func (d *envDecls) Field(_ *ir.Node, sym string) (*ir.FieldFact, *ir.Refusal) {
	rest := strings.TrimPrefix(sym, "F:")
	rest, _, _ = strings.Cut(rest, ":")
	dot := strings.LastIndex(rest, ".")
	owner, name := canonical(rest[:dot]), rest[dot+1:]
	var v *body.Var
	var err error
	imports := d.imports(func() {
		if owner == d.env.ctx.typeID {
			v, err = d.env.Field(name)
		} else {
			v, err = d.env.StaticField(owner, name)
		}
	})
	if err != nil {
		return nil, irRefusal(err)
	}
	if v.Missing != "" {
		return nil, &ir.Refusal{Form: "pending field", Detail: v.Missing, Slice: "facts"}
	}
	if v.Inherited {
		return nil, &ir.Refusal{Form: "inherited or outer field", Detail: name, Slice: "B5", Rule: "B30"}
	}
	f := &ir.FieldFact{DName: v.D, Any: v.Type.IsAny(), Final: v.Final, Static: v.Static, Imports: imports}
	if owner != d.env.ctx.typeID {
		f.Callee, f.DName = v.D, ""
	}
	return f, nil
}

// jtype reads a JVM signature as the translator's JType: primitives, String, arrays and plain class types.
func jtype(sig string) (body.JType, *ir.Refusal) {
	switch {
	case sig == "Ljava/lang/String;":
		return body.TString, nil
	case strings.HasPrefix(sig, "["):
		inner, r := jtype(sig[1:])
		if r != nil {
			return body.JType{}, r
		}
		return body.JType{Kind: body.Array, Elem: &inner}, nil
	case strings.HasPrefix(sig, "T"):
		return body.JType{}, &ir.Refusal{Form: "type variable", Detail: sig, Slice: "B7", Rule: "R27"}
	case strings.Contains(sig, "<"):
		return body.JType{}, &ir.Refusal{Form: "generic type", Detail: sig, Slice: "B7", Rule: "R27"}
	case strings.HasPrefix(sig, "L") && strings.HasSuffix(sig, ";"):
		return body.JType{Kind: body.Ref, Name: canonical(strings.ReplaceAll(sig[1:len(sig)-1], "/", "."))}, nil
	}
	names := map[string]string{"Z": "boolean", "B": "byte", "S": "short", "C": "char", "I": "int", "J": "long",
		"F": "float", "D": "double"}
	if n, ok := names[sig]; ok {
		return body.JType{Kind: body.Prim, Name: n}, nil
	}
	return body.JType{}, &ir.Refusal{Form: "type", Detail: sig, Slice: "facts"}
}

// boxedD are R5's D spellings of the boxed classes (B35's locals hold Nullable).
// boxedD is R5's D spelling of a boxed primitive's descriptor (api/compiler/type-map.json).
func boxedD(sig string) (string, bool) {
	if !strings.HasPrefix(sig, "Ljava/lang/") || !strings.HasSuffix(sig, ";") {
		return "", false
	}
	r := tables.Type(strings.ReplaceAll(sig[1:len(sig)-1], "/", "."))
	if r == nil || r.Element == nil || !strings.HasPrefix(r.D, "Nullable!") {
		return "", false
	}
	return r.D, true
}

func (d *envDecls) TypeD(_ *ir.Node, sig string) (string, []string, *ir.Refusal) {
	if boxed, ok := boxedD(sig); ok {
		return boxed, []string{"Nullable=std.typecons.Nullable"}, nil
	}
	jt, r := jtype(sig)
	if r != nil {
		return "", nil, r
	}
	var spelled string
	var err error
	imports := d.imports(func() { spelled, err = d.env.D(jt) })
	if err != nil {
		return "", nil, irRefusal(err)
	}
	return spelled, imports, nil
}

func (d *envDecls) ParamNames(_, _ *ir.Node) []string { return d.params }

func (d *envDecls) ValueType(sig string) bool {
	jt, r := jtype(sig)
	return r == nil && jt.Kind == body.Ref && d.env.ValueType(jt.Name)
}

func (d *envDecls) Virtual(_, _ *ir.Node) bool { return d.virtual }
func (d *envDecls) Throwable(*ir.Node) bool    { return d.env.ctx.throwable }

// ---- B5: callees, delegations and inherited fields, from the translator's environment ----

// element is a method symbol's element ID: the world's or the corpus's, else by the spelling rule.
func (d *envDecls) element(sym string) string {
	if el, ok := d.elements[sym]; ok {
		return el
	}
	return ir.SpellMethodSym(sym)
}

// sigOf is a translator type as a JVM signature, the IR's spelling ("?" for a type the porter doesn't resolve). A
// nested class keeps its canonical dots after the package: the calls pass compares classes by canonical name.
func sigOf(t body.JType) string {
	switch t.Kind {
	case body.Prim:
		return map[string]string{"boolean": "Z", "byte": "B", "short": "S", "char": "C", "int": "I", "long": "J",
			"float": "F", "double": "D"}[t.Name]
	case body.Str:
		return "Ljava/lang/String;"
	case body.Array:
		if t.Elem == nil {
			return "?"
		}
		inner := sigOf(*t.Elem)
		if inner == "?" {
			return "?"
		}
		return "[" + inner
	case body.Ref:
		if t.Name == body.Unknown || t.Name == "" {
			return "?"
		}
		return "L" + strings.ReplaceAll(t.Name, ".", "/") + ";"
	}
	return "?"
}

// fact is a translator callee as the calls pass's fact.
func (d *envDecls) fact(c *body.Callee, imports []string) *ir.CalleeFact {
	f := &ir.CalleeFact{D: c.D, Static: c.Static, Varargs: c.Varargs, Member: c.Member, Inherited: c.Inherited,
		Access: c.Access, Template: c.Template, Imports: imports}
	for _, p := range c.Params {
		f.Params = append(f.Params, sigOf(p))
	}
	if c.Attrs.Pure {
		f.Attrs = append(f.Attrs, "pure")
	}
	if c.Attrs.Nothrow {
		f.Attrs = append(f.Attrs, "nothrow")
	}
	if c.Attrs.NoGC {
		f.Attrs = append(f.Attrs, "@nogc")
	}
	return f
}

// usable refuses a callee without a D target, and a member of the class that is pending.
func (d *envDecls) usable(c *body.Callee, form string) *ir.Refusal {
	if c.Unmapped != "" {
		return &ir.Refusal{Form: form, Detail: c.Unmapped, Slice: "facts"}
	}
	if c.Member != "" && !d.env.available[c.Member] {
		return &ir.Refusal{Form: "calls a pending member", Detail: c.Member, Slice: "facts"}
	}
	return nil
}

func (d *envDecls) Callee(_ *ir.Node, sym, recv string) (*ir.CalleeFact, *ir.Refusal) {
	el := d.element(sym)
	typeID, sig, _ := strings.Cut(el, "#")
	name, _, _ := strings.Cut(sig, "(")
	var found *body.Callee
	var err error
	imports := d.imports(func() {
		found, err = d.callee(el, typeID, name, recv)
	})
	if err != nil {
		return nil, irRefusal(err)
	}
	if found == nil {
		return nil, &ir.Refusal{Form: "unknown method", Detail: el, Slice: "facts"}
	}
	form := "unmapped callee"
	switch {
	case name == "<init>":
		form = "unmapped constructor"
	case found.Template != "":
		form = "engine binding"
	}
	if r := d.usable(found, form); r != nil {
		return nil, r
	}
	return d.fact(found, imports), nil
}

// callee finds the translator's callee of an element: an engine binding (by javac's owner, else by the receiver's
// type), a method or constructor of the class, a constructor of another type, or a method of another type (named
// unqualified when a supertype's is called through this).
func (d *envDecls) callee(el, typeID, name, recv string) (*body.Callee, error) {
	e := d.env
	if name != "<init>" {
		if c, err := e.boundElement(el); c != nil || err != nil {
			return c, err
		}
		if rt := strings.TrimSuffix(strings.TrimPrefix(recv, "L"), ";"); recv != "this" && rt != "" &&
			canonical(strings.ReplaceAll(rt, "/", ".")) != typeID {
			_, rest, _ := strings.Cut(el, "#")
			if c, err := e.boundElement(canonical(strings.ReplaceAll(rt, "/", ".")) + "#" + rest); c != nil || err != nil {
				return c, err
			}
		}
	}
	if typeID == e.ctx.typeID && name != "<init>" {
		for _, s := range e.siblings[name] {
			if s.element != el {
				continue
			}
			c := &body.Callee{D: DName(name), Params: s.params, Returns: s.returns, Static: s.static,
				Member: s.element, Element: s.element, Attrs: e.attrs[s.element],
				Varargs: s.method != nil && variadic(s.method)}
			if s.err != nil {
				c.Unmapped, c.Member = s.err.Error(), ""
			}
			return c, nil
		}
	}
	if name == "<init>" {
		callees, err := e.Constructors(typeID)
		for _, c := range callees {
			if c.Element == el {
				return c, nil
			}
		}
		if typeID == e.ctx.typeID {
			// the class's own constructor the manifest doesn't list (a private one): its D type is the class's
			row := MappedRow(e.u, typeID)
			for _, s := range e.siblings["<init>"] {
				if s.element != el || row == nil || row.DName() == "" {
					continue
				}
				spelled, _, _ := NestedRef(e.u, typeID, row)
				c := &body.Callee{D: spelled, Params: s.params, Returns: body.JType{Kind: body.Ref, Name: typeID},
					Ctor: true, Member: s.element, Element: s.element, Attrs: e.attrs[s.element],
					Varargs: s.method != nil && variadic(s.method)}
				if s.err != nil {
					c.Unmapped, c.Member = s.err.Error(), ""
				}
				return c, nil
			}
		}
		return nil, err
	}
	entry, ok := e.u.Types[typeID]
	if !ok {
		return nil, body.Refuse("unpinned type", "%s", typeID)
	}
	_, sig, _ := strings.Cut(el, "#")
	for _, m := range entry.T.Members {
		if m.Kind != "method" || str(m.Signature) != sig {
			continue
		}
		static := has(m.Modifiers, "static")
		c := e.callee(entry, typeID, m, static)
		if recv == "this" && typeID != e.ctx.typeID {
			// a supertype's member named unqualified (B30); a static of another type so named is B34's, spelled
			// through its row
			inherited := false
			for _, owner := range e.supertypes(e.ctx.typeID, false)[1:] {
				inherited = inherited || owner == typeID
			}
			if inherited && str(m.Visibility) != "private" {
				if c.Unmapped == "" {
					c.D = lastPart(c.D)
				}
				c.Inherited = true
			}
		}
		return c, nil
	}
	return nil, nil
}

// boundElement is the engine binding of one element, resolved against the tree, or nil.
func (e *typeEnv) boundElement(el string) (*body.Callee, error) {
	if _, ok := e.u.Bindings[el]; !ok {
		return nil, nil
	}
	owner, _, _ := strings.Cut(el, "#")
	_, name, _ := strings.Cut(el, "#")
	name, _, _ = strings.Cut(name, "(")
	callees, err := e.boundOwner(owner, name)
	if err != nil {
		return nil, err
	}
	for _, c := range callees {
		if c.Element == el {
			return c, nil
		}
	}
	return nil, nil
}

func (d *envDecls) Delegation(_ *ir.Node, sym string, self bool, n int) (*ir.CalleeFact, *ir.Refusal) {
	el := d.element(sym)
	var found *body.Callee
	var complete func([]string) ([]string, error)
	var err error
	imports := d.imports(func() {
		var callees []*body.Callee
		callees, complete, err = d.env.Delegations(self)
		if err != nil {
			return
		}
		base := ParentOf(d.env.u, d.env.ctx.typeID)
		for _, c := range callees {
			if c.Element == el || (!self && base == "" && c.Element == "" && el == "java.lang.Object#<init>()") {
				found = c
			}
		}
	})
	if err != nil {
		return nil, irRefusal(err)
	}
	if found == nil {
		return nil, &ir.Refusal{Form: "unresolved call", Detail: el, Slice: "facts"}
	}
	if r := d.usable(found, "unmapped constructor"); r != nil {
		return nil, r
	}
	f := d.fact(found, imports)
	if complete != nil {
		holes := make([]string, n)
		for i := range holes {
			holes[i] = "$" + strconv.Itoa(i+1)
		}
		out, err := complete(holes)
		if err != nil {
			return nil, irRefusal(err)
		}
		f.Complete = out
	}
	return f, nil
}

func (d *envDecls) Inherited(_ *ir.Node, sym string) (*ir.FieldFact, *ir.Refusal) {
	rest := strings.TrimPrefix(sym, "F:")
	rest, _, _ = strings.Cut(rest, ":")
	dot := strings.LastIndex(rest, ".")
	owner, name := canonical(rest[:dot]), rest[dot+1:]
	var v *body.Var
	var err error
	imports := d.imports(func() { v, err = d.env.inheritedField(name) })
	if err != nil {
		return nil, irRefusal(err)
	}
	if v.Owner != owner {
		return nil, &ir.Refusal{Form: "inherited or outer field", Detail: name, Slice: "facts"}
	}
	return &ir.FieldFact{DName: v.D, Final: v.Final, Static: v.Static, Imports: imports}, nil
}
