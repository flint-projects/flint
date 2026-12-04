// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"path/filepath"
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/buildinit"
	"flint/tools/porter/internal/ir"
)

// Build-time class initialization in the whole-library compile (graalvm-design.md section 7, build-time-init.md):
// buildinit classifies every class and evaluates the build-time ones (the Go simulator, then Temurin); each static it
// proves becomes static data in the tree (S1 constants and immutable arrays, S2 objects in a per-module holder struct
// read through a getter, with the snapshot constructors they need). The decision runs after the declaration rounds,
// so a static that was pending (a non-literal initializer, B45's lazy getter) is declared before any body is lowered:
// its readers compile against it. CL11 (no D static constructor) stays: what a static block computes is either proven
// here or left to run time.

// BTIReport is the census's build-time initialization section.
type BTIReport struct {
	Classes  map[string]int    `json:"classes"`  // build, runtime, ... by init kind
	Fields   map[string]int    `json:"fields"`   // S0..S4, R29, O4, mutable, pending by form
	Emitted  int               `json:"emitted"`  // S1 and S2 statics declared as static data
	Demoted  map[string]int    `json:"demoted"`  // S1/S2 the D forms couldn't hold, by reason
	Modules  int               `json:"modules"`  // modules with snapshot declarations
	Readers  int               `json:"readers"`  // bodies that read a snapshot static and now compile
	Examples map[string]string `json:"examples"` // a few emitted statics and their form
}

// libSnapshot is one module's snapshot forms.
type libSnapshot struct {
	forms  *buildinit.ModuleForms
	fields map[string]bool // F: symbols declared as static data
}

// buildInit runs the classification and evaluation and declares every S1/S2 static.
func (l *library) buildInit() error {
	pol, err := buildinit.ReadPolicy(filepath.Join(l.root, "api", "compiler", "init-policy.json"))
	if err != nil {
		return err
	}
	corpus, _, err := buildinit.LoadCorpus(l.opts.JTree, filepath.Join(l.root, "api"))
	if err != nil {
		return err
	}
	buildinit.SnapshotTagModule = l.runtimePrefix() + ".snapshot" // C7: the runtime's prefix
	r, err := buildinit.Run(corpus, pol, buildinit.Options{Temurin: true, Java: filepath.Join(l.u.Cache, OracleJava),
		Scratch: filepath.Join(filepath.Dir(l.opts.Out), "bti"), Log: func(s string) { l.log("bti: %s", s) }})
	if err != nil {
		return err
	}
	names := l.initNames()
	names.Plain = buildinit.JavaNames{X: r.Index}
	l.pendingNames(names)
	forms := r.Emit(names)
	rep := &BTIReport{Classes: map[string]int{}, Fields: map[string]int{}, Demoted: map[string]int{},
		Examples: map[string]string{}}
	l.snapshots = map[string]*libSnapshot{}
	for module, mf := range forms {
		l.snapshots[module] = &libSnapshot{forms: mf, fields: map[string]bool{}}
	}
	for _, cp := range r.Plan.Classes {
		rep.Classes[cp.Init]++
		for _, fp := range cp.Fields {
			rep.Fields[fp.Form]++
			if why, ok := strings.CutPrefix(fp.Reason, "D form: "); ok {
				if i := strings.Index(why, " F:"); i > 0 {
					why = why[:i]
				}
				rep.Demoted[oracleForm(why)]++
			}
			if cp.Init != buildinit.InitBuild || (fp.Form != buildinit.FormS1 && fp.Form != buildinit.FormS2) {
				continue
			}
			if l.declareSnapshot(cp.Class, fp.Field) {
				if l.enumConstant(fp.Field) {
					l.analysis.note("CL78", fp.Field)
				}
				rep.Emitted++
				if len(rep.Examples) < 8 {
					rep.Examples[fp.Field] = fp.Form
				}
			}
		}
	}
	for _, s := range l.snapshots {
		if len(s.fields) > 0 {
			rep.Modules++
		}
	}
	l.bti = rep
	return nil
}

