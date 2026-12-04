// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"strings"
	"testing"
)

// stringMemberDecls answers String's members as library.json's receiver intrinsics do (CL85): fn($0, $1...).
type stringMemberDecls struct{ libraryDecls }

func (stringMemberDecls) Callee(owner *Node, sym, recv string) (*CalleeFact, *Refusal) {
	switch sym {
	case "M:java.lang.String.indexOf(Ljava/lang/String;)I":
		return &CalleeFact{D: "javaIndexOf($0, $1)", Template: "javaIndexOf($0, $1)", Params: []string{sigString},
			Attrs:   []string{"pure", "nothrow"},
			Imports: []string{"javaIndexOf=flint.jdk.internal.stringmembers.javaIndexOf"}}, nil
	case "M:java.lang.String.trim()Ljava/lang/String;":
		return &CalleeFact{D: "javaTrim($0)", Template: "javaTrim($0)", Attrs: []string{"pure", "nothrow"},
			Imports: []string{"javaTrim=flint.jdk.internal.stringmembers.javaTrim"}}, nil
	}
	return nil, Refuse("undeclared member", "%s", sym)
}

// CL85: a String member on a String operand that isn't a variable: a literal, a call's result, another object's field
// or a parenthesized expression is the runtime function's first argument; a literal's toCharArray is its exact UTF-16
// units (a lone surrogate included, which R14's D string can't hold).
func TestStringMembersOnStringOperands(t *testing.T) {
	owner := &Node{K: "Type", Sym: "T:java.util.Scanner"}
	c := &calls{cd: code{owner: owner, member: &Node{K: "Method"}, library: true}, decls: stringMemberDecls{}}
	lit := &Node{K: "Lit", T: sigString, C: "s:61 62"}
	arg := &Node{K: "Local", T: sigString, Local: "L1"}
	call := &Node{K: "Call", Sym: "M:java.lang.String.indexOf(Ljava/lang/String;)I", Recv: lit, Args: []*Node{arg}, T: "I",
		Dispatch: "virtual"}
	if !stringOperand(lit) || receiverVariable(c.cd, lit) {
		t.Fatal("a literal is a String operand, not a variable")
	}
	out := c.stringOperandCall(call)
	if out.K != "DCall" || out.Text != "javaIndexOf($0, $1)" || out.Recv != lit || len(out.Args) != 1 {
		t.Fatalf("\"ab\".indexOf(s): %+v", out)
	}
	if !strings.Contains(strings.Join(owner.Imports, " "), "javaIndexOf=flint.jdk.internal.stringmembers.javaIndexOf") {
		t.Fatalf("imports: %v", owner.Imports)
	}
	// s.trim() on a call's result (B29's chained form for a class) is the runtime call over the result
	result := &Node{K: "DCall", Sym: "M:a.B.name()Ljava/lang/String;", Callee: "name", T: sigString}
	out = c.stringOperandCall(&Node{K: "Call", Sym: "M:java.lang.String.trim()Ljava/lang/String;", Recv: result,
		T: sigString, Dispatch: "virtual"})
	if out.K != "DCall" || out.Text != "javaTrim($0)" || out.Recv != result {
		t.Fatalf("name().trim(): %+v", out)
	}
	// ("\ud800ab").toCharArray(): the units as an array literal, the lone surrogate kept
	paren := &Node{K: "Lit", T: sigString, C: "s:d800 61 62", Parens: 1}
	out = c.stringOperandCall(&Node{K: "Call", Sym: "M:java.lang.String.toCharArray()[C", Recv: paren, T: "[C",
		Dispatch: "virtual"})
	if out.K != "NewArray" || out.T != "[C" || len(out.Elems) != 3 || out.Elems[0].C != "55296" || out.Elems[2].C != "98" {
		t.Fatalf("toCharArray: %+v", out)
	}
	// a member no row answers stays refused, with the form the census counts
	out = c.stringOperandCall(&Node{K: "Call", Sym: "M:java.lang.String.toUpperCase()Ljava/lang/String;", Recv: lit,
		T: sigString, Dispatch: "virtual"})
	if out.K != "Refused" || !strings.Contains(out.Form+out.Why, "toUpperCase of String") {
		t.Fatalf("toUpperCase: %+v", out)
	}
}

