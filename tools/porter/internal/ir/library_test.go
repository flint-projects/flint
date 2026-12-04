// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"strings"
	"testing"
)

// ADR-038 decision 2 (R5 and R23 for compiled code): boxing and unboxing are Java's own calls, which the calls pass
// resolves to the compiled classes and whose receiver check throws NullPointerException for null.
func TestLibraryBoxingIsJavasCalls(t *testing.T) {
	x := &Node{K: "Local", T: "I", Local: "L1"}
	box := boxCall(&Node{K: "Conv", Kind: "box", T: "Ljava/lang/Integer;"}, x, "Ljava/lang/Integer;")
	if box.K != "Call" || box.Sym != "M:java.lang.Integer.valueOf(I)Ljava/lang/Integer;" || len(box.Args) != 1 {
		t.Fatalf("box: %+v", box)
	}
	y := &Node{K: "Local", T: "Ljava/lang/Character;", Local: "L2"}
	unbox := unboxCall(&Node{K: "Conv", Kind: "unbox", T: "C"}, y, "C")
	if unbox.K != "Call" || unbox.Sym != "M:java.lang.Character.charValue()C" || unbox.Recv != y {
		t.Fatalf("unbox: %+v", unbox)
	}
	if r := boxCall(&Node{K: "Conv"}, &Node{K: "Local", T: "J"}, "Ljava/lang/Integer;"); r.K != "Refused" {
		t.Fatalf("boxing a long to Integer: %+v", r)
	}
}

// libraryDecls is a whole-library compile's facts for the tests: Object is Object_, an interface or type variable
// converts by D's dynamic cast, String doesn't convert.
type libraryDecls struct{ Decls }

func (libraryDecls) LibraryMode() bool { return true }
func (libraryDecls) Throwable(owner *Node) bool {
	return owner != nil && owner.Name == "java.lang.NullPointerException"
}
func (libraryDecls) ValueType(sig string) bool          { return false }
func (libraryDecls) IsAny(owner *Node, sig string) bool { return false }
func (libraryDecls) ObjectConversion(owner *Node, sig string) (bool, string, []string, *Refusal) {
	switch {
	case sig == sigString:
		return false, "", nil, Refuse("R23", "a String isn't an Object_")
	case strings.HasPrefix(sig, "Ljava/util/concurrent/"):
		return false, "", nil, nil // a library class converts implicitly
	}
	return true, "Object_", []string{"Object_=flint.jdk.java.lang.object.Object_"}, nil
}

// ADR-038 (a wildcard's Object instance): Java's == on references whose D instances are unrelated compares them as
// the root class; the same parameterized type, or a non-generic pair, compares as written.
func TestLibraryIdentityOfUnrelatedInstances(t *testing.T) {
	owner := &Node{K: "Type", Sym: "T:java.util.concurrent.ConcurrentHashMap$CollectionView"}
	o := &operators{cd: code{owner: owner, member: &Node{K: "Method"}, library: true}, decls: libraryDecls{}}
	c := &Node{K: "Local", T: "Ljava/util/Collection<*>;", Local: "L1"}
	this := &Node{K: "This", T: "Ljava/util/concurrent/ConcurrentHashMap$CollectionView<TK;TV;TE;>;"}
	out := o.equality(&Node{K: "Binary", Op: "!=", L: c, R: this, T: "Z"})
	if out.K != "Is" || !out.Neg || out.L.K != "DynCast" || out.L.DType != "Object_" || out.R != this {
		t.Fatalf("c != this: %+v L %+v", out, out.L)
	}
	same := &Node{K: "Local", T: "Ljava/util/Collection<*>;", Local: "L2"}
	if out := o.equality(&Node{K: "Binary", Op: "==", L: c, R: same, T: "Z"}); out.K != "Is" || out.L != c || out.R != same {
		t.Fatalf("one type: %+v", out)
	}
	plain := &Node{K: "Local", T: "Ljava/lang/Thread;", Local: "L3"}
	if out := o.equality(&Node{K: "Binary", Op: "==", L: plain, R: &Node{K: "Local", T: "Ljava/lang/Runnable;"},
		T: "Z"}); out.K != "Is" || out.L != plain {
		t.Fatalf("non-generic: %+v", out)
	}
}

// A static field's reader spells the declaration's name: Pattern.accept is accept_ beside Pattern#accept(int, String).
func TestStaticFieldReadersSpellTheDeclaredName(t *testing.T) {
	dt := &declType{names: map[string]string{"accept": "accept_"}}
	if d := dt.dname("accept"); d != "accept_" {
		t.Fatalf("accept: %q", d)
	}
	if d := dt.dname("lastAccept"); d != "lastAccept" {
		t.Fatalf("lastAccept: %q", d)
	}
}