// pendingNames gives the names table a D name and type for each static final the declaration passes left pending
// (its initializer isn't a literal): the evaluation proves its value, so the tree declares it.
func (l *library) pendingNames(n *buildinit.NamesFile) {
	facts := l.final.Facts()
	for _, id := range l.order {
		lt := l.types[id]
		decl := l.declaredNode(l.final, id)
		if decl == nil || n.Owner("T:"+lt.binary) == "" { // a generic class owns its statics too
			continue
		}
		for _, m := range decl.Members {
			if m.K != "Refused" || !strings.HasPrefix(m.Sym, "F:") {
				continue
			}
			if _, ok := n.Fields[m.Sym]; ok {
				continue
			}
			f := javaField(lt.node, m.Sym)
			if f == nil || !hasWord(f.Mods, "static") || !hasWord(f.Mods, "final") {
				continue
			}
			dtype, _, r := facts.TypeD(decl, nil, f.Type)
			if r != nil {
				continue
			}
			n.Fields[m.Sym] = [2]string{staticDName(decl, f.Name), dtype}
		}
		// a field the tree doesn't declare has no spelling: never Java's (a snapshot of it is refused, not leaked).
		// An enum constant is its class's snapshot object (CL78), spelled as declared
		for _, f := range lt.node.Members {
			if f.K == "Field" && f.Facts["compile-library"] == "enum constant" {
				if _, ok := n.Fields[f.Sym]; !ok {
					if dtype, _, r := facts.TypeD(decl, nil, f.Type); r == nil {
						n.Fields[f.Sym] = [2]string{staticDName(decl, f.Name), dtype}
						continue
					}
					n.Fields[f.Sym] = [2]string{"", ""}
				}
				continue
			}
			if f.K == "Field" {
				if _, ok := n.Fields[f.Sym]; !ok {
					n.Fields[f.Sym] = [2]string{"", ""}
				}
			}
		}
	}
}

// javaField is a type's Java field node by symbol.
func javaField(t *ir.Node, sym string) *ir.Node {
	for _, m := range t.Members {
		if m.K == "Field" && m.Sym == sym {
			return m
		}
	}
	return nil
}

// staticDName is a static field's D name as the declaration pass gives it: its Java name, with `_` when the type
// declares a function of that name (D has one namespace for a class's fields and functions).
func staticDName(decl *ir.Node, name string) string {
	d := body.DName(name)
	for _, m := range decl.Members {
		if (m.K == "Method" && m.Role == "method" || m.K == "Refused" && strings.HasPrefix(m.Sym, "M:")) &&
			(dNameOf(m) == d || m.Name == name) {
			return d + "_"
		}
	}
	return d
}

// declareSnapshot declares one S1/S2 static in its type's stage-L declarations: a static final the readers' facts
// see, printed as its snapshot form.
func (l *library) declareSnapshot(class, field string) bool {
	id := libCanonical(strings.TrimPrefix(class, "T:"))
	lt := l.types[id]
	decl := l.declaredNode(l.final, id)
	if lt == nil || decl == nil {
		return false
	}
	top := lt.top()
	s := l.snapshots[top.module]
	if s == nil {
		return false
	}
	f := javaField(lt.node, field)
	if f == nil {
		return false
	}
	for i, m := range decl.Members {
		if (m.K != "Field" && m.K != "Refused") || m.Sym != field {
			continue
		}
		dtype := m.DType
		if dtype == "" {
			r := (*ir.Refusal)(nil)
			if dtype, _, r = l.final.Facts().TypeD(decl, nil, f.Type); r != nil {
				return false
			}
		}
		dname := m.DName
		if dname == "" || m.K == "Refused" {
			dname = staticDName(decl, f.Name)
		}
		// the declared D name, a clash's `_` included (Pattern.accept beside Pattern#accept(int, String)): the
		// readers spell it, and the snapshot getter is printed under it
		decl.Members[i] = &ir.Node{K: "Field", Sym: field, Name: f.Name, DName: dname, DType: dtype,
			Type: f.Type, Mods: f.Mods, Storage: "snapshot", Element: m.Element, By: "compile-library",
			Implicit: true}
		s.fields[field] = true
		return true
	}
	return false
}

// explicitDefaultCtor is CL54's written-out default constructor, with at most its base's no-argument constructor's
// attributes, which it calls (CL9: Pattern.LastNode's base Node reads the snapshot getter accept_, no pure read).
func (l *library) explicitDefaultCtor(t *ir.Node) string {
	ctor := &ir.Node{K: "Method", Role: "ctor", Name: "<init>", Body: &ir.Node{K: "Block"},
		Element: t.Element + "#<init>()"}
	attrs := l.implicitSuper(t, ctor, []string{"pure", "nothrow", "@nogc"})
	return strings.TrimSpace("this() "+strings.Join(attrs, " ")) + "\n{\n}"
}

