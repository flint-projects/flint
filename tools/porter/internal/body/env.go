// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import "fmt"

// Attrs are the function attributes a callee is known to carry.
type Attrs struct {
	Pure, Nothrow, NoGC bool
}

// All is pure nothrow @nogc.
var All = Attrs{true, true, true}

// orThrowing is a constructor's attributes for a throw site: its own purity, since the throw already gives up
// nothrow and @nogc.
func (a Attrs) orThrowing() Attrs { return Attrs{Pure: a.Pure, Nothrow: true, NoGC: true} }

// Var is a field a body reads: of the class itself or a constant of another type.
type Var struct {
	D      string // the D expression naming it: "count_", "MAX_VALUE", "Integer.MAX_VALUE"
	Type   JType
	Final  bool   // not assignable (a static final constant is a D enum)
	Static bool   // static state: reading it mutable makes a body impure
	Member string // the element id when it is the class's own member (the fixpoint drops bodies over stripped ones)
	// Missing is the element id of a field that has no D declaration (only an Assume translation gets one).
	Missing string
	// Inherited marks a supertype's field (B30): read only.
	Inherited bool
	// Owner is the type id the porter found the field in (for the jtree cross-check; "" when unknown).
	Owner string
}

// Callee is a method or constructor a call can resolve to.
type Callee struct {
	D       string // the D callee: "foo", "Math.max", "flint.java.lang.character.isDigit"
	Params  []JType
	Returns JType
	Static  bool
	Varargs bool
	Member  string // the element id when it is the class's own member
	Attrs   Attrs  // what the D declaration carries
	Ctor    bool
	// Unmapped is why the overload has no D target (it still takes part in overload resolution).
	Unmapped string
	// Element is the callee's element id, for the --unlock analysis.
	Element string
	// Inherited marks a supertype's method called unqualified (B30).
	Inherited bool
	// Template, when set, is an engine binding's D call (B12, docs/spring/phase2/jdk-engines.md): `$N` stands for
	// the N-th Java argument (from 1), and `$0` for the Java receiver, which is evaluated only when named.
	Template string
	// Typed marks a copy B34 made of the overload javac chose: its parameters take the argument types javac widens.
	Typed bool
	// Access, when set, is the static function that reaches a Java protected member from a same-package class that
	// D's protected doesn't admit (R28): `Access(receiver, args)`, or `Access(args)` for a static member.
	Access string
}

// Env is what the porter tells the translator about the body's class and the mapped API around it. Every method
// returns a *Refusal (or nil) for something it cannot resolve.
type Env interface {
	// Field is a field of the class itself (instance or static) by its Java name.
	Field(name string) (*Var, error)
	// StaticField is a static field of another type.
	StaticField(typeID, name string) (*Var, error)
	// TypeName is the type id a simple or qualified Java name denotes, when it names a type.
	TypeName(name string) (string, bool)
	// Type is the JType a Java type's source text denotes.
	Type(text string) (JType, error)
	// D spells a JType in D, recording the import it needs.
	D(t JType) (string, error)
	// Methods are the overloads named name: of the class itself when typeID is "" (instance and static), else the
	// static (static true) or instance methods of typeID.
	Methods(typeID, name string, static bool) ([]*Callee, error)
	// Constructors are the mapped constructors of a type.
	Constructors(typeID string) ([]*Callee, error)
	// Import records a D import of name from module.
	Import(module, name string)
	// ValueType reports whether a mapped type is a D value type (struct or enum), which can't be null.
	ValueType(typeID string) bool
	// NullCheck is R8's shared helper that throws NullPointerException: (module, function).
	NullCheck() (string, string)
	// Bound are the engine bindings (api/port-plan/engine-bindings.json) a call of name on receiver (a type or a
	// field of the class as Java writes it, "" for an unqualified call) resolves to; none when no binding names it.
	// A binding that names a D function the tree lacks is a Refusal.
	Bound(receiver, name string) ([]*Callee, error)
	// Delegations resolves a constructor's this(...) (self) or super(...): the overloads, and a function that
	// completes the D argument texts (R8's file and line for a Throwable's base).
	Delegations(self bool) ([]*Callee, func([]string) ([]string, error), error)
}

// Checker observes the translator's type decisions without changing them (ADR-037 Phase A: the typed javac tree
// cross-checks the tree-sitter heuristics). n is the tree-sitter node the decision is about.
type Checker interface {
	// Call is an overload the translator chose for a call, constructor or this(...)/super(...) node.
	Call(n *Node, c *Callee)
	// Expr is the static type the translator gave a name, field access, call or object creation.
	Expr(n *Node, t JType)
	// Name is a simple or qualified name the translator read as a field (v) or, with v nil, a local or parameter.
	Name(n *Node, v *Var)
}

// TypedCall is javac's resolution of a call, constructor or this(...)/super(...) (flint.jtree/1).
type TypedCall struct {
	Owner, Name string   // the declaring type and the method's name
	Params      []string // the declaration's erased parameter types, as JType.String spells them
	Static      bool
	Interface   bool // declared in an interface
	Dispatch    string
	// ArgConv are the conversions javac applies to each argument (none for identity or reference widening).
	ArgConv [][]string
}

// TypedNode is javac's view of an expression node: its erased static type, the symbol a name resolves to and a
// cast's kind.
type TypedNode struct {
	Kind      string // the jtree kind: ident, select, call, new, cast
	Type      string // the erased static type
	SymKind   string // field, local_variable, class, ...
	SymOwner  string // a field's declaring type
	SymStatic bool
	Cast      string // a cast's kind: upcast, downcast, identity, ...
}

// Typed answers type questions from javac's attributed tree (ADR-037 Phase A, B34). The translator consults it only
// where the source alone leaves it without an answer, so a body it already translates never changes.
type Typed interface {
	Call(n *Node) *TypedCall
	Node(n *Node) *TypedNode
}

// Refusal is a body the translator does not translate: the form it lacks a rule for.
type Refusal struct {
	Form   string
	Detail string
}

func (r *Refusal) Error() string {
	if r.Detail == "" {
		return r.Form
	}
	return r.Form + ": " + r.Detail
}

// Refuse is a Refusal error.
func Refuse(form, format string, args ...any) error {
	return &Refusal{Form: form, Detail: fmt.Sprintf(format, args...)}
}

// refuse panics with a Refusal; Translate recovers it.
func refuse(form, format string, args ...any) {
	panic(&Refusal{Form: form, Detail: fmt.Sprintf(format, args...)})
}

// must panics with err when it is a Refusal (or wraps it).
func must(err error) {
	if err == nil {
		return
	}
	if r, ok := err.(*Refusal); ok {
		panic(r)
	}
	panic(&Refusal{Form: "env", Detail: err.Error()})
}
