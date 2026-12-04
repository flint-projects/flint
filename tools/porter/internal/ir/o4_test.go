// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"fmt"
	"strings"
	"testing"
)

func TestMentionsTypeVar(t *testing.T) {
	vars := map[string]bool{"E": true}
	for sig, want := range map[string]bool{
		"TE;": true, "[TE;": true, "Ljava/util/List<TE;>;": true, "Ljava/util/Map<Ljava/lang/String;+TE;>;": true,
		"Lp/Outer<TE;>.Inner;": true, "!+TE;": true, "&Ljava/lang/Object;&TE;": true,
		"I": false, "TK;": false, "Lp/BYTE;": false, "Lp/TE;": false, "Ljava/util/List<*>;": false, "": false,
		"Ljava/util/Map<TK;TV;>;": false,
	} {
		if got := MentionsTypeVar(sig, vars); got != want {
			t.Errorf("MentionsTypeVar(%q) = %v, want %v", sig, got, want)
		}
	}
}

// o4Fixture is a stage-L generic class Box<E> with a field and methods; mutate adjusts it per case.
func o4Fixture(plan string, mutate func(t *Node)) (*Corpus, *Node) {
	ret := func(x *Node) *Node { return &Node{K: "Block", Stmts: []*Node{{K: "Return", X: x}}} }
	this := func() *Node { return &Node{K: "This", T: "Lp/Box<TE;>;"} }
	t := &Node{K: "Type", Sym: "T:p.Box", Name: "Box", JavaKind: "class", Nesting: "top", Element: "p.Box",
		DName: "Box", DKind: "class", Super: "Ljava/lang/Object;",
		TypeParams: []*Node{{K: "TypeParam", Sym: "TV:p.Box:E", Name: "E"}},
		Members: []*Node{
			{K: "Field", Sym: "F:p.Box.count:I", Name: "count", Type: "I", Element: "p.Box#count", DName: "count",
				DType: "int", DMods: []string{"private"}},
			{K: "Method", Sym: "M:p.Box.size()I", Role: "method", Name: "size", Returns: "I", Element: "p.Box#size()",
				DName: "size", DType: "int", Body: ret(&Node{K: "GetField", Sym: "F:p.Box.count:I", T: "I", Recv: this()})},
			{K: "Method", Sym: "M:p.Box.pick(Ljava/lang/Object;)Ljava/lang/Object;", Role: "method", Name: "pick",
				Returns: "TE;", Element: "p.Box#pick(E)", DName: "pick", DType: "E",
				Params: []*Node{{K: "Param", Local: "L1", Name: "e", Type: "TE;", DType: "E"}},
				Body:   ret(&Node{K: "Local", Local: "L1", T: "TE;"})},
			{K: "Method", Sym: "M:p.Box.twice(I)I", Role: "method", Name: "twice", Returns: "I", Element: "p.Box#twice(int)",
				DName: "twice", DType: "int", DMods: []string{"static"},
				Params: []*Node{{K: "Param", Local: "L1", Name: "x", Type: "I", DType: "int"}},
				Body:   ret(&Node{K: "Local", Local: "L1", T: "I"})},
			{K: "Method", Sym: "M:p.Box.first(Ljava/lang/Object;)Ljava/lang/Object;", Role: "method", Name: "first",
				Returns: "TE;", Element: "p.Box#first(E)", DName: "first", DType: "E", DMods: []string{"final"},
				Params: []*Node{{K: "Param", Local: "L1", Name: "e", Type: "TE;", DType: "E"}},
				Body:   ret(&Node{K: "Local", Local: "L1", T: "TE;"})},
		}}
	if plan != "" {
		t.Facts = map[string]string{O4Name: plan}
	}
	if mutate != nil {
		mutate(t)
	}
	u := &Unit{Schema: Schema, Name: "p.Box", Decls: []*Node{t}}
	return &Corpus{Header: Header{Schema: Schema, Stage: StageL, Units: []string{"p.Box"}}, World: World{Schema: Schema},
		Units: []*Unit{u}}, t
}

func runO4(t *testing.T, c *Corpus) {
	t.Helper()
	o := Options{Passes: []string{O4Name}, Initial: []string{"fir"}}
	if _, err := Default().Run(&State{Corpus: c}, o); err != nil {
		t.Fatal(err)
	}
}

func member(t *Node, name string) *Node {
	for _, m := range t.Members {
		if m.DName == name {
			return m
		}
	}
	return nil
}