// placeSnapshots puts a unit's snapshot forms into its printed declarations: the class members (getters, S1
// constants, snapshot constructors) replace the static data's declarations, the holder goes at module level, and the
// imports the forms need go on the top-level type.
func (l *library) placeSnapshots(p *Printer, u *ir.Unit) {
	s := l.snapshots[u.DModule]
	if s == nil || len(s.forms.Members) == 0 && s.forms.Holder == "" {
		return // (a module may carry only snapshot constructors other modules' static data calls)
	}
	var visit func(t *ir.Node)
	visit = func(t *ir.Node) {
		var kept []*ir.Node
		for _, m := range t.Members {
			if m.K == "Field" && m.Storage == "snapshot" {
				continue
			}
			if m.K == "Type" {
				visit(m)
			}
			kept = append(kept, m)
		}
		t.Members = kept
		if text := s.forms.Members[t.Sym]; text != "" {
			if strings.Contains(text, "this()(") && !declaresCtor(t) {
				// a snapshot constructor would take D's implicit default constructor away from the class's
				// subclasses: it is written out (CL54)
				text = l.explicitDefaultCtor(t) + "\n\n" + text
				l.analysis.note("CL54", t.Element)
			}
			n := &ir.Node{K: "Alias", Name: "snapshot", By: "compile-library", Implicit: true}
			p.Verbatim[n] = strings.TrimRight(text, "\n")
			t.Members = append(t.Members, n)
			l.importWords(t, text)
		}
	}
	for _, d := range u.Decls {
		if d.K == "Type" {
			visit(d)
		}
	}
	if s.forms.Holder != "" {
		l.importWords(u.Decls[0], s.forms.Holder)
		n := &ir.Node{K: "Alias", Name: "snapshot holder", By: "compile-library", Implicit: true}
		p.Verbatim[n] = "\n\n" + strings.TrimRight(s.forms.Holder, "\n")
		u.Decls = append(u.Decls, n)
	}
	imports := append([]string(nil), s.forms.Imports...)
	sort.Strings(imports)
	for _, imp := range imports {
		module, name, ok := strings.Cut(imp, " : ")
		if ok {
			addForcedImport(u.Decls[0], strings.TrimSpace(name)+"="+strings.TrimSpace(module)+"."+strings.TrimSpace(name))
		}
	}
}

// snapshotRead reports whether a body reads static data a getter serves (an S2 snapshot or B45's lazy static): such
// a reader can't be `pure` (V4), and B45's getter allocates (not @nogc).
func (l *library) snapshotRead(m *ir.Node) (snapshot, lazy bool) {
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if n.K != "GetStatic" || !strings.HasPrefix(n.Sym, "F:") {
			return true
		}
		if f := l.fieldDecl(n.Sym); f != nil {
			switch f.Storage {
			case "snapshot":
				snapshot = true
			case ir.StorageLazy:
				lazy = true
			}
		}
		return true
	})
	return snapshot, lazy
}

// fieldDecl is a field's declaration in the final corpus by symbol.
func (l *library) fieldDecl(sym string) *ir.Node {
	rest := strings.TrimPrefix(sym, "F:")
	rest, _, _ = strings.Cut(rest, ":")
	dot := strings.LastIndex(rest, ".")
	if dot < 0 || l.calls == nil {
		return nil
	}
	t := l.calls.nodes[libCanonical(rest[:dot])]
	if t == nil {
		return nil
	}
	for _, m := range t.Members {
		if m.K == "Field" && m.Sym == sym {
			return m
		}
	}
	return nil
}

// ---- R15/R18 for compiled code: Java enums as classes ----

// enumsAsClasses rewrites every Java enum of the loaded corpus into the class javac compiles it to (JLS 8.9): a
// final class extending java.lang.Enum<E> whose constants are public static final fields initialized by its
// constructor. The mandated values() and valueOf(String) come back as overlays once the constants are declared
// (enumOverlays); a constant's object is built at build time (S2, buildinit) or stays pending.
func (l *library) enumsAsClasses(c *ir.Corpus) int {
	n := 0
	var visit func(t *ir.Node)
	visit = func(t *ir.Node) {
		if t.JavaKind == "enum" {
			n++
			t.JavaKind = "class"
			if t.Facts == nil {
				t.Facts = map[string]string{}
			}
			t.Facts["compile-library"] = "enum"
			sig := "L" + strings.ReplaceAll(strings.TrimPrefix(t.Sym, "T:"), ".", "/") + ";"
			ordinal := 0
			for i, m := range t.Members {
				if m.K != "EnumConstant" {
					continue
				}
				enumConstantArgs(m.Init, m.Name, ordinal)
				ordinal++
				t.Members[i] = &ir.Node{K: "Field", Sym: m.Sym, Name: m.Name, Line: m.Line, P: m.P, Type: sig,
					Mods: []string{"public", "static", "final"}, Init: m.Init, Element: m.Element,
					Facts: map[string]string{"compile-library": "enum constant"}}
			}
			for _, m := range t.Members {
				if m.K == "Method" && m.Role == "ctor" && m.Body != nil {
					enumConstructor(m)
				}
			}
		}
		for _, m := range t.Members {
			if m.K == "Type" {
				visit(m)
			}
		}
	}
	for _, u := range c.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				visit(d)
			}
		}
	}
	return n
}

