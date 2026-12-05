// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

// Package ir is the Flint IR (FIR, ADR-037 Phase B, docs/spring/phase2/compiler-ir.md): one typed node set for
// declarations, statements and expressions in three stages (J: Java-typed, built from flint.jtree/1; L: D-shaped,
// after the lowering passes; O: after the optimizer passes), its canonical serialized form flint.fir/1, the
// invariant checker, the pass manager and the golden runner.
//
// B0 adds the IR beside the porter's existing pipeline: nothing in tools/porter/internal/porter reads it yet.
package ir

// Schema is the serialized form's schema id; Minor rises when an optional field is added (compiler-ir.md 1.5).
const (
	Schema = "flint.fir/1"
	// Minor 1: the stage-L declaration and printing fields (B8); 2: element IDs and world statuses (B1); 3: an
	// expression's Java parentheses (parens) and the transitional stage JL (B4); 4: a DCall's Java method (sym) and
	// binding template (text), DMember (B5); 5: a field's storage (B3); 6: DForeach (B6); 7: ForEach's conv, Goto (the Java forms J1-J4); 8: a pending method's Java modifiers (Refused.mods, M5)
	Minor = 8
)

// Stages of the IR.
const (
	StageJ = "J" // Java-typed, as the load pass builds it
	StageL = "L" // D-shaped, after the lowering passes
	// StageJL is the corpus between the first lowering pass and the last (B4): a body pass has rewritten some forms
	// to stage L's and left others in stage J's, so the checker admits both and leaves I4's J-only forms and I7's
	// refusal policy to stage L.
	StageJL = "JL"
	StageO  = "O" // after the optimizer passes
)

