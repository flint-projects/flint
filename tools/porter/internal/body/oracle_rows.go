// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import (
	"fmt"
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/tables"
)

// The oracle's sampling and comparison rows beyond primitives and Strings (api/compiler/oracle.json): arrays, results
// compared through their accessors, and generic interface parameters sampled from a fixed menu of constructions.

// A sample of a generic interface parameter (api/compiler/oracle.json "interfaces"): `iface:<type>#<java>`, where the
// type is the parameter's id with its type arguments' ids (`java.util.List<java.lang.String>`) and java is the row's
// Java construction, which also finds its D spelling.
const ifacePrefix = "iface:"

// ArrayValue is the canonical value of an array of the given element values.
func ArrayValue(elems []Value) Value { return "[" + strings.Join(elems, ",") + "]" }

// ParseArray reads an array's canonical value into its elements' values.
func ParseArray(v Value) ([]Value, bool) {
	if !strings.HasPrefix(v, "[") || !strings.HasSuffix(v, "]") {
		return nil, false
	}
	if v == "[]" {
		return []Value{}, true
	}
	return strings.Split(v[1:len(v)-1], ","), true
}

// arraySamples are an array type's samples (api/compiler/oracle.json "arrays"): null, then each shape over the element
// type's own samples (a reference element type's are null, so only its referenceShapes' lengths count).
func arraySamples(t JType) []Value {
	rules := tables.ArraySampling()
	var out []Value
	if rules.Null {
		out = append(out, "null")
	}
	elems, shapes := Samples(*t.Elem), rules.Shapes
	if t.Elem.Kind == Ref {
		elems, shapes = []Value{"null"}, rules.ReferenceShapes
	}
	if len(elems) == 0 {
		return out
	}
	for _, shape := range shapes {
		values := make([]Value, len(shape))
		for i, at := range shape {
			values[i] = elems[at%len(elems)]
		}
		out = merge(out, []Value{ArrayValue(values)})
	}
	return out
}

// javaElemName is a primitive or String element type as Java source spells it.
func javaElemName(t JType) string {
	if t.Kind == Str {
		return "String"
	}
	return t.Name
}

// rawName is a reference type's id without the type arguments a generic interface parameter carries
// ("java.util.List<java.lang.String>" is java.util.List).
func rawName(name string) string {
	raw, _, _ := strings.Cut(name, "<")
	return raw
}

// InterfaceValue is the canonical form of a generic interface sample.
func InterfaceValue(typeName, java string) Value { return ifacePrefix + typeName + "#" + java }

func interfaceSample(v Value) (string, string, bool) {
	rest, ok := strings.CutPrefix(v, ifacePrefix)
	if !ok {
		return "", "", false
	}
	return strings.Cut(rest, "#")
}

// GenericName is the id the oracle gives a generic interface parameter type: its raw id and its type arguments' ids.
func GenericName(raw string, args []string) string { return raw + "<" + strings.Join(args, ",") + ">" }

// SplitGeneric splits a GenericName into its raw id and its type arguments (nil for a plain id).
func SplitGeneric(name string) (string, []string) {
	raw, rest, ok := strings.Cut(name, "<")
	if !ok || !strings.HasSuffix(rest, ">") {
		return name, nil
	}
	return raw, topLevel(rest[:len(rest)-1])
}

// topLevel splits a type-argument list at the commas outside brackets.
func topLevel(list string) []string {
	var out []string
	depth, start := 0, 0
	for i, r := range list {
		switch r {
		case '<', '(', '[':
			depth++
		case '>', ')', ']':
			depth--
		case ',':
			if depth == 0 {
				out = append(out, strings.TrimSpace(list[start:i]))
				start = i + 1
			}
		}
	}
	return append(out, strings.TrimSpace(list[start:]))
}