// CL84: `throw` of a call's result (a factory, Pattern's error(...)) is the throwable the call gives, through the
// runtime's null check (Java's `throw null` is a NullPointerException; D's dereferences it); outside the
// whole-library compile it stays refused.
func TestThrowOfACallsResult(t *testing.T) {
	owner := &Node{K: "Type", Sym: "T:java.util.regex.Pattern"}
	result := &Node{K: "DCall", Sym: "M:java.util.regex.Pattern.error(Ljava/lang/String;)Ljava/util/regex/PatternSyntaxException;",
		Callee: "error", T: "Ljava/util/regex/PatternSyntaxException;"}
	c := &control{cd: code{owner: owner, member: &Node{K: "Method"}, library: true}, decls: libraryDecls{}}
	n := c.throw(&Node{K: "Throw", X: result})
	if n.K != "Throw" || n.X.K != "DCall" || n.X.Callee != "javaRequireNonNull" || n.X.Args[0] != result ||
		n.X.T != result.T {
		t.Fatalf("throw error(...): %+v", n)
	}
	if !strings.Contains(strings.Join(owner.Imports, " "), "javaRequireNonNull=flint.java.internal.nullcheck.javaRequireNonNull") {
		t.Fatalf("imports: %v", owner.Imports)
	}
	// a parameter may be null (CertStore#handleException's `throw e`); a catch clause's variable never is
	param := &Node{K: "Local", Local: "L1", T: "Ljava/security/NoSuchAlgorithmException;"}
	if n := c.throw(&Node{K: "Throw", X: param}); n.X.K != "DCall" || n.X.Callee != "javaRequireNonNull" {
		t.Fatalf("throw of a parameter: %+v", n.X)
	}
	caught := &Node{K: "Local", Local: "L2", T: "Ljava/io/IOException;"}
	c.cd.member = &Node{K: "Method", Body: &Node{K: "Block", Stmts: []*Node{{K: "Try", Body: &Node{K: "Block"},
		Catches: []*Node{{K: "Catch", Var: &Node{K: "Var", Local: "L2"}, Body: &Node{K: "Block"}}}}}}}
	if n := c.throw(&Node{K: "Throw", X: caught}); n.X != caught {
		t.Fatalf("a rethrow: %+v", n.X)
	}
	hand := &control{cd: code{owner: &Node{K: "Type"}, member: &Node{K: "Method"}}, decls: libraryDecls{}}
	if n := hand.throw(&Node{K: "Throw", X: result}); n.K != "Refused" {
		t.Fatalf("hand pipeline: %+v", n)
	}
	// a String is no throwable, and a type variable's value (Optional.orElseThrow's supplier) stays refused
	if n := c.throw(&Node{K: "Throw", X: &Node{K: "DCall", Callee: "f", T: "TX;"}}); n.K != "Refused" {
		t.Fatalf("a type variable: %+v", n)
	}
}