// ADR-038 decision 2: Comparable<Object>'s compareTo(T) takes Object_, so an interface argument casts to it; a
// method's own type variable, or a receiver with another argument, leaves D's instance to check it.
func TestObjectInstanceOfAClassTypeVariable(t *testing.T) {
	recv := &Node{K: "Local", T: "Ljava/lang/Comparable<Ljava/lang/Object;>;"}
	call := &Node{K: "Call", Sym: "M:java.lang.Comparable.compareTo(Ljava/lang/Object;)I", Recv: recv}
	if !objectInstance(call, "TT;") {
		t.Fatal("Comparable<Object>.compareTo(T)")
	}
	call.Inferred = []string{"T=Ljava/lang/Object;"}
	if objectInstance(call, "TT;") {
		t.Fatal("a method's own T")
	}
	other := &Node{K: "Call", Sym: call.Sym, Recv: &Node{K: "Local", T: "Ljava/lang/Comparable<Ljava/lang/String;>;"}}
	if objectInstance(other, "TT;") {
		t.Fatal("Comparable<String>")
	}
	inherited := &Node{K: "Call", Sym: "M:java.util.Collection.add(Ljava/lang/Object;)Z",
		Recv: &Node{K: "Local", T: "Ljava/util/List<Ljava/lang/Object;>;"}}
	if objectInstance(inherited, "TE;") {
		t.Fatal("a supertype's method: its type variable isn't the receiver's")
	}
}

// JLS 5.1.11 in the whole-library compile: a primitive operand of + converts through the tree's javaString; a byte
// widens to int first (D would take it for a char); outside library mode it stays refused.
func TestLibraryStringConversionOfPrimitives(t *testing.T) {
	owner := &Node{K: "Type", Sym: "T:p.C"}
	o := &operators{cd: code{owner: owner, member: &Node{K: "Method"}, library: true}, decls: libraryDecls{}}
	str := &Node{K: "Lit", T: sigString, C: "s:n="}
	b := &Node{K: "Local", T: "B", Local: "L1"}
	out := o.concat(&Node{K: "Concat", T: sigString, Args: []*Node{str, {K: "Conv", Kind: "string", X: b, T: sigString}}})
	if out.K != "Cat" || out.Args[1].K != "DCall" || out.Args[1].Callee != "javaString" ||
		out.Args[1].Args[0].K != "Cast" || out.Args[1].Args[0].T != "I" {
		t.Fatalf("byte: %+v", out)
	}
	if !contains(owner.Imports, "javaString="+LibraryStringModule+".javaString") {
		t.Fatalf("import: %v", owner.Imports)
	}
	hand := &operators{cd: code{owner: owner, member: &Node{K: "Method"}}, decls: libraryDecls{}}
	if r := hand.concat(&Node{K: "Concat", T: sigString, Args: []*Node{str, {K: "Conv", Kind: "string",
		X: &Node{K: "Local", T: "I"}, T: sigString}}}); r.K != "Refused" {
		t.Fatalf("hand mode: %+v", r)
	}
}

// B9 in the whole-library compile: an assignment or ++/-- of a local named nowhere else in its statement's expression
// may stand inside the expression; a local read again there, or a boolean assignment, stays refused.
func TestLibraryInExpressionWritesOfALocal(t *testing.T) {
	local := func(id, sig string) *Node { return &Node{K: "Local", Local: id, T: sig} }
	read := &Node{K: "Assign", Lhs: local("L1", "I"), Rhs: &Node{K: "Call", T: "I"}, T: "I"}
	inc := &Node{K: "IncDec", Op: "++", X: local("L2", "I"), T: "I"}
	twice := &Node{K: "IncDec", Op: "++", X: local("L3", "I"), T: "I"}
	flag := &Node{K: "Assign", Lhs: local("L4", "Z"), Rhs: &Node{K: "Call", T: "Z"}, T: "Z"}
	body := &Node{K: "Block", Stmts: []*Node{
		{K: "While", Cond: &Node{K: "Binary", Op: ">", L: read, R: &Node{K: "Lit", T: "I", C: "0"}, T: "Z"},
			Body: &Node{K: "Block"}},
		{K: "ExprStmt", X: &Node{K: "Assign", Lhs: &Node{K: "ArrayGet", X: local("L5", "[I"), I: inc}, Rhs: local("L6", "I")}},
		{K: "ExprStmt", X: &Node{K: "Binary", Op: "+", L: twice, R: local("L3", "I"), T: "I"}},
		{K: "If", Cond: &Node{K: "Unary", Op: "!", X: flag, T: "Z"}, Then: &Node{K: "Block"}}}}
	got := ownTargets(code{owner: &Node{K: "Type"}, member: &Node{K: "Method", Body: body}})
	if !got[read] || !got[inc] || got[twice] || got[flag] {
		t.Fatalf("read %v, index %v, read twice %v, boolean %v", got[read], got[inc], got[twice], got[flag])
	}
}