// InterfaceSamples are a generic interface parameter type's constructions (oracle.json "interfaces") that fit its
// type arguments; nil when the interface has no row.
func InterfaceSamples(name string) []Value {
	raw, args := SplitGeneric(name)
	row := tables.InterfaceRow(raw)
	if row == nil || len(args) != row.Arity {
		return nil
	}
	var out []Value
	for _, sample := range row.Samples {
		if sample.Fits(args) {
			out = append(out, InterfaceValue(name, sample.Java))
		}
	}
	return out
}

// interfaceD spells a generic interface sample in D, given the parameter's D type (`List!(string)`): the row's D
// construction with {type} and its type arguments {1}..{N}.
func interfaceD(v Value, dType string) (string, error) {
	name, java, _ := interfaceSample(v)
	raw, _ := SplitGeneric(name)
	row := tables.InterfaceRow(raw)
	if row == nil || dType == "" {
		return "", fmt.Errorf("no D spelling of the sampled %s", name)
	}
	for _, sample := range row.Samples {
		if sample.Java != java {
			continue
		}
		args := dTypeArguments(dType)
		if len(args) != row.Arity {
			return "", fmt.Errorf("the D type %s has no %d type arguments", dType, row.Arity)
		}
		d := strings.ReplaceAll(sample.D, "{type}", dType)
		for i, a := range args {
			d = strings.ReplaceAll(d, fmt.Sprintf("{%d}", i+1), a)
		}
		return d, nil
	}
	return "", fmt.Errorf("oracle.json has no %s construction %s", raw, java)
}

// sampleImports are the import declarations the generic interface samples of the cases' inputs need in D (each
// row sample's "imports"), one per line, in a stable order.
func sampleImports(cases []Case) string {
	seen := map[string]bool{}
	var lines []string
	for _, c := range cases {
		for _, v := range append(append([]Value{}, c.Ctor...), c.Args...) {
			name, java, ok := interfaceSample(v)
			if !ok {
				continue
			}
			raw, _ := SplitGeneric(name)
			row := tables.InterfaceRow(raw)
			if row == nil {
				continue
			}
			for _, sample := range row.Samples {
				if sample.Java != java {
					continue
				}
				for _, imp := range sample.Imports {
					line := "    import " + imp[1] + " : " + imp[0] + ";\n"
					if !seen[line] {
						seen[line] = true
						lines = append(lines, line)
					}
				}
			}
		}
	}
	sort.Strings(lines)
	if len(lines) == 0 {
		return ""
	}
	return strings.Join(lines, "") + "\n"
}

// dTypeArguments are a D template instance's arguments (`BiFunction!(SSLEngine, List!(string), string)`).
func dTypeArguments(d string) []string {
	bang := strings.Index(d, "!")
	if bang < 0 {
		return nil
	}
	rest := d[bang+1:]
	if strings.HasPrefix(rest, "(") && strings.HasSuffix(rest, ")") {
		return topLevel(rest[1 : len(rest)-1])
	}
	return []string{rest}
}

// floatingIn reports whether a result type's comparison needs std.math: a float or double, an array of one, or a
// result compared through a float or double accessor.
func floatingIn(t JType) bool {
	switch {
	case t.Floating():
		return true
	case t.Kind == Array:
		return t.Elem != nil && t.Elem.Floating()
	case t.Kind == Ref:
		if row := tables.ResultRow(t.Name); row != nil {
			for _, o := range row.Observers {
				if o.Returns == "float" || o.Returns == "double" {
					return true
				}
			}
		}
	}
	return false
}

// elemD is the D spelling of an array's primitive or String element type ("" for a reference).
func elemD(t JType) string {
	if t.Kind == Str {
		return "string"
	}
	return PrimD(t.Name)
}