// CL89: an in-expression update of a field of this object named once in an expression that calls nothing is B9's
// own target (`buf[count++] = b` with a field count); a call anywhere in the expression, or a second naming of the
// field, keeps it refused, as do a local's rules.
func TestFieldOwnTargets(t *testing.T) {
	this := func() *Node { return &Node{K: "This", T: "La/B;"} }
	count := func() *Node { return &Node{K: "GetField", Sym: "F:a.B.count:I", Recv: this(), T: "I"} }
	buf := &Node{K: "GetField", Sym: "F:a.B.buf:[B", Recv: this(), T: "[B"}
	inc := &Node{K: "IncDec", Op: "x++", X: count(), T: "I"}
	store := &Node{K: "Assign", Lhs: &Node{K: "ArrayGet", X: buf, I: inc, T: "B"},
		Rhs: &Node{K: "Local", Local: "L1", T: "B"}, T: "B"}
	m := &Node{K: "Method", Body: &Node{K: "Block", Stmts: []*Node{{K: "ExprStmt", X: store}}}}
	if got := ownTargets(code{member: m}); !got[inc] {
		t.Fatal("buf[count++] = b")
	}
	// the field named again: `buf[count++] = (byte) count`
	store.Rhs = &Node{K: "Conv", Kind: "narrow", X: count(), T: "B"}
	if got := ownTargets(code{member: m}); got[inc] {
		t.Fatal("count named twice")
	}
	// a call in the expression may read the field: `buf[count++] = read()`
	store.Rhs = &Node{K: "Call", Sym: "M:a.B.read()B", T: "B"}
	if got := ownTargets(code{member: m}); got[inc] {
		t.Fatal("a call beside the update")
	}
	// a local's update beside a call stays B9's
	local := &Node{K: "IncDec", Op: "x++", X: &Node{K: "Local", Local: "L2", T: "I"}, T: "I"}
	store.Lhs.I = local
	if got := ownTargets(code{member: m}); !got[local] {
		t.Fatal("a local beside a call")
	}
}

// CL86's stores: a whole-statement write of another object's field whose value has no effect and can't throw.
func TestSimpleValueOfAStore(t *testing.T) {
	this := &Node{K: "This", T: "La/B;"}
	for _, ok := range []*Node{{K: "Lit", T: "N"}, {K: "Local", Local: "L1"},
		{K: "GetField", Sym: "F:a.B.x:I", Recv: this},
		{K: "Binary", Op: "+", L: &Node{K: "Local", Local: "L1"}, R: &Node{K: "Lit", T: "I", C: "1"}}} {
		if !simpleValue(ok) {
			t.Fatalf("simple: %+v", ok)
		}
	}
	for _, bad := range []*Node{{K: "Call", Sym: "M:a.B.f()I"}, {K: "New", T: "La/B;"},
		{K: "Binary", Op: "/", L: &Node{K: "Local", Local: "L1"}, R: &Node{K: "Local", Local: "L2"}},
		{K: "GetField", Sym: "F:a.B.x:I", Recv: &Node{K: "Local", Local: "L3"}},
		{K: "Conv", Kind: "unbox", X: &Node{K: "Local", Local: "L1"}}} {
		if simpleValue(bad) {
			t.Fatalf("not simple: %+v", bad)
		}
	}
}

// typeDecls spell a class type by its simple name (CL93's test).
type typeDecls struct{ libraryDecls }

func (typeDecls) TypeD(owner, member *Node, sig string) (string, []string, *Refusal) {
	name := strings.TrimSuffix(sig[strings.LastIndex(sig, "/")+1:], ";")
	return name, []string{name + "=flint.jdk.a." + strings.ToLower(name) + "." + name}, nil
}

// CL93: a conditional whose arms are two classes is typed as javac's result type, each arm cast to it (D finds no
// common type for siblings); a generic arm stays refused.
func TestConditionalOfTwoClassesIsItsResultType(t *testing.T) {
	owner := &Node{K: "Type", Sym: "T:a.Lock"}
	o := &operators{cd: code{owner: owner, member: &Node{K: "Method"}, library: true}, decls: typeDecls{}}
	fair := &Node{K: "New", T: "La/FairSync;"}
	unfair := &Node{K: "New", T: "La/NonfairSync;"}
	n := o.cond(&Node{K: "Cond", Cond: &Node{K: "Local", T: "Z", Local: "L1"}, Then: fair, Else: unfair, T: "La/Sync;"})
	if n.K != "Cond" || n.Then.K != "DynCast" || n.Then.DType != "Sync" || n.Then.X != fair || n.Else.K != "DynCast" ||
		n.Else.X != unfair {
		t.Fatalf("fair ? new FairSync() : new NonfairSync(): %+v", n)
	}
	g := o.cond(&Node{K: "Cond", Cond: &Node{K: "Local", T: "Z", Local: "L1"}, Then: &Node{K: "New", T: "La/A<TE;>;"},
		Else: unfair, T: "La/Sync;"})
	if g.K != "Refused" {
		t.Fatalf("a generic arm: %+v", g)
	}
}