// The synthetic parameters javac gives every enum constructor (JLS 8.9.2: an enum constructor takes the constant's
// name and ordinal first, which it passes to java.lang.Enum's constructor): CL74.
const (
	enumNameParam    = "enumName_"
	enumOrdinalParam = "enumOrdinal_"
)

// enumConstantArgs is CL74 at a constant: its `new E(args)` passes the constant's name and ordinal first, as javac's
// Lower does. A constant with a class body (`new E(..) { .. }`, javac's anonymous E$1) is left as written: its
// anonymous class's constructor would need the parameters too, and the tree refuses anonymous classes here.
func enumConstantArgs(init *ir.Node, name string, ordinal int) {
	if init == nil || init.K != "New" || init.Decl != nil {
		return
	}
	init.Args = append([]*ir.Node{
		{K: "Lit", T: "Ljava/lang/String;", C: ir.StringConst(name), Implicit: true},
		{K: "Lit", T: "I", C: strconv.Itoa(ordinal), Implicit: true},
	}, init.Args...)
}

// enumConstructor is CL74 at a constructor: it takes the constant's name and ordinal first and passes them on, to
// java.lang.Enum's (String, int) constructor through its (implicit) super call, or to the constructor its this(..)
// call delegates to. javac's mandated default constructor of an enum becomes an ordinary one: D's implicit default
// constructor can't pass the two values.
func enumConstructor(m *ir.Node) {
	for _, p := range m.Params {
		if p.Name == enumNameParam || p.Name == enumOrdinalParam {
			return // done
		}
	}
	top := 0
	ir.Walk(m, "", func(_ string, n *ir.Node) bool {
		if strings.HasPrefix(n.Local, "L") {
			if v, err := strconv.Atoi(n.Local[1:]); err == nil && v > top {
				top = v
			}
		}
		return true
	})
	nameL, ordinalL := "L"+strconv.Itoa(top+1), "L"+strconv.Itoa(top+2)
	m.Params = append([]*ir.Node{
		{K: "Param", Local: nameL, Name: enumNameParam, Type: "Ljava/lang/String;", Implicit: true},
		{K: "Param", Local: ordinalL, Name: enumOrdinalParam, Type: "I", Implicit: true},
	}, m.Params...)
	pass := []*ir.Node{
		{K: "Local", Local: nameL, Name: enumNameParam, T: "Ljava/lang/String;", Implicit: true},
		{K: "Local", Local: ordinalL, Name: enumOrdinalParam, T: "I", Implicit: true},
	}
	if m.Origin == "mandated" {
		m.Origin = ""
	}
	if m.Body == nil || m.Body.K != "Block" {
		return
	}
	for _, s := range m.Body.Stmts {
		if s.K == "CtorCall" {
			s.Args = append(append([]*ir.Node(nil), pass...), s.Args...)
			s.Implicit = false
			return
		}
	}
	m.Body.Stmts = append([]*ir.Node{{K: "CtorCall", Kind: "super",
		Sym: "M:java.lang.Enum.<init>(Ljava/lang/String;I)V", Args: pass}}, m.Body.Stmts...)
}

// foldInitializers is CL57 over the loaded corpus: every class's instance initializers run in its constructors
// (ir.FoldCorpus), member types included; local and anonymous classes keep their own forms (J1). It reports the
// classes changed.
func (l *library) foldInitializers(c *ir.Corpus) int {
	l.folded = ir.FoldCorpus(c)
	return len(l.folded)
}

