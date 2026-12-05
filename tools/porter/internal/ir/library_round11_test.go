// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import "testing"

// m5Inputs are a whole-library compile's declaration inputs for the M5 test (Library() is all it reads).
type m5Inputs struct{ DeclInputs }

func (m5Inputs) Library() bool { return true }

// m5Calls answers every call with an engine binding's static fact, as libCalls' bound rows do.
type m5Calls struct{}

func (m5Calls) Callee(owner *Node, sym, recv string) (*CalleeFact, *Refusal) {
	return &CalleeFact{D: "crc32Update($1, $2)", Template: "crc32Update($1, $2)", Static: true,
		Params: []string{"I", "I"}}, nil
}
func (m5Calls) Delegation(*Node, string, bool, int) (*CalleeFact, *Refusal) { return nil, nil }
func (m5Calls) Inherited(*Node, string) (*FieldFact, *Refusal)              { return nil, nil }

// M5 (CL96): a pending method keeps its Java modifiers (Refused.mods, minor 8), so a class's own pending static
// native takes its engine binding (CRC32#update(int,int), Double#doubleToRawLongBits) while an own pending instance
// member stays refused.
func TestPendingStaticNativeTakesItsBinding(t *testing.T) {
	native := &Node{K: "Method", Sym: "M:p.Sum.update(II)I", Element: "p.Sum#update(int,int)", Name: "update",
		Mods: []string{"private", "static", "native"}}
	inst := &Node{K: "Method", Sym: "M:p.Sum.reset()V", Element: "p.Sum#reset()", Name: "reset",
		Mods: []string{"public"}}
	field := &Node{K: "Field", Sym: "F:p.Sum.crc", Name: "crc", Mods: []string{"private"}}
	ty := &Node{K: "Type", Sym: "T:p.Sum", DKind: "class", Members: []*Node{native, inst, field}}
	declPending(ty, native, "native")
	declPending(ty, inst, "a refusal")
	declPending(ty, field, "a refusal")
	if ty.Members[0].K != "Refused" || !contains(ty.Members[0].Mods, "static") {
		t.Fatalf("pending native: %+v", ty.Members[0])
	}
	if ty.Members[2].Mods != nil {
		t.Fatalf("a pending field keeps no modifiers: %v", ty.Members[2].Mods)
	}
	d := &declarer{in: m5Inputs{}, byID: map[string]*declType{"p.Sum": {node: ty, id: "p.Sum"}}}
	f := (&DeclFacts{d: d}).WithCalls(m5Calls{})
	fact, why := f.Callee(ty, native.Sym, "")
	if why != nil || fact == nil || fact.Template != "crc32Update($1, $2)" {
		t.Fatalf("static native: %+v %+v", fact, why)
	}
	// the same binding fact for an own pending instance member: no receiver hole, so it stays the class's refusal
	if fact, why := (&DeclFacts{d: d}).WithCalls(instanceCalls{}).Callee(ty, inst.Sym, "this"); why == nil {
		t.Fatalf("instance member took a static fact: %+v", fact)
	}
}

// instanceCalls answers with an instance binding fact (no receiver hole).
type instanceCalls struct{ m5Calls }

func (instanceCalls) Callee(owner *Node, sym, recv string) (*CalleeFact, *Refusal) {
	return &CalleeFact{D: "engineReset", Template: "engineReset()"}, nil
}

// erasedDecls are a whole-library compile's facts with one erased field, F:p.Box.item (CL97).
type erasedDecls struct{ libraryDecls }

func (erasedDecls) ErasedField(sym string) string {
	if sym == "F:p.Box.item:Ljava/lang/Object;" {
		return sigObject
	}
	return ""
}

func (erasedDecls) TypeD(owner, member *Node, sig string) (string, []string, *Refusal) {
	switch sig {
	case sigObject:
		return "Object_", []string{"Object_=flint.jdk.java.lang.object.Object_"}, nil
	case "TE;":
		return "E", nil, nil
	case "Ljava/lang/Integer;":
		return "Integer", nil, nil
	case "Ljava/util/Map$Entry<TK;TV;>;":
		return "MapEntry!(K, V)", nil, nil
	}
	return "", nil, Refuse("type", "%s", sig)
}