// E1 with the plan on: size and count move (size reads count through this), the static twice too; pick and first
// stay; F1 makes the façade's final first a ()-template, never the virtual pick.
func TestO4SplitsTheMembersFreeOfTheTypeVariables(t *testing.T) {
	c, box := o4Fixture(O4PlanOn, nil)
	runO4(t, c)
	u := c.Units[0]
	if len(u.Decls) != 2 || u.Decls[1].DName != "ErasedBox" || u.Decls[1].By != O4Name {
		t.Fatalf("no engine after the façade: %d decls", len(u.Decls))
	}
	engine := u.Decls[1]
	var moved []string
	for _, m := range engine.Members {
		moved = append(moved, m.DName)
		if m.Facts[O4Name] != "engine" {
			t.Errorf("%s: fact %q", m.DName, m.Facts[O4Name])
		}
	}
	if strings.Join(moved, ",") != "count,size,twice" {
		t.Errorf("moved %v", moved)
	}
	if strings.Join(box.Bases, ",") != "ErasedBox" || !contains(engine.DMods, "abstract") {
		t.Errorf("bases %v, engine mods %v", box.Bases, engine.DMods)
	}
	if !IsLazy(member(box, "first")) || IsLazy(member(box, "pick")) {
		t.Errorf("F1: first lazy %v, pick lazy %v", IsLazy(member(box, "first")), IsLazy(member(box, "pick")))
	}
	// first(E) takes an E: a scalar instance keeps it a function (literal narrowing)
	if got := LazyUnlessScalar(member(box, "first")); len(got) != 1 || got[0] != "E" {
		t.Errorf("first: lazy unless scalar %v", got)
	}
	if !strings.HasPrefix(box.Facts[O4Name], "split: 3 members to ErasedBox") {
		t.Errorf("decision %q", box.Facts[O4Name])
	}
	// the engine passes the invariants (the hand-made fixture itself has no source positions or world)
	for _, p := range Verify(c) {
		if p.Inv != "pos" && strings.HasPrefix(p.Path, "/decls[1]") {
			t.Error(p)
		}
	}
}

// Without the plan's choice F1 alone applies; with "off" nothing does.
func TestO4PlanChoices(t *testing.T) {
	c, box := o4Fixture("", nil)
	runO4(t, c)
	if len(c.Units[0].Decls) != 1 || !IsLazy(member(box, "twice")) || !IsLazy(member(box, "first")) {
		t.Errorf("F1 only: decls %d, twice %v, first %v", len(c.Units[0].Decls), IsLazy(member(box, "twice")),
			IsLazy(member(box, "first")))
	}
	c, box = o4Fixture(O4PlanOff, nil)
	runO4(t, c)
	if len(c.Units[0].Decls) != 1 || IsLazy(member(box, "twice")) || box.Facts[O4Name] != "off: the plan opts out" {
		t.Errorf("off: decls %d, twice %v, fact %q", len(c.Units[0].Decls), IsLazy(member(box, "twice")),
			box.Facts[O4Name])
	}
}

// The engine split's refusals, each with its reason.
func TestO4SplitRefusals(t *testing.T) {
	for want, mutate := range map[string]func(t *Node){
		"the superclass is generic": func(t *Node) { t.Super = "Lp/Base<TE;>;"; t.Bases = []string{"Base!(E)"} },
		"a constructor passes arguments to the superclass": func(t *Node) {
			t.Super, t.Bases = "Lp/Base;", []string{"Base"}
			t.Members = append(t.Members, &Node{K: "Method", Sym: "M:p.Box.<init>(I)V", Role: "ctor",
				Element: "p.Box#<init>(int)",
				Params:  []*Node{{K: "Param", Local: "L1", Name: "n", Type: "I", DType: "int"}},
				Body: &Node{K: "Block", Stmts: []*Node{{K: "CtorCall", Kind: "super", Sym: "M:p.Base.<init>(I)V",
					Args: []*Node{{K: "Local", Local: "L1", T: "I"}}}}}})
		},
		"a port:hand block": func(t *Node) {
			t.Members = append(t.Members, &Node{K: "HandBlock", Text: "int extra;", Digest: "x"})
		},
		"a interface":                func(t *Node) { t.DKind = "interface" },
		"no declared member is free": func(t *Node) { t.Members = []*Node{t.Members[2]} },
	} {
		c, box := o4Fixture(O4PlanOn, mutate)
		runO4(t, c)
		if len(c.Units[0].Decls) != 1 || !strings.Contains(box.Facts[O4Name], "not split: "+want) {
			t.Errorf("%s: decls %d, decision %q", want, len(c.Units[0].Decls), box.Facts[O4Name])
		}
	}
}

