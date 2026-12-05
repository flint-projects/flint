// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"fmt"
	"reflect"
	"sort"
	"strings"
)

// Category is what a node kind is.
type Category string

// The categories.
const (
	Decl  Category = "decl"
	Stmt  Category = "stmt"
	Expr  Category = "expr"
	Other Category = "other" // case labels, catch clauses, refusals
)

// KindSpec is one node kind's schema: its category, the stages that admit it, and its required and optional fields
// besides the common ones (k, by, rules, line, p, implicit, facts). An expression also requires t and may carry c.
type KindSpec struct {
	Kind     string   `json:"kind"`
	Category Category `json:"category"`
	Stages   string   `json:"stages"` // the stages that admit the kind: J, L, JL, JLO, LO
	Required []string `json:"required,omitempty"`
	Optional []string `json:"optional,omitempty"`
}

// The node set of compiler-ir.md 1.2. Each row is: kind, category, stages, required fields, optional fields. This is
// the IR's own grammar, not a rule table (compiler-ir.md 3); testdata/ir/schema/kinds.json is its language-neutral
// copy for the Flint port, and a test keeps the two equal.
var kindRows = [][5]string{
	// Declarations.
	{"Type", "decl", "JLO", "sym javaKind nesting", "name mods typeParams super interfaces members captures capturesThis annotations element dName dKind dMods bases mixins doc imports"},
	{"Method", "decl", "JLO", "sym role", "name mods typeParams params returns throws varargs body annotations element dName dType dMods attrs doc origin"},
	{"Field", "decl", "JLO", "sym type", "name mods c init annotations element dName dType dMods doc storage"},
	{"EnumConstant", "decl", "JLO", "sym", "name init element dName doc"},
	{"Init", "decl", "JLO", "body", "static"},
	{"Param", "decl", "JLO", "local name type", "mods varargs annotations dName dType dMods init"},
	{"TypeParam", "decl", "JLO", "sym name", "bounds dName"},
	{"Annotation", "decl", "JLO", "type", "values dName"},
	{"HandBlock", "decl", "JLO", "text digest", "type names kind element"},
	{"Alias", "decl", "LO", "name target", ""},
	{"Refused", "other", "JLO", "form", "why rule element sym mods"}, // sym: a pending member is still declared (B4); mods: its Java modifiers (minor 8)

	// Statements, stage J (and kept by lowering unless J-only).
	{"Block", "stmt", "JLO", "", "stmts"},
	{"Var", "stmt", "JLO", "local name type", "mods init dName dType"},
	{"ExprStmt", "stmt", "JLO", "x", ""},
	{"If", "stmt", "JLO", "cond then", "else"},
	{"While", "stmt", "JLO", "cond body", ""},
	{"DoWhile", "stmt", "JLO", "cond body", ""},
	{"For", "stmt", "JLO", "body", "inits cond update"},
	{"ForEach", "stmt", "J", "var x over body", "conv"}, // conv: the element's conversions (minor 7)
	{"Labeled", "stmt", "JLO", "label body", ""},
	{"Break", "stmt", "JLO", "", "label"},
	{"Continue", "stmt", "JLO", "", "label"},
	{"Return", "stmt", "JLO", "", "x"},
	{"Throw", "stmt", "JLO", "x", ""},
	{"Try", "stmt", "JLO", "body", "resources catches finally"},
	{"Catch", "other", "JLO", "var types body", ""},
	{"Switch", "stmt", "JLO", "x kind", "cases"},
	{"Case", "other", "JLO", "", "labels guard arrow stmts body"},
	{"Default", "other", "JLO", "", ""},
	{"TypePattern", "other", "J", "var", ""}, // a case label `case T v` (B1): the variable it declares
	{"Yield", "stmt", "JLO", "x", ""},
	{"Synchronized", "stmt", "J", "lock body", ""},
	{"Assert", "stmt", "J", "cond", "detail"},
	{"LocalClass", "stmt", "JLO", "decl", ""},
	{"CtorCall", "stmt", "JLO", "kind sym", "args outer"},
	{"Empty", "stmt", "JLO", "", ""},
	// Statements, stage L.
	{"NullCheck", "stmt", "LO", "x callee", ""},
	{"Hoist", "stmt", "LO", "local init", "type dName dType"},
	{"ScopeExit", "stmt", "LO", "body", "kind"}, // kind: success (B54, minor 7); exit when absent
	{"GotoCase", "stmt", "LO", "", "x"},
	{"GotoDefault", "stmt", "LO", "", ""},
	{"DSynchronized", "stmt", "LO", "lock body", ""},
	{"DForeach", "stmt", "LO", "var x body", ""}, // B37: D's foreach over an array (B6)
	{"Goto", "stmt", "LO", "label", ""},          // B55: a break out of a labelled block (minor 7)

	// Expressions, stage J.
	{"Lit", "expr", "JLO", "", ""},
	{"Local", "expr", "JLO", "local", ""},
	{"This", "expr", "JLO", "", "depth"},
	{"GetField", "expr", "JLO", "recv sym", "dName"},
	{"GetStatic", "expr", "JLO", "sym", "dName callee"},
	{"ArrayGet", "expr", "JLO", "x i", ""},
	{"ArrayLen", "expr", "JLO", "x", ""},
	{"Call", "expr", "JLO", "sym dispatch", "recv args typeArgs inferred varargs dName callee"},
	{"New", "expr", "JLO", "sym", "args outer decl varargs dType"},
	{"NewArray", "expr", "JLO", "", "dims elems dType"},
	{"Unary", "expr", "JLO", "op x", ""},
	{"Binary", "expr", "JLO", "op opType l r", ""},
	{"Assign", "expr", "JLO", "lhs rhs", ""},
	{"CompoundAssign", "expr", "JLO", "op opType lhs rhs", "conv"},
	{"IncDec", "expr", "JLO", "op x", ""},
	{"Cond", "expr", "JLO", "cond then else", ""},
	{"InstanceOf", "expr", "JLO", "x type", "var dType"},
	{"Cast", "expr", "JLO", "kind type x", "dType"},
	{"Conv", "expr", "JLO", "kind x", "dType"},
	{"Concat", "expr", "J", "args", ""},
	{"Lambda", "expr", "J", "iface method", "params body captures capturesThis returns"}, // returns: minor 7
	{"MethodRef", "expr", "J", "iface method sym kind", "recv returns types"},            // returns, types: minor 7
	{"ClassLit", "expr", "JLO", "type", "dType"},
	{"SwitchExpr", "expr", "JLO", "x kind", "cases"},
	// Expressions, stage L.
	{"DCall", "expr", "LO", "callee", "recv args sym text"}, // sym: the Java method (B5); text: a binding's template
	{"DNew", "expr", "LO", "callee", "args"},
	{"Is", "expr", "LO", "l r", "neg"},
	{"SliceIsNull", "expr", "LO", "x", "neg"},
	{"AnyOf", "expr", "LO", "x", ""},
	{"AnyIsNull", "expr", "LO", "x", "neg"},
	{"DynCast", "expr", "LO", "type x", "dType"},
	{"Cat", "expr", "LO", "args", ""},
	{"CheckedIndex", "expr", "LO", "x i", ""},
	{"Dup", "expr", "LO", "x", ""},
	{"Delegate", "expr", "LO", "x", ""},
	{"Access", "expr", "LO", "sym", "recv args callee"},
	{"DSym", "expr", "LO", "callee", ""},     // a D symbol by name: an enum member, a static of a D type, __FILE__
	{"DMember", "expr", "LO", "x dName", ""}, // a D member of a value: a D string's length (B21)
}

