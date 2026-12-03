// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import (
	"strings"

	"flint/tools/porter/internal/tables"
)

// Kind is the shape of a Java static type.
type Kind int

// The Java type shapes the translator tracks.
const (
	Void Kind = iota
	Prim
	Str
	Null
	Ref
	Array
)

// JType is a Java static type: a primitive (Name is its keyword), String, the null type, a reference type (Name is
// its type id) or an array (Elem).
type JType struct {
	Kind Kind
	Name string
	Elem *JType
}

// Common types.
var (
	TVoid    = JType{Kind: Void}
	TBoolean = JType{Kind: Prim, Name: "boolean"}
	TByte    = JType{Kind: Prim, Name: "byte"}
	TShort   = JType{Kind: Prim, Name: "short"}
	TChar    = JType{Kind: Prim, Name: "char"}
	TInt     = JType{Kind: Prim, Name: "int"}
	TLong    = JType{Kind: Prim, Name: "long"}
	TFloat   = JType{Kind: Prim, Name: "float"}
	TDouble  = JType{Kind: Prim, Name: "double"}
	TString  = JType{Kind: Str, Name: "java.lang.String"}
	TNull    = JType{Kind: Null}
)

// AnyName names R23's flint.engine.aot.Any as a reference type: the D storage of a Java Object-typed field. It is
// a struct, so null is Any.init, a null test is isNull(), and it has no members a Java call could reach. The type
// map's java.lang.Object row (api/compiler/type-map.json) gives it.
func AnyName() string { return tables.AnyName() }

// IsAny reports whether a type is R23's Any.
func (t JType) IsAny() bool { return t.Kind == Ref && t.Name == AnyName() }

// PrimD is the D spelling of a Java primitive (R14 for char), from the type map; "" for any other name.
func PrimD(java string) string { return tables.PrimD(java) }

// Is compares two types.
func (t JType) Is(o JType) bool {
	if t.Kind != o.Kind || t.Name != o.Name {
		return false
	}
	if t.Kind == Array {
		return t.Elem.Is(*o.Elem)
	}
	return true
}

// Numeric is a primitive other than boolean.
func (t JType) Numeric() bool { return t.Kind == Prim && t.Name != "boolean" }

// Integral is byte, short, char, int or long.
func (t JType) Integral() bool {
	return t.Kind == Prim && (t.Name == "byte" || t.Name == "short" || t.Name == "char" || t.Name == "int" ||
		t.Name == "long")
}

// Floating is float or double.
func (t JType) Floating() bool { return t.Kind == Prim && (t.Name == "float" || t.Name == "double") }

// Bool is boolean.
func (t JType) Bool() bool { return t.Kind == Prim && t.Name == "boolean" }

// Reference is a class, interface, String, array or the null type.
func (t JType) Reference() bool {
	return t.Kind == Ref || t.Kind == Str || t.Kind == Array || t.Kind == Null
}

func (t JType) String() string {
	switch t.Kind {
	case Void:
		return "void"
	case Null:
		return "null"
	case Array:
		return t.Elem.String() + "[]"
	}
	return t.Name
}

// rank orders the numeric primitives for widening.
var rank = map[string]int{"byte": 1, "short": 2, "char": 2, "int": 3, "long": 4, "float": 5, "double": 6}

// Promote is binary numeric promotion (JLS 5.6.2).
func Promote(a, b JType) JType {
	switch {
	case a.Name == "double" || b.Name == "double":
		return TDouble
	case a.Name == "float" || b.Name == "float":
		return TFloat
	case a.Name == "long" || b.Name == "long":
		return TLong
	}
	return TInt
}

// Unary is unary numeric promotion (JLS 5.6.1).
func Unary(t JType) JType {
	if t.Name == "byte" || t.Name == "short" || t.Name == "char" {
		return TInt
	}
	return t
}

// Widens reports whether a primitive widening (or identity) conversion takes from to to (JLS 5.1.2).
func Widens(from, to JType) bool {
	if !from.Numeric() || !to.Numeric() {
		return from.Is(to)
	}
	if from.Name == to.Name {
		return true
	}
	if from.Name == "char" {
		return to.Name == "int" || to.Name == "long" || to.Name == "float" || to.Name == "double"
	}
	if to.Name == "char" {
		return false
	}
	return rank[from.Name] < rank[to.Name]
}

// ParsePrimitive is the primitive a Java type keyword names.
func ParsePrimitive(text string) (JType, bool) {
	text = strings.TrimSpace(text)
	if tables.Primitive(text) != nil {
		return JType{Kind: Prim, Name: text}, true
	}
	if text == "void" {
		return TVoid, true
	}
	return JType{}, false
}