// CL97: a generic class's field over its type variable is declared at the variable's erasure (Object, or its bound's
// class); a bound that erases to a generic class, a static, a volatile and an R24 accessor's storage keep the refusal.
func TestErasedFieldDeclarations(t *testing.T) {
	params := []*Node{{K: "TypeParam", Name: "E"}, {K: "TypeParam", Name: "N", Bounds: []string{"Ljava/lang/Number;"}},
		{K: "TypeParam", Name: "C", Bounds: []string{"Ljava/lang/Comparable<TC;>;"}},
		{K: "TypeParam", Name: "U", Bounds: []string{"TN;"}}}
	for name, want := range map[string]string{"E": sigObject, "N": "Ljava/lang/Number;", "C": "", "U": "Ljava/lang/Number;",
		"X": ""} {
		if got := typeVarErasure(params, name, 0); got != want {
			t.Errorf("%s: %q, want %q", name, got, want)
		}
	}
	box := &Node{K: "Type", Sym: "T:p.Box", TypeParams: params}
	dt := &declType{node: box, sp: &spelling{params: map[string]bool{"E": true, "N": true, "C": true, "U": true}}}
	d := &declarer{in: m5Inputs{}}
	field := func(typ string, mods ...string) *Node { return &Node{K: "Field", Type: typ, Mods: mods} }
	for _, c := range []struct {
		f    *Node
		want string
	}{
		{field("TE;", "private"), sigObject},
		{field("TN;"), "Ljava/lang/Number;"},
		{field("TC;"), ""},
		{field("TE;", "static"), ""},
		{field("TE;", "volatile"), ""},
		{field("TE;", "public", "final"), ""},
		{field("[TE;"), ""},
		{field("Ljava/util/List<TE;>;"), ""},
	} {
		if got := d.erasedField(dt, c.f); got != c.want || (got != "") != (c.f.Facts[ErasedFact] != "") {
			t.Errorf("%s %v: %q (facts %v), want %q", c.f.Type, c.f.Mods, got, c.f.Facts, c.want)
		}
	}
	if got := (&declarer{in: nil}).erasedField(dt, field("TE;")); got != "" {
		t.Errorf("outside the whole-library compile: %q", got)
	}
}

// CL97: a read of an erased field is javaCast back to the variable (or the context's type), a write converts its
// value to the root class, a read as Object is the storage itself, and ++/-- of one is refused.
func TestErasedFieldReadsAndWrites(t *testing.T) {
	owner := &Node{K: "Type", Sym: "T:p.Box"}
	read := func(typ string) *Node {
		return &Node{K: "GetField", Sym: "F:p.Box.item:Ljava/lang/Object;", T: typ, Recv: &Node{K: "This", T: "Lp/Box;"}}
	}
	local := &Node{K: "Local", Local: "L1", T: "TE;"}
	assign := &Node{K: "Assign", Lhs: read("TE;"), Rhs: local, T: "TE;"}
	value := read("TE;")
	concrete := read("Ljava/lang/Integer;")
	asObject := read("TE;")
	inc := &Node{K: "IncDec", Op: "post++", X: read("TE;"), T: "TE;"}
	body := &Node{K: "Block", Stmts: []*Node{{K: "ExprStmt", X: assign}, {K: "Return", X: value},
		{K: "ExprStmt", X: concrete}, {K: "ExprStmt", X: inc}}}
	m := &Node{K: "Method", Body: body}
	cd := code{owner: owner, member: m, library: true}
	erasedFields(cd, erasedDecls{}, ConvertName)
	if assign.Lhs.K != "GetField" || assign.Rhs.K != "DynCast" || assign.Rhs.DType != "Object_" {
		t.Fatalf("write: %+v rhs %+v", assign.Lhs, assign.Rhs)
	}
	ret := body.Stmts[1].X
	if ret.K != "DCall" || ret.Callee != "javaCast!(E)" || ret.Args[0] != value || ret.Args[1].C != StringConst(
		"java.lang.Object") || ret.Facts[ErasedFact] != sigObject || ret.Facts[ErasedDFact] != "Object_" {
		t.Fatalf("read: %+v", ret)
	}
	if c := body.Stmts[2].X; c.K != "DCall" || c.Callee != "javaCast!(Integer)" || c.Args[1].C != StringConst(
		"java.lang.Integer") {
		t.Fatalf("read as Integer: %+v", c)
	}
	if body.Stmts[3].X.K != "Refused" {
		t.Fatalf("++ of an erased field: %+v", body.Stmts[3].X)
	}
	// a read the context converts to Object is the storage, with no cast either way
	wrapped := erasedCast(cd, erasedDecls{}, asObject, sigObject, ConvertName)
	if out := toObject(cd, erasedDecls{}, wrapped, ConvertName); out != asObject || out.T != sigObject {
		t.Fatalf("read as Object: %+v", out)
	}
	// a read as a String has no reference cast (R14)
	if out := erasedCast(cd, erasedDecls{}, read(sigString), sigObject, ConvertName); out.K != "Refused" {
		t.Fatalf("read as String: %+v", out)
	}
}