// arrayD spells an array sample in D: a typed literal of its elements (an array of references is only ever sampled
// empty, so it is a typed null).
func arrayD(v Value, t JType, names map[string]string) (string, error) {
	elems, ok := ParseArray(v)
	if !ok || t.Elem == nil {
		return "", fmt.Errorf("an array value %q", head(v, 40))
	}
	if t.Elem.Kind == Ref {
		if len(elems) > 0 {
			return "", fmt.Errorf("a non-empty array of %s", t.Elem)
		}
		element := names[t.Elem.Name]
		if element == "" || element == "Any" {
			element = nullOf(*t.Elem, names)
			element = strings.TrimSuffix(strings.TrimPrefix(element, "cast("), ") null")
		}
		if element == "null" || element == "Any.init" {
			return "", fmt.Errorf("no D spelling of the array element %s", t.Elem)
		}
		return "cast(" + element + "[]) null", nil
	}
	parts := make([]string, len(elems))
	for i, e := range elems {
		if e == "null" {
			parts[i] = "null" // a null String element is "" in D (R26)
			continue
		}
		d, err := elementD(e, *t.Elem)
		if err != nil {
			return "", err
		}
		parts[i] = d
	}
	return "cast(" + elemD(*t.Elem) + "[]) [" + strings.Join(parts, ", ") + "]", nil
}

func head(s string, n int) string {
	if len(s) <= n {
		return s
	}
	return s[:n]
}

// arrayExpectation is the assertion that a call yields an array value, as one statement (a block for elements
// compared one by one).
func arrayExpectation(invoke, r string, returns JType) (string, error) {
	elems, ok := ParseArray(r)
	if r == "null" {
		elems, ok = []Value{}, true // R26: a null D array is empty
	}
	if !ok || returns.Elem == nil {
		return "", fmt.Errorf("an array result %q", head(r, 40))
	}
	if len(elems) == 0 {
		return fmt.Sprintf("assert(%s.length == 0);", invoke), nil
	}
	if returns.Elem.Kind != Ref && !returns.Elem.Floating() {
		d, err := arrayD(r, returns, nil)
		if err != nil {
			return "", err
		}
		return fmt.Sprintf("assert(%s == %s);", invoke, d), nil
	}
	lines := []string{"auto elements = " + invoke + ";", fmt.Sprintf("assert(elements.length == %d);", len(elems))}
	for i, e := range elems {
		at := fmt.Sprintf("elements[%d]", i)
		switch {
		case returns.Elem.Kind == Ref && e == "null":
			lines = append(lines, "assert("+at+" is null);")
		case returns.Elem.Kind == Ref:
			return "", fmt.Errorf("an array result holding an object")
		default:
			d, err := DValue(e, *returns.Elem)
			if err != nil {
				return "", err
			}
			if strings.HasSuffix(d, ".nan") {
				lines = append(lines, "assert(isNaN("+at+"));")
			} else {
				lines = append(lines, "assert(isIdentical("+at+", "+d+"));")
			}
		}
	}
	return "{ " + strings.Join(lines, " ") + " }", nil
}

// observedExpectation is the assertion that a call yields a result compared through its accessors (oracle.json
// "results"): a block binding the result, then one assertion per accessor.
func observedExpectation(invoke, r string, returns JType, exception func(string) (string, error)) (string, error) {
	row := tables.ResultRow(returns.Name)
	parts := strings.Split(strings.TrimPrefix(r, "val:"), "|")
	if row == nil || len(parts) != len(row.Observers) {
		return "", fmt.Errorf("a %s result observed as %q", returns, head(r, 40))
	}
	lines := []string{"auto value = " + invoke + ";"}
	for i, o := range row.Observers {
		t := TString
		if o.Returns != "java.lang.String" {
			t = JType{Kind: Prim, Name: o.Returns}
		}
		line, _, err := expectation("value."+dName(o.Method)+"()", parts[i], t, exception)
		if err != nil {
			return "", err
		}
		lines = append(lines, line)
	}
	return "{ " + strings.Join(lines, " ") + " }", nil
}

