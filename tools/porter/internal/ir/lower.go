// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"fmt"
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/tables"
)

// The body lowering of B4 (compiler-ir.md 1.9): the passes convert (L8), operators (L9), calls (L10, its B3 part),
// control (L13, its B1, B7, B8 and B10 part), pending (I7) and attrs (L15) take method bodies from stage J to stage
// L, form by form, as the body translator (tools/porter/internal/body) spells them. A form a pass has no rule for
// becomes a Refused node that names the rule and the slice that will take it; pending then makes its member a
// pending member, as I7 requires.
//
// The lowering reads declaration facts (Decls) where B3's declaration passes will give them: the D name and
// storage of a field, the D spelling of a type, the D names of a method's parameters. Until B3 exists, a golden
// case reads them from its decls.json, and the porter's measurement bridge from the porter's own derivation.

// FieldFact is what the lowering needs of a field it reads or writes.
type FieldFact struct {
	DName  string `json:"dName,omitempty"`  // the D name of its storage (R24's name_)
	Callee string `json:"callee,omitempty"` // another type's static spelled through its row (Integer.MAX_VALUE)
	Any    bool   `json:"any,omitempty"`    // R23: an Object-typed field is declared Any
	Final  bool   `json:"final,omitempty"`  // not assignable here (a static final constant is a D enum)
	Static bool   `json:"static,omitempty"`
	// Atomic is a volatile field's flint:conc storage (decision 4): "word" (ProcessWord) or "slot" (ProcessSlot);
	// calls lowers its reads and writes to their atomic loads and stores.
	Atomic string `json:"atomic,omitempty"`
	// Handle is R29's: a static final VarHandle or Unsafe handle, which has no declaration (HandleOf's spec: "unsafe",
	// "offset C.f", "field C.f", "static C.f" or "array T"); B47 lowers the calls on it.
	Handle string `json:"handle,omitempty"`
	// Runtime is CL75's: a static of a class initialized at run time, through its `ref` accessor (its class
	// initializer may write it even when it is final)
	Runtime bool `json:"runtime,omitempty"`
	// Imports are the NAME=symbol imports its spelling needs.
	Imports []string `json:"imports,omitempty"`
	// Erased is CL97's: the field is declared at this erasure of its type variable (a JVM signature), so a read is a
	// checked cast back to the variable and a write converts to the erasure.
	Erased string `json:"erased,omitempty"`
}

// Decls are the declaration facts the body passes read. A method returning a *Refusal refuses the form that asked.
type Decls interface {
	// Field is a field the body names: of its own class (instance or static), or a static of another type.
	Field(owner *Node, sym string) (*FieldFact, *Refusal)
	// TypeD spells a Java type (a JVM signature) in D for a local, with the NAME=symbol imports it needs.
	TypeD(owner, member *Node, sig string) (string, []string, *Refusal)
	// ParamNames are the D names of a method's parameters (R19; R11's `other` for equals(Object)).
	ParamNames(owner, method *Node) []string
	// ValueType reports whether a reference type's D counterpart is a struct or an enum, which is never null.
	ValueType(sig string) bool
	// Virtual reports whether D dispatches the method: inferred attributes would bind every override (attrs).
	Virtual(owner, method *Node) bool
	// Throwable reports whether the type is a Throwable, whose constructors need R8's file and line (B23).
	Throwable(owner *Node) bool
	// Callee is the D target of the method or constructor javac resolved a call to (sym): a method of the class, a
	// mapped member of another type through its row, or an engine binding (B5: B11, B12, B23, B30, R28). recv is the
	// receiver's static type (a signature) for a call through a reference, "this" for a call named without a type
	// or through this (a supertype's is B30's), and "" for a static named with its type or a constructor.
	Callee(owner *Node, sym, recv string) (*CalleeFact, *Refusal)
	// Delegation is a constructor's this(...) (self) or super(...) of sym with n arguments (B23), with R8's file
	// and line placed for a Throwable (CalleeFact.Complete).
	Delegation(owner *Node, sym string, self bool, n int) (*CalleeFact, *Refusal)
	// Inherited is a field of a supertype the body names without its type (B30): read-only, by its D name.
	Inherited(owner *Node, sym string) (*FieldFact, *Refusal)
}