// commonFields are allowed on every kind.
var commonFields = []string{"k", "by", "rules", "line", "p", "implicit", "facts"}

// Kinds is the node set, in kindRows order.
var Kinds []KindSpec

var kindByName = map[string]*KindSpec{}

func init() {
	for _, row := range kindRows {
		ks := KindSpec{Kind: row[0], Category: Category(row[1]), Stages: row[2], Required: strings.Fields(row[3]),
			Optional: strings.Fields(row[4])}
		if ks.Category == Expr {
			ks.Required = append([]string{"t"}, ks.Required...)
			ks.Optional = append([]string{"c", "parens"}, ks.Optional...)
		}
		Kinds = append(Kinds, ks)
	}
	for i := range Kinds {
		k := &Kinds[i]
		if kindByName[k.Kind] != nil {
			panic("ir: duplicate kind " + k.Kind)
		}
		for _, f := range append(append([]string(nil), k.Required...), k.Optional...) {
			if _, ok := fieldIndex[f]; !ok {
				panic("ir: kind " + k.Kind + " names unknown field " + f)
			}
		}
		kindByName[k.Kind] = k
	}
}

// Spec is the kind's schema, or nil.
func Spec(kind string) *KindSpec { return kindByName[kind] }

// Allows reports whether the kind admits the field.
func (k *KindSpec) Allows(field string) bool {
	for _, set := range [][]string{commonFields, k.Required, k.Optional} {
		for _, f := range set {
			if f == field {
				return true
			}
		}
	}
	return false
}