// Node is every FIR node: declarations, statements and expressions share one shape, and each kind uses the fields
// its KindSpec allows (kinds.go). A field equal to its default (false, 0, "", empty list, absent) is never written.
//
// Types are JVM generic signatures (JVMS 4.7.9.1) with FIR's additions: N (the null type), &A&B (intersection),
// |A|B (union) and !*, !+X, !-X (captured wildcards). Symbols are T:/F:/M:/V: strings derived from the JVM; locals are
// L<n> in their method, K<n> for the n-th variable a local or anonymous class captures (compiler-ir.md 1.1).
type Node struct {
	// Common to every kind.
	K        string            `json:"k"`                  // the kind
	By       string            `json:"by,omitempty"`       // the pass that produced the node; absent: its parent's
	Rules    []string          `json:"rules,omitempty"`    // R/B/O rule IDs that produced the node (stage L, O)
	Line     int               `json:"line,omitempty"`     // 1-based source line of a declaration
	P        []int             `json:"p,omitempty"`        // [start, end] UTF-16 offsets into the source; -1 unknown
	Implicit bool              `json:"implicit,omitempty"` // javac made the node up (no source text)
	Facts    map[string]string `json:"facts,omitempty"`    // optimizer facts, keyed by pass name

	// Expressions.
	T string `json:"t,omitempty"` // the static type (every expression)
	C string `json:"c,omitempty"` // the constant value javac folded (also a field's ConstantValue)
	// Parens counts the parentheses Java wrote around the expression (B4): no semantics, but the printer keeps one
	// pair, as the body translator writes `(a + b)` where the source did.
	Parens int `json:"parens,omitempty"`

	// Names and symbols.
	Sym    string `json:"sym,omitempty"`    // the declared or referenced symbol
	Name   string `json:"name,omitempty"`   // a source name
	Local  string `json:"local,omitempty"`  // a local variable symbol (L<n>, K<n>)
	Type   string `json:"type,omitempty"`   // a declared or tested type (Field, Param, Var, Cast, InstanceOf, ...)
	Kind   string `json:"kind,omitempty"`   // a sub-kind: Switch, Cast, Conv, MethodRef, CtorCall
	Callee string `json:"callee,omitempty"` // stage L: a D symbol, helper ID or binding key
	Target string `json:"target,omitempty"` // Alias: the aliased name

	// Declarations.
	JavaKind     string   `json:"javaKind,omitempty"` // class, interface, enum, record, annotation
	Nesting      string   `json:"nesting,omitempty"`  // top, static, inner, local, anonymous
	Role         string   `json:"role,omitempty"`     // method, ctor
	Mods         []string `json:"mods,omitempty"`     // Java modifiers, in javax.lang.model order
	TypeParams   []*Node  `json:"typeParams,omitempty"`
	Bounds       []string `json:"bounds,omitempty"`
	Super        string   `json:"super,omitempty"`
	Interfaces   []string `json:"interfaces,omitempty"`
	Members      []*Node  `json:"members,omitempty"`  // in source order: types, fields, methods, constants, inits
	Captures     []string `json:"captures,omitempty"` // enclosing locals a lambda or local class reads
	CapturesThis bool     `json:"capturesThis,omitempty"`
	Params       []*Node  `json:"params,omitempty"`
	Returns      string   `json:"returns,omitempty"`
	Throws       []string `json:"throws,omitempty"`
	Static       bool     `json:"static,omitempty"`
	Varargs      bool     `json:"varargs,omitempty"`
	Body         *Node    `json:"body,omitempty"`
	Init         *Node    `json:"init,omitempty"`
	Decl         *Node    `json:"decl,omitempty"` // LocalClass, and New's anonymous class
	Names        []string `json:"names,omitempty"`
	Text         string   `json:"text,omitempty"`
	Digest       string   `json:"digest,omitempty"`
	Values       []string `json:"values,omitempty"`

	// Statements.
	Stmts     []*Node  `json:"stmts,omitempty"`
	Cond      *Node    `json:"cond,omitempty"`
	Then      *Node    `json:"then,omitempty"`
	Else      *Node    `json:"else,omitempty"`
	Inits     []*Node  `json:"inits,omitempty"`
	Update    []*Node  `json:"update,omitempty"`
	Var       *Node    `json:"var,omitempty"` // the variable ForEach, Catch and a pattern InstanceOf declare
	Over      string   `json:"over,omitempty"`
	Label     string   `json:"label,omitempty"`
	Cases     []*Node  `json:"cases,omitempty"`
	Labels    []*Node  `json:"labels,omitempty"`
	Guard     *Node    `json:"guard,omitempty"`
	Arrow     bool     `json:"arrow,omitempty"`
	Lock      *Node    `json:"lock,omitempty"`
	Resources []*Node  `json:"resources,omitempty"`
	Catches   []*Node  `json:"catches,omitempty"`
	Types     []string `json:"types,omitempty"`
	Finally   *Node    `json:"finally,omitempty"`
	Detail    *Node    `json:"detail,omitempty"`

	// Expressions' operands.
	X        *Node    `json:"x,omitempty"`
	I        *Node    `json:"i,omitempty"`
	L        *Node    `json:"l,omitempty"`
	R        *Node    `json:"r,omitempty"`
	Lhs      *Node    `json:"lhs,omitempty"`
	Rhs      *Node    `json:"rhs,omitempty"`
	Recv     *Node    `json:"recv,omitempty"`
	Outer    *Node    `json:"outer,omitempty"`
	Args     []*Node  `json:"args,omitempty"`
	Dims     []*Node  `json:"dims,omitempty"`
	Elems    []*Node  `json:"elems,omitempty"`
	Dispatch string   `json:"dispatch,omitempty"`
	TypeArgs []string `json:"typeArgs,omitempty"`
	Inferred []string `json:"inferred,omitempty"` // NAME=signature, sorted
	Depth    int      `json:"depth,omitempty"`    // This: enclosing instances out
	Op       string   `json:"op,omitempty"`
	OpType   string   `json:"opType,omitempty"`
	Conv     []string `json:"conv,omitempty"` // CompoundAssign: kind:signature, javac's order
	Neg      bool     `json:"neg,omitempty"`
	Iface    string   `json:"iface,omitempty"`
	Method   string   `json:"method,omitempty"`

	// Refused.
	Form string `json:"form,omitempty"`
	Why  string `json:"why,omitempty"`
	Rule string `json:"rule,omitempty"`

	// Stage L: what the D printer reads (Minor 1, B8; compiler-ir.md 1.6 "Stage L as printed").
	Element string   `json:"element,omitempty"` // the element ID: the mapping row, region and pending key
	DName   string   `json:"dName,omitempty"`   // the D name (R19), or the D member a reference names
	DType   string   `json:"dType,omitempty"`   // the D type spelling: a field's, a parameter's, a result
	DKind   string   `json:"dKind,omitempty"`   // a Type's D aggregate: class, interface, struct, enum
	DMods   []string `json:"dMods,omitempty"`   // the D words before a declaration, in order
	Attrs   []string `json:"attrs,omitempty"`   // the D attributes after a function's parameters
	Bases   []string `json:"bases,omitempty"`   // a Type's D base list
	Mixins  []string `json:"mixins,omitempty"`  // a Type's mixed-in templates, in order
	Doc     string   `json:"doc,omitempty"`     // the D documentation text, before wrapping
	Imports []string `json:"imports,omitempty"` // a Type's NAME=D symbol imports, sorted by name
	Origin  string   `json:"origin,omitempty"`  // a Method's origin: implicit (D supplies it; nothing printed)
	// Storage is a lowered Field's D storage (B3): plain, accessor (R24), constant (B33), atomic (decision 4), lazy
	// (B45), handle (R29: a VarHandle or Unsafe handle, no declaration) or skipped (serialVersionUID: no declaration).
	Storage     string  `json:"storage,omitempty"`
	Annotations []*Node `json:"annotations,omitempty"` // UDAs and annotations, in source order

	// origin is the node a pass copied this one from (copyNode), so a copy's analysis facts have a stage-J origin
	// (I12, facts.go). It is never serialized, walked or compared.
	origin *Node `json:"-"`
}