// CalleeFact is what the calls pass needs of a method or constructor a call resolves to: its D spelling, its D
// parameter types (the invocation context, JLS 5.3) and what a caller owes it.
type CalleeFact struct {
	D string `json:"d,omitempty"` // the D callee as a call writes it ("foo", "Math.max", "max"); a constructor's D type
	// Params are the D side's parameter types as JVM signatures; "?" is a reference type the porter doesn't resolve.
	Params  []string `json:"params,omitempty"`
	Static  bool     `json:"static,omitempty"`
	Varargs bool     `json:"varargs,omitempty"`
	// Packed: the D declaration takes Java's varargs as a plain array (B57), so a call packs its trailing arguments
	Packed bool     `json:"packed,omitempty"`
	Member string   `json:"member,omitempty"` // the element of the class's own member it is
	Attrs  []string `json:"attrs,omitempty"`  // pure, nothrow, @nogc, as its D declaration carries them
	// Inherited is a supertype's member called unqualified (B30): named by its D member name.
	Inherited bool   `json:"inherited,omitempty"`
	Access    string `json:"access,omitempty"` // R28: the forwarder a same-package caller reaches it through
	// Template is an engine binding's D call: $N stands for the N-th Java argument (from 1), $0 for the receiver.
	Template string   `json:"template,omitempty"`
	Imports  []string `json:"imports,omitempty"` // NAME=symbol imports its spelling needs
	// Complete places R8's file and line among a Throwable's this(...) or super(...) arguments: each item is $N
	// (the N-th Java argument, from 1) or a D word (file, line, null).
	Complete []string `json:"complete,omitempty"`
	// Atomic is B47's engine binding over a field's flint:conc storage (a VarHandle or Unsafe accessor).
	Atomic *AtomicFact `json:"atomic,omitempty"`
	// Wildcard marks the parameters whose Java type is a wildcard instance of a generic type (`Iterator<?>`), which
	// the whole-library compile spells as the root class's instance (`Iterator!Object_`): D's templates are
	// invariant, so only an argument of that instance converts (CL91)
	Wildcard []bool `json:"wildcard,omitempty"`
}

// AtomicFact is a B47 binding row (its "on"): the member function the call becomes on the storage of the field a
// handle names, ProcessWord's (Word; Int for a Java int field when it differs) or ProcessSlot's (Slot); "" when the
// row has none for that storage. Storage is the handle's Java argument ("$0", a VarHandle receiver, whose
// coordinates follow it; "$N", an Unsafe field offset) and Of the object's ("$N"; "" for a VarHandle). Args are the
// D arguments: "$N" counts Java arguments, a VarHandle's value arguments after its coordinates.
type AtomicFact struct {
	Word    string   `json:"word,omitempty"`
	Int     string   `json:"int,omitempty"`
	Slot    string   `json:"slot,omitempty"`
	Storage string   `json:"storage"`
	Of      string   `json:"of,omitempty"`
	Args    []string `json:"args,omitempty"`
}

// Refusal is a form the lowering has no rule for: the form, a detail, the rule that would take it and the slice
// that will (B5, B6, B7, or B4 for a refusal of its own).
type Refusal struct {
	Form   string
	Detail string
	Rule   string
	Slice  string
}

func (r *Refusal) Error() string {
	if r.Detail == "" {
		return r.Form
	}
	return r.Form + ": " + r.Detail
}

// Refuse is a refusal of a form by B4 itself.
func Refuse(form, format string, args ...any) *Refusal {
	return &Refusal{Form: form, Detail: fmt.Sprintf(format, args...), Slice: "B4"}
}

// Defer is a refusal of a form a later slice's pass takes: slice B5 (calls, nulls, order), B6 (desugar, arrays,
// control) or B7 (generic bodies).
func Defer(slice, rule, form, format string, args ...any) *Refusal {
	return &Refusal{Form: form, Detail: fmt.Sprintf(format, args...), Rule: rule, Slice: slice}
}