// M1: a static the compiled tree can't declare is javac's constant when it has one, or library.json's value
// (String.COMPACT_STRINGS); without either, or outside the whole-library compile, the refusal stands.
func TestLibraryConstantsOfUndeclaredStatics(t *testing.T) {
	r := Refuse("JDK internal without an engine binding", "x")
	mag := &Node{K: "GetStatic", Sym: "F:jdk.internal.math.DoubleConsts.SIGNIFICAND_WIDTH:I", T: "I", C: "53"}
	if out := constantOr(libraryDecls{}, mag, r, false); out.K != "Lit" || out.C != "53" {
		t.Fatalf("javac's constant: %+v", out)
	}
	compact := &Node{K: "GetStatic", Sym: "F:java.lang.String.COMPACT_STRINGS:Z", T: "Z"}
	if out := constantOr(libraryDecls{}, compact, r, false); out.K != "Lit" || out.C != "true" {
		t.Fatalf("library.json's value: %+v", out)
	}
	other := &Node{K: "GetStatic", Sym: "F:java.lang.String.CASE_INSENSITIVE_ORDER:Ljava/util/Comparator;", T: "Ljava/util/Comparator;"}
	if out := constantOr(libraryDecls{}, other, r, false); out.K != "Refused" {
		t.Fatalf("no value: %+v", out)
	}
	if out := constantOr(NoDecls{}, mag, r, false); out.K != "Refused" {
		t.Fatalf("hand mode: %+v", out)
	}
}

// library.json's callerClassNull: inside AccessController.doPrivileged, Reflection.getCallerClass() is null.
func TestCallerClassFoldsToNull(t *testing.T) {
	member := &Node{K: "Method", Element: "java.security.AccessController#doPrivileged(PrivilegedAction)"}
	c := &calls{cd: code{owner: &Node{K: "Type"}, member: member, library: true}, decls: libraryDecls{}}
	call := &Node{K: "Call", Sym: "M:jdk.internal.reflect.Reflection.getCallerClass()Ljava/lang/Class;", T: "Ljava/lang/Class;"}
	if out := c.expr(call, &scopes{}); out.K != "Lit" || out.T != sigNull {
		t.Fatalf("doPrivileged: %+v", out)
	}
}

// Q11a (cutover-2): a compiled throwable's synchronized (this) is its block alone, without the monitor engine.
func TestThrowableSynchronizedIsItsBody(t *testing.T) {
	owner := &Node{K: "Type", Name: "java.lang.NullPointerException"}
	c := &control{cd: code{owner: owner, member: &Node{K: "Method"}, library: true}, decls: libraryDecls{}}
	body := &Node{K: "Block", Stmts: []*Node{{K: "Return", X: &Node{K: "Lit", T: "I", C: "1"}}}}
	out := c.synchronized(&Node{K: "Synchronized", Lock: &Node{K: "This", T: "Ljava/lang/NullPointerException;"}, Body: body})
	if out.K != "Block" {
		t.Fatalf("got %s", out.K)
	}
}

type castDecls struct{ libraryDecls }

func (castDecls) TypeD(owner, member *Node, sig string) (string, []string, *Refusal) {
	return "Service", []string{"Service=flint.jdk.java.security.provider.Service"}, nil
}

// B25 in the whole-library compile: Java's checked `(C) x` is the runtime's javaCast!(C)(x, "C's Java name"), which
// throws the compiled ClassCastException; a cast to a type variable or to String waits.
func TestLibraryDowncastIsTheRuntimesCheckedCast(t *testing.T) {
	owner := &Node{K: "Type", Sym: "T:java.security.Provider"}
	cd := code{owner: owner, member: &Node{K: "Method"}, library: true}
	x := &Node{K: "Local", T: "Ljava/lang/Object;", Local: "L1"}
	out := convert(cd, castDecls{}, &Node{K: "Cast", Kind: "downcast", Type: "Ljava/security/Provider$Service;", X: x})
	if out.K != "DCall" || out.Callee != LibraryCast+"!(Service)" || len(out.Args) != 2 || out.Args[0] != x ||
		out.Args[1].C != StringConst("java.security.Provider$Service") {
		t.Fatalf("downcast: %+v", out)
	}
	for _, target := range []string{"TE;", "Ljava/lang/String;"} {
		x := &Node{K: "Local", T: "Ljava/lang/Object;", Local: "L1"}
		if out := convert(cd, castDecls{}, &Node{K: "Cast", Kind: "downcast", Type: target, X: x}); out.K == "DCall" {
			t.Fatalf("a cast to %s is lowered: %+v", target, out)
		}
	}
}