// CL98: an argument to a member template's type variable whose type is a subclass of javac's inferred argument is
// cast up to it (Collections.<Map.Entry<K,V>>singleton(new SimpleImmutableEntry<>(k, v))), so D instantiates what
// javac did; an argument of the inferred type itself, or a variable's value, passes as it is.
func TestArgumentCastUpToTheInferredType(t *testing.T) {
	owner := &Node{K: "Type", Sym: "T:p.Box"}
	c := &calls{cd: code{owner: owner, member: &Node{K: "Method"}, library: true}, decls: erasedDecls{}}
	entry := &Node{K: "New", T: "Ljava/util/AbstractMap$SimpleImmutableEntry<TK;TV;>;"}
	call := &Node{K: "Call", Sym: "M:java.util.Collections.singleton(Ljava/lang/Object;)Ljava/util/Set;",
		Args: []*Node{entry}, Inferred: []string{"T=Ljava/util/Map$Entry<TK;TV;>;"}}
	up := inferredUpcast(c, call, "TT;", entry)
	if up == nil || up.K != "DynCast" || up.DType != "MapEntry!(K, V)" || up.X != entry {
		t.Fatalf("upcast: %+v", up)
	}
	same := &Node{K: "Local", Local: "L1", T: "Ljava/util/Map$Entry<TK;TV;>;"}
	if up := inferredUpcast(c, call, "TT;", same); up != nil {
		t.Fatalf("the inferred type itself: %+v", up)
	}
	if up := inferredUpcast(c, call, "TT;", &Node{K: "Local", Local: "L2", T: "TE;"}); up != nil {
		t.Fatalf("a variable's value: %+v", up)
	}
	if up := inferredUpcast(c, call, "[TT;", entry); up != nil {
		t.Fatalf("an array parameter: %+v", up)
	}
}

// CL99: `new T[a][b]` and `new T[n][]` are D's multidimensional creation when every dimension after the first is
// quiet (Java evaluates them all before it checks any); float, double and char allocated to the last dimension stay
// refused (D's start values); an element of an array of arrays is read when its index has no effect.
func TestMultidimensionalArrays(t *testing.T) {
	lit := func(v string) *Node { return &Node{K: "Lit", T: "I", C: v} }
	call := &Node{K: "Call", Sym: "M:p.C.n()I", T: "I"}
	for _, c := range []struct {
		n    *Node
		want bool
	}{
		{&Node{K: "NewArray", T: "[[I", Dims: []*Node{lit("8"), lit("256")}}, true},
		{&Node{K: "NewArray", T: "[[I", Dims: []*Node{call}}, true},
		{&Node{K: "NewArray", T: "[[I", Dims: []*Node{lit("8"), call}}, false},
		{&Node{K: "NewArray", T: "[[D", Dims: []*Node{lit("8"), lit("2")}}, false},
		{&Node{K: "NewArray", T: "[[D", Dims: []*Node{lit("8")}}, true},
		{&Node{K: "NewArray", T: "[[[J", Dims: []*Node{lit("2"), &Node{K: "Local", Local: "L1", T: "I"},
			&Node{K: "Binary", Op: "+", L: lit("1"), R: lit("2"), T: "I"}}}, true},
	} {
		if got := multiArray(libraryDecls{}, c.n); got != c.want {
			t.Errorf("%s %d dims: %v, want %v", c.n.T, len(c.n.Dims), got, c.want)
		}
	}
	if multiArray(nil, &Node{K: "NewArray", T: "[[I", Dims: []*Node{lit("1"), lit("2")}}) {
		t.Error("outside the whole-library compile")
	}
	tables := &Node{K: "Local", Local: "L1", T: "[[I"}
	row := &Node{K: "CheckedIndex", X: tables, I: &Node{K: "Local", Local: "L2", T: "I"}}
	if !quietElement(row) {
		t.Error("tables[k]")
	}
	if quietElement(&Node{K: "CheckedIndex", X: tables, I: &Node{K: "IncDec", Op: "post++",
		X: &Node{K: "Local", Local: "L2", T: "I"}, T: "I"}}) {
		t.Error("tables[k++] read twice")
	}
}