// InStage reports whether the kind may appear in the stage. The transitional stage JL admits every kind stage J or
// stage L admits.
func (k *KindSpec) InStage(stage string) bool {
	if stage == StageJL {
		return strings.ContainsAny(k.Stages, "JL")
	}
	return strings.Contains(k.Stages, stage)
}

// Node fields by JSON name, for the canonical writer, the checker and the generic walk.
type nodeField struct {
	name  string
	index int
	kind  reflect.Kind // String, Int, Bool, Slice, Ptr, Map
	nodes bool         // *Node or []*Node
}

var (
	nodeType               = reflect.TypeOf(Node{})
	nodeFields, fieldIndex = buildFields() // nodeFields sorted by name
)

func buildFields() ([]nodeField, map[string]int) {
	var fields []nodeField
	for i := 0; i < nodeType.NumField(); i++ {
		f := nodeType.Field(i)
		name, _, _ := strings.Cut(f.Tag.Get("json"), ",")
		if !f.IsExported() || name == "-" {
			continue // the in-memory origin of a copy (facts.go): not part of flint.fir/1
		}
		nf := nodeField{name: name, index: i, kind: f.Type.Kind()}
		nf.nodes = f.Type == reflect.TypeOf((*Node)(nil)) || f.Type == reflect.TypeOf([]*Node(nil))
		fields = append(fields, nf)
	}
	sort.Slice(fields, func(i, j int) bool { return fields[i].name < fields[j].name })
	index := map[string]int{}
	for i, f := range fields {
		index[f.name] = i
	}
	return fields, index
}

// isDefault reports whether a field value is its default: false, 0, "", an empty list or map, or nil.
func isDefault(v reflect.Value) bool {
	switch v.Kind() {
	case reflect.Slice, reflect.Map:
		return v.Len() == 0
	}
	return v.IsZero()
}

// SetFields are the names of the node's fields that differ from their defaults, sorted.
func (n *Node) SetFields() []string {
	v := reflect.ValueOf(n).Elem()
	var out []string
	for _, f := range nodeFields {
		if !isDefault(v.Field(f.index)) {
			out = append(out, f.name)
		}
	}
	return out
}

// Child is one node directly under another, with the field (and index, for lists) that holds it.
type Child struct {
	Field string
	Index int // -1 for a single-node field
	Node  *Node
}