// refused is a Refused node standing where a refused form was, at its position: its why is "<slice>: <detail>".
func refused(at *Node, r *Refusal, pass string) *Node {
	why := r.Slice
	if r.Detail != "" {
		why += ": " + r.Detail
	}
	n := &Node{K: "Refused", Form: r.Form, Why: why, Rule: r.Rule, By: pass, P: at.P, Implicit: at.Implicit}
	if len(n.P) != 2 {
		n.Implicit = true
	}
	return n
}

// RefusalOf reads a Refused node back as a Refusal.
func RefusalOf(n *Node) *Refusal {
	slice, detail, _ := strings.Cut(n.Why, ": ")
	return &Refusal{Form: n.Form, Detail: detail, Rule: n.Rule, Slice: slice}
}

// ---- helpers: the flint:java leaves translated bodies call (compiler-ir.md 3's helpers.json; until B2's tables
// load, the body translator's own constants) ----

// helperModule is the D module of a helper function the body passes call (api/compiler/helpers.json).
func helperModule(id string) string { return tables.HelperOf(id).Module }

// ---- Java types: the primitive and string shapes the operators test ----

// jprims are the JVM descriptors of the primitives and their Java keywords.
var jprims = map[string]string{"Z": "boolean", "B": "byte", "S": "short", "C": "char", "I": "int", "J": "long",
	"F": "float", "D": "double"}

// boxes are the boxed classes R5 maps to Nullable of a D primitive, and the primitive (B35). Character is R14's and
// has no R5 entry.
var boxes = map[string]string{"Ljava/lang/Boolean;": "Z", "Ljava/lang/Byte;": "B", "Ljava/lang/Short;": "S",
	"Ljava/lang/Integer;": "I", "Ljava/lang/Long;": "J", "Ljava/lang/Float;": "F", "Ljava/lang/Double;": "D"}

const (
	sigString = "Ljava/lang/String;"
	sigObject = "Ljava/lang/Object;"
	sigNull   = "N"
)

func isPrim(t string) bool     { _, ok := jprims[t]; return ok }
func isNumeric(t string) bool  { return isPrim(t) && t != "Z" }
func isIntegral(t string) bool { return t == "B" || t == "S" || t == "C" || t == "I" || t == "J" }
func isFloating(t string) bool { return t == "F" || t == "D" }
func isArray(t string) bool    { return strings.HasPrefix(t, "[") }

// primD is a primitive's D spelling (R14: char is wchar).
func primD(t string) string { return body.PrimD(jprims[t]) }

// promote is binary numeric promotion (JLS 5.6.2) over descriptors.
func promote(a, b string) string {
	switch {
	case a == "D" || b == "D":
		return "D"
	case a == "F" || b == "F":
		return "F"
	case a == "J" || b == "J":
		return "J"
	}
	return "I"
}

// unaryPromote is unary numeric promotion (JLS 5.6.1).
func unaryPromote(t string) string {
	if t == "B" || t == "S" || t == "C" {
		return "I"
	}
	return t
}

// fits reports whether an int constant fits a narrower primitive (JLS 5.2).
func fits(v int64, t string) bool {
	switch t {
	case "B":
		return v >= -128 && v <= 127
	case "S":
		return v >= -32768 && v <= 32767
	case "C":
		return v >= 0 && v <= 0xffff
	}
	return true
}

// ---- constants the translator tracks ----

// konst is the integral constant the body translator knows an expression holds: a literal, a char literal, a
// unary + or - of one, a primitive cast of one, through parentheses and widening. It is not javac's c: the
// translator folds nothing else (`1 + 2` has none), and B13, B20 and B6 decide by it.
func konst(n *Node) (int64, bool) {
	switch n.K {
	case "Lit":
		if isIntegral(n.T) {
			v, err := strconv.ParseInt(n.C, 10, 64)
			return v, err == nil
		}
	case "Conv":
		if n.Kind == "widen" {
			return konst(n.X)
		}
	case "Unary":
		if v, ok := konst(n.X); ok && (n.Op == "-" || n.Op == "+") {
			if n.Op == "-" {
				v = -v
			}
			return v, true
		}
	case "Cast":
		if v, ok := konst(n.X); ok && isIntegral(n.Type) {
			switch n.Type {
			case "B":
				v = int64(int8(v))
			case "S":
				v = int64(int16(v))
			case "C":
				v = int64(uint16(v))
			case "I":
				v = int64(int32(v))
			}
			return v, true
		}
	}
	return 0, false
}