// A member that references one staying in the façade stays too: the engine can't see the façade.
func TestO4KeepsMembersThatReferenceTheFacade(t *testing.T) {
	c, box := o4Fixture(O4PlanOn, func(t *Node) {
		t.Members = append(t.Members, &Node{K: "Method", Sym: "M:p.Box.usesPick()Z", Role: "method", Name: "usesPick",
			Returns: "Z", Element: "p.Box#usesPick()", DName: "usesPick", DType: "bool",
			Body: &Node{K: "Block", Stmts: []*Node{{K: "ExprStmt", X: &Node{K: "Call", T: "Ljava/lang/Object;",
				Sym: "M:p.Box.pick(Ljava/lang/Object;)Ljava/lang/Object;", Recv: &Node{K: "This", T: "Lp/Box<TE;>;"},
				Args: []*Node{{K: "Lit", T: "N"}}}}}}})
	})
	runO4(t, c)
	if member(box, "usesPick") == nil || member(c.Units[0].Decls[1], "usesPick") != nil {
		t.Error("usesPick moved to the engine though it calls the façade's pick")
	}
}

// F1's legality: a virtual member, a member of an overload set with a virtual one, a delegate or variadic
// parameter, an address taken by a method reference, and an override stay functions.
func TestO4FacadeRuleLegality(t *testing.T) {
	cases := map[string]func(t *Node){
		"overload set with a virtual member": func(t *Node) {
			t.Members = append(t.Members, &Node{K: "Method", Sym: "M:p.Box.twice(J)J", Role: "method", Name: "twice",
				Returns: "J", Element: "p.Box#twice(long)", DName: "twice", DType: "long",
				Params: []*Node{{K: "Param", Local: "L1", Name: "x", Type: "J", DType: "long"}},
				Body:   &Node{K: "Block"}})
		},
		"delegate parameter": func(t *Node) { member(t, "twice").Params[0].DType = "int delegate(int) @safe" },
		"variadic parameter": func(t *Node) { member(t, "twice").Varargs = true },
		"override":           func(t *Node) { member(t, "twice").DMods = []string{"static", "override"} },
	}
	for name, mutate := range cases {
		c, box := o4Fixture("", mutate)
		runO4(t, c)
		if IsLazy(member(box, "twice")) {
			t.Errorf("%s: twice became a ()-template", name)
		}
		if !IsLazy(member(box, "first")) {
			t.Errorf("%s: first is no ()-template", name)
		}
	}
	c, box := o4Fixture("", nil)
	c.Units = append(c.Units, &Unit{Name: "p.User", Decls: []*Node{{K: "Type", Sym: "T:p.User", Members: []*Node{
		{K: "Method", Body: &Node{K: "Block", Stmts: []*Node{{K: "ExprStmt", X: &Node{K: "MethodRef",
			Sym: "M:p.Box.twice(I)I"}}}}}}}}})
	runO4(t, c)
	if IsLazy(member(box, "twice")) {
		t.Error("twice became a ()-template though a method reference takes its address")
	}
}

// fixedSets is an InstanceSets the points-to analysis would supply (graalvm-design.md G2).
type fixedSets struct {
	args [][]string
	open bool
}

func (f fixedSets) Instances(string) ([][]string, bool) { return f.args, f.open }

// E1 by evidence: without a plan choice, a closed type instantiated with two distinct arguments splits, one with one
// keeps F1 only; the corpus scan over-approximates (a use through the type's own variable opens it), and a supplied
// InstanceSets replaces it.
func TestO4SplitsByInstantiationEvidence(t *testing.T) {
	use := func(args ...string) *Unit {
		var ms []*Node
		for i, a := range args {
			ms = append(ms, &Node{K: "Field", Sym: fmt.Sprintf("F:p.User.f%d:Lp/Box;", i), Type: "Lp/Box<" + a + ">;"})
		}
		return &Unit{Name: "p.User", Decls: []*Node{{K: "Type", Sym: "T:p.User", Members: ms}}}
	}
	closed := func(t *Node) { // no `this` of Box<E> in a value position, so the corpus scan sees only the uses
		t.Members = t.Members[:2]
	}
	for _, tc := range []struct {
		args  []string
		split bool
	}{{[]string{"Ljava/lang/String;", "Ljava/lang/Integer;"}, true}, {[]string{"Ljava/lang/String;"}, false}} {
		c, box := o4Fixture("", closed)
		c.Units = append(c.Units, use(tc.args...))
		runO4(t, c)
		if got := len(c.Units[0].Decls) == 2; got != tc.split {
			t.Errorf("%v: split %v, decision %q", tc.args, got, box.Facts[O4Name])
		}
	}
	c, box := o4Fixture("", closed)
	if _, err := Default().Run(&State{Corpus: c, Instances: fixedSets{args: [][]string{{"I"}, {"J"}}}},
		Options{Passes: []string{O4Name}, Initial: []string{"fir"}}); err != nil {
		t.Fatal(err)
	}
	if len(c.Units[0].Decls) != 2 || !strings.Contains(box.Facts[O4Name], "instances: 2") {
		t.Errorf("supplied sets: decision %q", box.Facts[O4Name])
	}
	c, box = o4Fixture("", func(t *Node) { closed(t); t.Mods = []string{"public"} })
	c.Units = append(c.Units, use("Ljava/lang/String;", "Ljava/lang/Integer;"))
	runO4(t, c)
	if len(c.Units[0].Decls) != 1 || !strings.Contains(box.Facts[O4Name], "open") {
		t.Errorf("a public type splits only by plan: decision %q", box.Facts[O4Name])
	}
}