// Children are the nodes directly under n, by field name, then list order.
func (n *Node) Children() []Child {
	v := reflect.ValueOf(n).Elem()
	var out []Child
	for _, f := range nodeFields {
		if !f.nodes {
			continue
		}
		fv := v.Field(f.index)
		if f.kind == reflect.Ptr {
			if !fv.IsNil() {
				out = append(out, Child{f.name, -1, fv.Interface().(*Node)})
			}
			continue
		}
		for i := 0; i < fv.Len(); i++ {
			if c := fv.Index(i).Interface().(*Node); c != nil {
				out = append(out, Child{f.name, i, c})
			}
		}
	}
	return out
}

// childFields is how many node-valued fields eachChild visits (a test keeps it equal to the Node struct's).
const childFields = 33

// eachChild calls f on every child of n, without reflection: the single-node fields, then the lists in order.
func (n *Node) eachChild(f func(*Node)) {
	if n.Body != nil {
		f(n.Body)
	}
	if n.Init != nil {
		f(n.Init)
	}
	if n.Decl != nil {
		f(n.Decl)
	}
	if n.Cond != nil {
		f(n.Cond)
	}
	if n.Then != nil {
		f(n.Then)
	}
	if n.Else != nil {
		f(n.Else)
	}
	if n.Var != nil {
		f(n.Var)
	}
	if n.Guard != nil {
		f(n.Guard)
	}
	if n.Lock != nil {
		f(n.Lock)
	}
	if n.Finally != nil {
		f(n.Finally)
	}
	if n.Detail != nil {
		f(n.Detail)
	}
	if n.X != nil {
		f(n.X)
	}
	if n.I != nil {
		f(n.I)
	}
	if n.L != nil {
		f(n.L)
	}
	if n.R != nil {
		f(n.R)
	}
	if n.Lhs != nil {
		f(n.Lhs)
	}
	if n.Rhs != nil {
		f(n.Rhs)
	}
	if n.Recv != nil {
		f(n.Recv)
	}
	if n.Outer != nil {
		f(n.Outer)
	}
	for _, c := range n.TypeParams {
		if c != nil {
			f(c)
		}
	}
	for _, c := range n.Members {
		if c != nil {
			f(c)
		}
	}
	for _, c := range n.Params {
		if c != nil {
			f(c)
		}
	}
	for _, c := range n.Stmts {
		if c != nil {
			f(c)
		}
	}
	for _, c := range n.Inits {
		if c != nil {
			f(c)
		}
	}
	for _, c := range n.Update {
		if c != nil {
			f(c)
		}
	}
	for _, c := range n.Cases {
		if c != nil {
			f(c)
		}
	}
	for _, c := range n.Labels {
		if c != nil {
			f(c)
		}
	}
	for _, c := range n.Resources {
		if c != nil {
			f(c)
		}
	}
	for _, c := range n.Catches {
		if c != nil {
			f(c)
		}
	}
	for _, c := range n.Args {
		if c != nil {
			f(c)
		}
	}
	for _, c := range n.Dims {
		if c != nil {
			f(c)
		}
	}
	for _, c := range n.Elems {
		if c != nil {
			f(c)
		}
	}
	for _, c := range n.Annotations {
		if c != nil {
			f(c)
		}
	}
}

// Visit visits n and its descendants in pre-order, as Walk without the paths and the reflection (children in
// eachChild's order); returning false skips a node's children.
func Visit(n *Node, visit func(n *Node) bool) {
	if n == nil || !visit(n) {
		return
	}
	n.eachChild(func(c *Node) { Visit(c, visit) })
}

// Walk visits n and its descendants in pre-order (fields by name, lists in order) with each node's path from n;
// returning false skips a node's children.
func Walk(n *Node, path string, visit func(path string, n *Node) bool) {
	if n == nil || !visit(path, n) {
		return
	}
	for _, c := range n.Children() {
		p := path + "/" + c.Field
		if c.Index >= 0 {
			p += fmt.Sprintf("[%d]", c.Index)
		}
		Walk(c.Node, p, visit)
	}
}