// ---- rules and walks ----

// tag adds rule IDs to a node.
func tag(n *Node, rules ...string) {
	for _, r := range rules {
		if !contains(n.Rules, r) {
			n.Rules = append(n.Rules, r)
		}
	}
	sortRules(n.Rules)
}

// sortRules orders rule IDs shortest first, then by text (B2 before B10), as a body's rule line lists them.
func sortRules(rules []string) {
	sort.Slice(rules, func(i, j int) bool {
		if len(rules[i]) != len(rules[j]) {
			return len(rules[i]) < len(rules[j])
		}
		return rules[i] < rules[j]
	})
}

// code is one place the body passes lower: a member with a body, a field's initializer or an enum constant's
// arguments, with the type that declares it.
type code struct {
	owner  *Node // the Type
	member *Node // the Method, Init, Field or EnumConstant
	// library: the whole-library compile's facts (ADR-038), whose Object is the compiled root class and whose boxes
	// are compiled classes (R5 and R23 for compiled code)
	library bool
}

// eachCode visits every member of the corpus's types that holds code, nested member types included. Local and
// anonymous classes are inside bodies, and the passes refuse them there.
func eachCode(c *Corpus, visit func(code)) {
	var typeDecl func(t *Node)
	typeDecl = func(t *Node) {
		for _, m := range t.Members {
			switch m.K {
			case "Type":
				typeDecl(m)
			case "Method", "Init", "Field", "EnumConstant":
				if m.Origin == "mandated" {
					continue // javac declared it (an implicit constructor, values, valueOf): no source to lower
				}
				if m.K == "Field" && m.Storage == StorageLazy {
					continue // B45: constants lowered its initializer with the batch's own constructors
				}
				if m.K == "Field" && m.Storage == StorageHandle {
					continue // R29: a VarHandle or Unsafe handle has no declaration, so nothing lowers its initializer
				}
				visit(code{owner: t, member: m})
			}
		}
	}
	for _, u := range c.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				typeDecl(d)
			}
		}
	}
}

// rewrite replaces every node under n, children first, by what f returns (f may return its argument). It does not
// enter a Refused node, nor a local or anonymous class, a lambda's body or a switch expression's cases: the passes
// refuse those whole.
func rewrite(n *Node, f func(*Node) *Node) *Node {
	if n == nil {
		return nil
	}
	if n.K == "Refused" {
		return n
	}
	switch n.K {
	case "LocalClass", "Lambda", "MethodRef", "SwitchExpr":
		return f(n)
	case "New":
		if n.Decl != nil {
			return f(n)
		}
	}
	n.mapChildren(func(c *Node) *Node { return rewrite(c, f) })
	return f(n)
}

// mapChildren replaces each child node by f's result.
func (n *Node) mapChildren(f func(*Node) *Node) {
	for _, ch := range n.Children() {
		replaced := f(ch.Node)
		if replaced == ch.Node {
			continue
		}
		n.setChild(ch, replaced)
	}
}