// withNullTwins adds, for each sampled case that passes an empty array, the same case with null there when the sample
// lacks it (oracle.json "arrays" null): r26Empty compares the two.
func withNullTwins(params []JType, cases [][]Value) [][]Value {
	if !tables.ArraySampling().Null {
		return cases
	}
	seen := map[string]bool{}
	for _, c := range cases {
		seen[strings.Join(c, "\x00")] = true
	}
	out := cases
	for _, c := range cases {
		for i, v := range c {
			if v != "[]" || params[i].Kind != Array {
				continue
			}
			twin := append([]Value{}, c...)
			twin[i] = "null"
			if key := strings.Join(twin, "\x00"); !seen[key] {
				seen[key] = true
				out = append(out, twin)
			}
		}
	}
	return out
}

// r26Empty reports whether a case passes an empty array where Java tells it from null: its outcome differs from the
// recorded case that passes null there instead. D can't tell the two apart (R26), and a body may follow either
// (B32's `x is null` follows null), so the case isn't replayed.
func r26Empty(c Case, cases []Case, params, ctorParams []JType) bool {
	in := append(append([]Value{}, c.Ctor...), c.Args...)
	types := append(append([]JType{}, ctorParams...), params...)
	if len(c.Ctor) != len(ctorParams) {
		types = append([]JType{}, params...)
		in = c.Args
	}
	for i, v := range in {
		if v != "[]" || i >= len(types) || types[i].Kind != Array {
			continue
		}
		for _, o := range cases {
			other := append(append([]Value{}, o.Ctor...), o.Args...)
			if len(c.Ctor) != len(ctorParams) {
				other = o.Args
			}
			if len(other) != len(in) || other[i] != "null" {
				continue
			}
			same := true
			for j := range in {
				same = same && (j == i || other[j] == in[j])
			}
			// the object's fields after the call are part of the outcome (oracle.json "library" effects)
			if same && (outcome(o) != outcome(c) || strings.Join(o.Fields, "|") != strings.Join(c.Fields, "|")) {
				return true
			}
		}
	}
	return false
}

// emptyAsNull counts the cases r26Empty leaves out.
func emptyAsNull(cases []Case, params, ctorParams []JType) int {
	n := 0
	for _, c := range cases {
		if !nullString(c, params, ctorParams) && r26Empty(c, cases, params, ctorParams) {
			n++
		}
	}
	return n
}

// outcome is a case's recorded result or thrown class, its observations included.
func outcome(c Case) string {
	r := "!" + c.Throws
	if c.Result != nil {
		r = *c.Result
	}
	return r + "|" + strings.Join(c.Observed, "|")
}

// RecordedInputs are the inputs a body is recorded with on Temurin: its sampled inputs, then their R14 twins.
func RecordedInputs(element string, params []JType, values map[string]bool, literals ...map[string][]Value) [][]Value {
	inputs := InputsOf(element, params, values, literals...)
	return append(inputs, R14Twins(params, inputs)...)
}

// loneSurrogates reports whether a String value holds a UTF-16 unit no other completes (a lone surrogate).
func loneSurrogates(v Value) bool {
	return r14Value(v) != v
}

// r14Value is a String value as D holds it (R14): each lone surrogate is U+FFFD.
func r14Value(v Value) Value {
	if !strings.HasPrefix(v, "s:") {
		return v
	}
	units := strings.Fields(v[2:])
	out := make([]string, len(units))
	copy(out, units)
	unit := func(i int) uint64 {
		n, _ := strconv.ParseUint(units[i], 16, 16)
		return n
	}
	for i := 0; i < len(units); i++ {
		u := unit(i)
		switch {
		case u >= 0xd800 && u <= 0xdbff && i+1 < len(units) && unit(i+1) >= 0xdc00 && unit(i+1) <= 0xdfff:
			i++ // a pair
		case u >= 0xd800 && u <= 0xdfff:
			out[i] = "fffd"
		}
	}
	return "s:" + strings.Join(out, " ")
}