// enumOverlays gives each declared enum its mandated values() and valueOf(String) (CL53). Its constructors are
// compiled with javac's synthetic name and ordinal parameters (CL74), so a constant is built by the build-time
// snapshot, B45's lazy getter, or the class's run-time initializer.
func (l *library) enumOverlays() {
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		if t.Facts["compile-library"] != "enum" {
			return
		}
		lt := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
		if lt == nil {
			return
		}
		var names []string
		var constants []*ir.Node
		complete := true
		for _, m := range lt.node.Members {
			if m.K != "Field" || m.Facts["compile-library"] != "enum constant" {
				continue
			}
			names = append(names, body.DName(m.Name))
			constants = append(constants, m)
			declared := false
			for _, d := range t.Members {
				if d.K == "Field" && d.Sym == m.Sym && (d.Storage == "snapshot" || d.Storage == ir.StorageLazy ||
					d.Storage == ir.StorageRuntime) {
					declared = true
				}
			}
			complete = complete && declared
		}
		self := lt.dname
		lines := func(ls ...string) *ir.Node { return &ir.Node{K: "Block", Kind: "lines", Names: ls, Implicit: true} }
		values := &ir.Node{K: "Method", Role: "method", Name: "values", DName: "values", DType: self + "[]",
			Mods: []string{"public", "static"}, DMods: []string{"static"}, Element: lt.id + "#values()",
			Implicit: true, By: "compile-library"}
		valueOf := &ir.Node{K: "Method", Role: "method", Name: "valueOf", DName: "valueOf", DType: self,
			Mods: []string{"public", "static"}, DMods: []string{"static"}, Element: lt.id + "#valueOf(String)",
			Params:   []*ir.Node{{K: "Param", Name: "name", DName: "name", DType: "string", Implicit: true}},
			Implicit: true, By: "compile-library"}
		if complete {
			values.Body = lines("return [" + strings.Join(names, ", ") + "].dup;")
			iae := l.types["java.lang.IllegalArgumentException"]
			if iae != nil && l.declaredNode(l.final, iae.id) != nil {
				// a switch on the constants' names: an enum may declare a field `name` that hides Enum's name()
				cases := []string{"switch (name)", "{"}
				for i, m := range constants {
					cases = append(cases, "case \""+m.Name+"\":", "    return "+names[i]+";")
				}
				cases = append(cases, "default:", "    break;", "}",
					"throw new IllegalArgumentException(\"No enum constant "+lt.id+".\" ~ name);")
				valueOf.Body = lines(cases...)
				addForcedImport(t, "IllegalArgumentException="+iae.d)
			} else {
				valueOf.Body = stubBody("CL53: IllegalArgumentException isn't compiled")
			}
		} else {
			why := "CL53: an enum constant of " + lt.id + " isn't declared (no build-time value)"
			values.Body, valueOf.Body = stubBody(why), stubBody(why)
		}
		if values.Body.Kind == "stub" || valueOf.Body.Kind == "stub" {
			addImportEntry(t, "compilerStub="+l.stubHelper()+".compilerStub")
		}
		var kept []*ir.Node
		for _, m := range t.Members {
			if m.K == "Method" && m.Role == "method" && (m.Name == "values" || m.Name == "valueOf") &&
				m.Origin == "mandated" {
				continue
			}
			if m.K == "Refused" && (strings.HasSuffix(m.Element, "#values()") ||
				strings.HasSuffix(m.Element, "#valueOf(String)")) {
				continue
			}
			kept = append(kept, m)
		}
		t.Members = append(kept, values, valueOf)
		for _, m := range t.Members {
			if m.K == "Method" && m.Role == "ctor" && len(m.Params) >= 2 && m.Params[0].Name == enumNameParam {
				l.analysis.note("CL74", m.Element)
			}
		}
		l.analysis.note("CL53", lt.id)
	})
}

// declaresCtor reports whether a class prints a constructor of its own (not D's implicit default one).
func declaresCtor(t *ir.Node) bool {
	for _, m := range t.Members {
		if m.K == "Method" && m.Role == "ctor" && m.Origin != "implicit" && m.Origin != "mandated" {
			return true
		}
	}
	return false
}

// enumConstant reports a field symbol that is a Java enum's constant (CL53's field).
func (l *library) enumConstant(sym string) bool {
	rest, _, _ := strings.Cut(strings.TrimPrefix(sym, "F:"), ":")
	dot := strings.LastIndex(rest, ".")
	if dot < 0 {
		return false
	}
	lt := l.types[libCanonical(rest[:dot])]
	if lt == nil || lt.node == nil {
		return false
	}
	f := javaField(lt.node, sym)
	return f != nil && f.Facts["compile-library"] == "enum constant"
}