// Unit is one top-level Java type with everything nested in it: <unit>.json.
type Unit struct {
	Schema  string  `json:"schema"`
	Name    string  `json:"unit"`   // the top-level type's binary name
	Source  string  `json:"source"` // the source path the jtree file records
	Package string  `json:"package,omitempty"`
	Module  string  `json:"module,omitempty"`
	Decls   []*Node `json:"decls"`

	// Stage L: the D module the unit prints into and its header (Minor 1, B8).
	DModule     string `json:"dModule,omitempty"`     // the D module
	Upstream    string `json:"upstream,omitempty"`    // project@tag, as the region marker writes it
	Licence     string `json:"licence,omitempty"`     // the Java file's leading licence comments, verbatim
	LicenceLine string `json:"licenceLine,omitempty"` // the upstream's licence line ("SPDX-License-Identifier: ...")
	Leaf        bool   `json:"leaf,omitempty"`        // a JDK leaf module: one Java type (jdk-port.md rule 1)
}

// PassStamp names a pass that ran, with its version.
type PassStamp struct {
	Name    string `json:"name"`
	Version int    `json:"version"`
}

// Input is one input file the corpus was built from, with its digest.
type Input struct {
	Path   string `json:"path"`
	SHA256 string `json:"sha256"`
}

// Header is corpus.json: the schema, the stage, the passes run so far, the inputs and the unit list.
type Header struct {
	Schema string      `json:"schema"`
	Minor  int         `json:"minor,omitempty"`
	Stage  string      `json:"stage"`
	Passes []PassStamp `json:"passes,omitempty"`
	Inputs []Input     `json:"inputs,omitempty"`
	Units  []string    `json:"units,omitempty"`
}

// Symbol is one external symbol the corpus refers to but doesn't declare.
type Symbol struct {
	Sym  string   `json:"sym"`
	Kind string   `json:"kind"` // type, field, method
	Mods []string `json:"mods,omitempty"`

	// The world pass (Minor 2, B1).
	Element  string `json:"element,omitempty"`  // the element ID: a manifest's, else the spelling rule's
	Status   string `json:"status,omitempty"`   // I3: mapped, excluded or unmapped
	Row      string `json:"row,omitempty"`      // the pattern row that classifies the element, when not its own
	D        string `json:"d,omitempty"`        // a mapped row's D symbol
	Category string `json:"category,omitempty"` // an excluded row's category
}

// World is world.json: everything the corpus refers to and doesn't compile. B0 holds the external symbols as jtree
// records them; B1 adds rows, plans, D facts and tables.
type World struct {
	Schema  string    `json:"schema"`
	Symbols []*Symbol `json:"symbols,omitempty"` // sorted by Sym
}

// Corpus is what one compiler run sees.
type Corpus struct {
	Header Header
	World  World
	Units  []*Unit // sorted by Name

	ledger *factLedger // the analysis facts as written on stage J and the J origins of later nodes (facts.go)
}

// NewCorpus is an empty stage-J corpus.
func NewCorpus() *Corpus {
	return &Corpus{Header: Header{Schema: Schema, Minor: Minor, Stage: StageJ}, World: World{Schema: Schema}}
}

// Unit is the unit named name, or nil.
func (c *Corpus) Unit(name string) *Unit {
	for _, u := range c.Units {
		if u.Name == name {
			return u
		}
	}
	return nil
}