// G2's sets: an instantiation only an unreachable method makes (here its result type) is no evidence for E1.
func TestReachableInstancesSkipUnreachableMethods(t *testing.T) {
	user := &Unit{Name: "p.User", Decls: []*Node{{K: "Type", Sym: "T:p.User", Members: []*Node{
		{K: "Method", Sym: "M:p.User.live()Lp/Box;", Returns: "Lp/Box<Ljava/lang/String;>;"},
		{K: "Method", Sym: "M:p.User.dead()Lp/Box;", Returns: "Lp/Box<Ljava/lang/Integer;>;"}}}}}
	c, _ := o4Fixture("", func(t *Node) { t.Members = t.Members[:2] })
	c.Units = append(c.Units, user)
	box := c.Units[0].Decls[0].Sym
	if args, open := CorpusInstances(c).Instances(box); len(args) != 2 || open {
		t.Fatalf("corpus: %v %v", args, open)
	}
	args, open := ReachableInstances(c, map[string]bool{"M:p.User.dead()Lp/Box;": true}).Instances(box)
	if len(args) != 1 || args[0][0] != "Ljava/lang/String;" || open {
		t.Fatalf("reachable: %v %v", args, open)
	}
}

// The whole-library compile (ADR-038 decision 2): a class of Object extends Object_, which E1's engine takes over as
// the façade's superclass; and a final function an interface of the corpus declares stays a function (F1).
func TestO4OnTheCompiledLibrary(t *testing.T) {
	c, box := o4Fixture(O4PlanOn, func(t *Node) { t.Bases = []string{"Object_", "Sized"} })
	runO4(t, c)
	if len(c.Units[0].Decls) != 2 {
		t.Fatalf("no split: %q", box.Facts[O4Name])
	}
	engine := c.Units[0].Decls[1]
	if len(engine.Bases) != 1 || engine.Bases[0] != "Object_" || box.Bases[0] != engine.DName ||
		hasWord(box.Bases, "Object_") {
		t.Fatalf("bases: façade %v, engine %v", box.Bases, engine.Bases)
	}
	c, box = o4Fixture("", nil)
	first := &Node{K: "Method", Sym: "M:p.Firsts.first(Ljava/lang/Object;)Ljava/lang/Object;", Role: "method",
		Name: "first", DName: "first", Params: []*Node{{K: "Param", Name: "e"}}}
	c.Units = append(c.Units, &Unit{Name: "p.Firsts", Decls: []*Node{{K: "Type", Sym: "T:p.Firsts",
		JavaKind: "interface", DKind: "interface", Members: []*Node{first}}}})
	runO4(t, c)
	if IsLazy(member(box, "first")) {
		t.Fatal("a final function an interface declares stays a function")
	}
	if !IsLazy(member(box, "twice")) {
		t.Fatalf("a static one still becomes a ()-template: %v", member(box, "twice").Facts)
	}
	// E1: a function an interface declares stays in the façade (D implements an interface in the declaring class)
	c, box = o4Fixture(O4PlanOn, nil)
	size := &Node{K: "Method", Sym: "M:p.Sized.size()I", Role: "method", Name: "size", DName: "size"}
	c.Units = append(c.Units, &Unit{Name: "p.Sized", Decls: []*Node{{K: "Type", Sym: "T:p.Sized",
		JavaKind: "interface", DKind: "interface", Members: []*Node{size}}}})
	runO4(t, c)
	if member(box, "size") == nil {
		t.Fatalf("size moved to the engine: %q", box.Facts[O4Name])
	}
}

func hasWord(list []string, w string) bool { return contains(list, w) }