// CL100: a Preconditions check whose last argument is a formatter field library.json names (or null) takes the
// field's template argument and drops it; another formatter leaves the call as it is.
func TestPreconditionsFormatterIsDropped(t *testing.T) {
	formatter := func(name string) *Node {
		return &Node{K: "GetStatic", Sym: "F:jdk.internal.util.Preconditions." + name + ":Ljava/util/function/BiFunction;",
			T: "Ljava/util/function/BiFunction;"}
	}
	sym := "M:jdk.internal.util.Preconditions.checkFromIndexSize(IIILjava/util/function/BiFunction;)I"
	args := func(last *Node) []*Node {
		return []*Node{{K: "Local", Local: "L1", T: "I"}, {K: "Local", Local: "L2", T: "I"}, {K: "Local", Local: "L3",
			T: "I"}, last}
	}
	aioobe := &Node{K: "Call", Sym: sym, Args: args(formatter("AIOOBE_FORMATTER")), T: "I"}
	none := &Node{K: "Call", Sym: sym, Args: args(&Node{K: "Lit", T: sigNull}), T: "I"}
	other := &Node{K: "Call", Sym: sym, Args: args(&Node{K: "Local", Local: "L4", T: "Ljava/util/function/BiFunction;"}),
		T: "I"}
	body := &Node{K: "Block", Stmts: []*Node{{K: "ExprStmt", X: aioobe}, {K: "ExprStmt", X: none},
		{K: "ExprStmt", X: other}}}
	c := &calls{}
	c.formatterScan(code{owner: &Node{K: "Type", Sym: "T:java.util.zip.CRC32"}, member: &Node{K: "Method", Body: body},
		library: true})
	if c.formatters[aioobe] != "AIOOBE" || !c.formatterArgs[aioobe.Args[3]] || c.formatters[none] != "IOOBE" {
		t.Fatalf("formatters %v, args %v", c.formatters, c.formatterArgs)
	}
	if _, ok := c.formatters[other]; ok {
		t.Fatal("a formatter that isn't a Preconditions field")
	}
}

// CL95, the other way: a non-private field takes the `_` when a subclass declares an instance method of its name
// (Traverser's `next` beside KeyIterator#next()), which D's lookup would find in the subclass first.
func TestFieldHiddenBySubclassMethodTakesUnderscore(t *testing.T) {
	base := &declType{id: "p.Traverser", node: &Node{K: "Type", Sym: "T:p.Traverser"}}
	sub := &declType{id: "p.KeyIterator", node: &Node{K: "Type", Sym: "T:p.KeyIterator", Super: "Lp/Traverser<TK;TV;>;",
		Members: []*Node{{K: "Method", Role: "method", Name: "next"}, {K: "Method", Role: "method", Name: "of",
			Mods: []string{"static"}}}}}
	d := &declarer{types: []*declType{base, sub}, byID: map[string]*declType{base.id: base, sub.id: sub}}
	below := d.subtypeMethods()
	if !below["p.Traverser"]["next"] || below["p.Traverser"]["of"] || len(below["p.KeyIterator"]) != 0 {
		t.Fatalf("below: %v", below)
	}
}