// setChild puts a node where a child was.
func (n *Node) setChild(ch Child, to *Node) {
	switch ch.Field {
	case "x":
		n.X = to
	case "i":
		n.I = to
	case "l":
		n.L = to
	case "r":
		n.R = to
	case "lhs":
		n.Lhs = to
	case "rhs":
		n.Rhs = to
	case "recv":
		n.Recv = to
	case "outer":
		n.Outer = to
	case "cond":
		n.Cond = to
	case "then":
		n.Then = to
	case "else":
		n.Else = to
	case "init":
		n.Init = to
	case "body":
		n.Body = to
	case "guard":
		n.Guard = to
	case "lock":
		n.Lock = to
	case "detail":
		n.Detail = to
	case "finally":
		n.Finally = to
	case "var":
		n.Var = to
	case "decl":
		n.Decl = to
	case "args":
		n.Args[ch.Index] = to
	case "dims":
		n.Dims[ch.Index] = to
	case "elems":
		n.Elems[ch.Index] = to
	case "stmts":
		n.Stmts[ch.Index] = to
	case "inits":
		n.Inits[ch.Index] = to
	case "update":
		n.Update[ch.Index] = to
	case "cases":
		n.Cases[ch.Index] = to
	case "labels":
		n.Labels[ch.Index] = to
	case "catches":
		n.Catches[ch.Index] = to
	case "resources":
		n.Resources[ch.Index] = to
	case "params":
		n.Params[ch.Index] = to
	case "members":
		n.Members[ch.Index] = to
	case "typeParams":
		n.TypeParams[ch.Index] = to
	case "annotations":
		n.Annotations[ch.Index] = to
	default:
		panic("ir: no setter for field " + ch.Field)
	}
}

// codeRoots are the nodes of a member the body passes lower: a body, an initializer, an enum constant's arguments.
func codeRoots(m *Node) []**Node {
	switch m.K {
	case "Method", "Init":
		if m.Body != nil {
			return []**Node{&m.Body}
		}
	case "Field", "EnumConstant":
		var out []**Node
		if m.Init != nil {
			out = append(out, &m.Init)
		}
		for i := range m.Args {
			out = append(out, &m.Args[i])
		}
		return out
	}
	return nil
}

// lowerExprs rewrites every expression of a member's code (statements are entered, not replaced).
func lowerExprs(cd code, pass string, f func(cd code, n *Node) *Node) {
	for _, root := range codeRoots(cd.member) {
		*root = rewrite(*root, func(n *Node) *Node {
			spec := Spec(n.K)
			if spec == nil || spec.Category != Expr {
				return n
			}
			if refusedChild(n) {
				return n // an operand is refused: the form waits on it, and the first refusal is the operand's
			}
			out := f(cd, n)
			if out != n && out.By == "" {
				out.By = pass
			}
			return out
		})
	}
}

// LowerMember runs the body passes over one member of a type, as the pipeline runs them over a corpus: desugar,
// convert, operators, calls, nulls, arrays, control and order. It returns the member's first refusal (pending's
// verdict), or nil when its code is lowered. Imports the lowering needs go on owner. The porter's measurement bridge lowers one body at a time
// with it.
func LowerMember(owner, member *Node, decls Decls) *Node {
	cd := code{owner: owner, member: member}
	desugarCode(cd, decls)
	convertCode(cd, decls)
	operatorsCode(cd, decls)
	callsCode(cd, decls)
	nullsCode(cd, decls)
	arraysCode(cd, decls)
	controlCode(cd, decls)
	orderCode(cd, decls)
	return FirstRefusal(member)
}

// refusedChild reports whether a direct child is Refused: the form waits on it, and the refusal already names it.
func refusedChild(n *Node) bool {
	for _, c := range n.Children() {
		if c.Node.K == "Refused" {
			return true
		}
	}
	return false
}

// own reports whether a field or method symbol is declared by the type (by its binary name).
func own(owner *Node, sym string) bool {
	return symOwner(sym) == strings.TrimPrefix(owner.Sym, "T:")
}

// symOwner is the binary name of a field or method symbol's declaring type.
func symOwner(sym string) string {
	s := sym[2:]
	if i := strings.IndexAny(s, ":("); i >= 0 {
		s = s[:i]
	}
	if i := strings.LastIndex(s, "."); i >= 0 {
		return s[:i]
	}
	return s
}

// symName is the simple name of a field or method symbol.
func symName(sym string) string {
	s := sym[2:]
	if i := strings.IndexAny(s, ":("); i >= 0 {
		s = s[:i]
	}
	if i := strings.LastIndex(s, "."); i >= 0 {
		return s[i+1:]
	}
	return s
}

// span is a node's source length in UTF-16 units, or -1.
func span(n *Node) int {
	if len(n.P) != 2 || n.P[1] < 0 {
		return -1
	}
	return n.P[1] - n.P[0]
}