// R14Twins are, for each input passing a String with a lone surrogate (oracle.json "r14"), the same input with each
// lone surrogate U+FFFD: what D, whose strings are UTF-8, receives. Each is recorded on Temurin, and replaying it
// replays the lone-surrogate case (r14Twin).
func R14Twins(params []JType, inputs [][]Value) [][]Value {
	if !tables.R14Rules().LoneSurrogateTwins {
		return nil
	}
	seen := map[string]bool{}
	for _, in := range inputs {
		seen[strings.Join(in, ",")] = true
	}
	var out [][]Value
	for _, in := range inputs {
		twin, lone := r14Twin(params, in)
		if !lone {
			continue
		}
		if key := strings.Join(twin, ","); !seen[key] {
			seen[key] = true
			out = append(out, twin)
		}
	}
	return out
}

// r14Twin is an input with its Strings' lone surrogates U+FFFD, and whether it had any.
func r14Twin(params []JType, in []Value) ([]Value, bool) {
	twin := append([]Value{}, in...)
	lone := false
	for i, v := range in {
		if i < len(params) && params[i].Kind == Str && loneSurrogates(v) {
			twin[i], lone = r14Value(v), true
		}
	}
	return twin, lone
}

// r14Replayed reports whether a lone-surrogate case is replayed by its recorded R14 twin: D receives the same
// U+FFFD string for both, so the twin's Temurin outcome is the one D must give.
func r14Replayed(c Case, cases []Case, params, ctorParams []JType) bool {
	types, in := params, c.Args
	if len(c.Ctor) > 0 && len(c.Ctor) == len(ctorParams) {
		types = append(append([]JType{}, ctorParams...), params...)
		in = append(append([]Value{}, c.Ctor...), c.Args...)
	}
	twin, lone := r14Twin(types, in)
	if !lone {
		return false
	}
	key := strings.Join(twin, ",")
	for _, o := range cases {
		if strings.Join(append(append([]Value{}, o.Ctor...), o.Args...), ",") == key {
			return true
		}
	}
	return false
}

// r14Twinned counts the cases r14Replayed leaves to their twins.
func r14Twinned(cases []Case, params, ctorParams []JType) int {
	n := 0
	for _, c := range cases {
		if !nullString(c, params, ctorParams) && r14Replayed(c, cases, params, ctorParams) {
			n++
		}
	}
	return n
}

// elementD spells an array element inside the literal's own cast: an integral or char value as its plain number (the
// cast converts it), anything else as DValue does.
func elementD(v Value, t JType) (string, error) {
	if !t.Integral() || strings.Contains(v, ":") {
		return DValue(v, t)
	}
	n, err := strconv.ParseInt(v, 10, 64)
	if err != nil {
		return "", err
	}
	return intD(n, t.Name == "long"), nil
}

// nativeVersion is the D version a case's samples need (oracle.json "natives"): an object sample, constant or factory
// call of a type whose objects call native code; "" when none does.
func nativeVersion(c Case) string {
	for _, v := range append(append([]Value{}, c.Ctor...), c.Args...) {
		typeID := ""
		if n, ok := ParseNew(v); ok {
			typeID = n.Type
		} else if t, _, _, ok := ParseExpr(v); ok {
			typeID = t
		} else if t, _, ok := valueSample(v); ok {
			typeID = t
		}
		if version := tables.NativeVersion(typeID); typeID != "" && version != "" {
			return version
		}
	}
	return ""
}

// NativeVersions are the D versions a replay's text requires, in order: its `version (FlintNative...)` blocks.
func NativeVersions(replay string) []string {
	var out []string
	seen := map[string]bool{}
	for _, part := range strings.Split(replay, "version (")[1:] {
		version, _, ok := strings.Cut(part, ")")
		if ok && strings.HasPrefix(version, "FlintNative") && !seen[version] {
			seen[version] = true
			out = append(out, version)
		}
	}
	return out
}
