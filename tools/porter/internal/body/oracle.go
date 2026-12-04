// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import (
	"crypto/sha256"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"math"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"unicode/utf16"

	"flint/tools/porter/internal/tables"
)

// The behaviour oracle (porter-plan gate (c)): a translated body's inputs are sampled from its parameter types,
// run once through the pinned Temurin to record a golden file, and replayed in D on DMD and LDC by a unittest the
// porter writes beside the type. A body lands only if its replay passes.

// OracleVersion names the sampling rules; goldens recorded under another version are recorded again.
const OracleVersion = "flint.port-oracle/2"

// MaxCases bounds the inputs of one body (api/compiler/oracle.json).
func MaxCases() int { return tables.MaxCases() }

// CallTimeoutMillis bounds one call on Temurin: a body still running then blocks (a park without a permit, a
// wait) and gets no oracle (api/compiler/oracle.json).
func CallTimeoutMillis() int { return tables.CallTimeoutMillis() }

// Value is one sampled or recorded value in its canonical text: integral and char values in decimal (a char is its
// UTF-16 unit), booleans as true/false, float and double as their canonical bit pattern ("f:" or "d:" and decimal
// Float.floatToIntBits / Double.doubleToLongBits), strings as "s:" and their UTF-16 units in lower-case hex joined by
// spaces, an array as "[" and its elements' values joined by "," and "]", a result compared through its accessors
// (api/compiler/oracle.json "results") as "val:" and their values joined by "|", "null", or "void".
type Value = string

// Case is one oracle case: the arguments and the result or the thrown exception's Java class.
type Case struct {
	Ctor   []Value `json:"ctor,omitempty"` // the receiver's constructor arguments, for a body that reads its object
	Args   []Value `json:"args"`
	Result *Value  `json:"result,omitempty"`
	Throws string  `json:"throws,omitempty"`
	// Observed are a constructor body's observer results, one per Golden.Observers entry: a value, or "!" and the
	// thrown exception's Java class.
	Observed []Value `json:"observed,omitempty"`
	// Fields are the object's fields after the body returned, one per FieldProbe of the body (the whole-library
	// oracle's effects, oracle.json "library" effects); nil when none were recorded.
	Fields []Value `json:"fields,omitempty"`
	// ArgsAfter are the arguments' contents after the body returned, one per argument: an array's canonical value,
	// or "-" for an argument the oracle doesn't read back (oracle.json "library" argumentEffects); nil when none.
	ArgsAfter []Value `json:"argsAfter,omitempty"`
	// StaticsBefore and Statics are the static fields the body writes (OracleBody.Statics), before the call and
	// after it returned (oracle.json "library" staticEffects); nil when none were recorded.
	StaticsBefore []Value `json:"staticsBefore,omitempty"`
	Statics       []Value `json:"statics,omitempty"`
	// Prepared cases call the receiver's ReplayTarget.Prep method before the body (oracle.json "library" advanceWith).
	Prepared bool `json:"prepared,omitempty"`
	// ThrowsMessage is the thrown exception's getMessage() (a String value or "null"), recorded for a body whose sole
	// action is throwing (OracleBody.Messages, oracle.json "library" soleThrows); "" when not recorded.
	ThrowsMessage Value `json:"throwsMessage,omitempty"`
}

// FieldProbe is one field of a body's object that the oracle reads after the body returns (oracle.json "library"
// effects): a void body's receiver, or the object a constructor body made. Kind says how it is compared: "value" (a
// primitive), "word" (a volatile integral or boolean field's atomic word, B46), "string", "array" (of a non-floating
// primitive, element by element), "length" (an array of
// references or Strings, by length, a null one as empty) or "ref" (a reference, by null-ness). Depth is its declaring
// class's distance from the object's static class in D's base-class chain, which mirrors Java's superclass chain.
type FieldProbe struct {
	Owner string // the declaring class (Java)
	Name  string // the field's Java name
	DName string // its D name
	Depth int
	Type  JType
	Kind  string
	// DClass, for a static field, is its class's D spelling: the field reads as DClass.DName.
	DClass string
	// Parent, for a field of an object a reference field holds (oracle.json "library" nestedFields), is that
	// reference field: the probe reads Parent's object's field, Depth counted from Parent's declared class. Temurin
	// records "nil" when Parent holds null.
	Parent *FieldProbe
}

// ThrowableState is a FieldProbe's Owner for a throwable's Java state (oracle.json "library" throwableState): Name
// "message" (getMessage(), a String), "cause" (getCause(), by null-ness) or "class" (getClass().getName(), a
// String), read in D through the compiled tree's runtime (DName is its prefix, <prefix>.throwables and
// <prefix>.names: javaGetMessage, javaGetCause, javaNameOf).
const ThrowableState = "#throwable"

// probeExpr is the D expression a probe reads from obj.
func probeExpr(p FieldProbe, obj string) string {
	switch {
	case p.Parent != nil:
		return fmt.Sprintf("oracleField!(%d, %q)(%s)", p.Depth, p.DName, probeExpr(*p.Parent, obj))
	case p.DClass != "":
		return p.DClass + "." + p.DName
	case p.Owner == ThrowableState && p.Name == "message":
		return fmt.Sprintf("imported!%q.javaGetMessage(%s)", p.DName+".throwables", obj)
	case p.Owner == ThrowableState && p.Name == "cause":
		return fmt.Sprintf("imported!%q.javaGetCause(%s)", p.DName+".throwables", obj)
	case p.Owner == ThrowableState && p.Name == "class":
		return fmt.Sprintf("imported!%q.javaNameOf(%s)", p.DName+".names", obj) // CL70: javac's binary name
	}
	return fmt.Sprintf("oracleField!(%d, %q)(%s)", p.Depth, p.DName, obj)
}

// Golden is one body's recorded behaviour.
type Golden struct {
	Source string `json:"source"` // sha256 of the Java body's text: a changed body records again
	// Ctor is the constructor that makes the receiver of a body that reads its object; Observers are the
	// zero-argument methods a constructor body's cases call on the new object.
	Ctor      string   `json:"ctor,omitempty"`
	Observers []string `json:"observers,omitempty"`
	// Extra are inputs a lane adds by hand (receiver constructor arguments first, as in Case.Ctor then Case.Args):
	// they are recorded on Temurin and replayed with the sampled ones, for branches sampling can't reach.
	Extra [][]Value `json:"extra,omitempty"`
	Cases []Case    `json:"cases"`
}

// HasExtra reports whether every Extra input has a recorded case.
func (g *Golden) HasExtra() bool {
	for _, in := range g.Extra {
		found := false
		for _, c := range g.Cases {
			if strings.Join(append(append([]Value{}, c.Ctor...), c.Args...), ",") == strings.Join(in, ",") {
				found = true
				break
			}
		}
		if !found {
			return false
		}
	}
	return true
}

// GoldenFile is api/port-oracle/<upstream>/<type>.json.
type GoldenFile struct {
	Schema string             `json:"schema"`
	Java   string             `json:"java"`
	Type   string             `json:"type"`
	Bodies map[string]*Golden `json:"bodies"`
}

// Marshal writes a golden file deterministically, one case per line.
func (g *GoldenFile) Marshal() []byte {
	var b strings.Builder
	q := func(s string) string {
		var buf strings.Builder
		e := json.NewEncoder(&buf)
		e.SetEscapeHTML(false)
		_ = e.Encode(s)
		return strings.TrimSuffix(buf.String(), "\n")
	}
	fmt.Fprintf(&b, "{\n\"schema\":%s,\n\"java\":%s,\n\"type\":%s,\n\"bodies\":{", q(g.Schema), q(g.Java), q(g.Type))
	keys := make([]string, 0, len(g.Bodies))
	for k := range g.Bodies {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for i, k := range keys {
		if i > 0 {
			b.WriteString(",")
		}
		body := g.Bodies[k]
		fmt.Fprintf(&b, "\n%s:{\"source\":%s,", q(k), q(body.Source))
		if body.Ctor != "" {
			fmt.Fprintf(&b, "\"ctor\":%s,", q(body.Ctor))
		}
		if len(body.Observers) > 0 {
			obs, _ := json.Marshal(body.Observers)
			fmt.Fprintf(&b, "\"observers\":%s,", obs)
		}
		if len(body.Extra) > 0 {
			extra, _ := json.Marshal(body.Extra)
			fmt.Fprintf(&b, "\"extra\":%s,", extra)
		}
		b.WriteString("\"cases\":[")
		for j, c := range body.Cases {
			if j > 0 {
				b.WriteString(",")
			}
			var line strings.Builder
			e := json.NewEncoder(&line)
			e.SetEscapeHTML(false)
			_ = e.Encode(c)
			b.WriteString("\n" + strings.TrimSuffix(line.String(), "\n"))
		}
		b.WriteString("\n]}")
	}
	b.WriteString("\n}\n}\n")
	return []byte(b.String())
}

// SourceDigest is the golden's key for a Java body.
func SourceDigest(ast *Node, more ...string) string {
	text := OracleVersion + "\n" + ast.Text()
	if len(more) > 0 {
		text += "\n" + strings.Join(more, "\n")
	}
	sum := sha256.Sum256([]byte(text))
	return fmt.Sprintf("%x", sum[:])
}

// Sampleable reports whether the oracle can sample a parameter of this type, and compare a result of it: a primitive,
// a String, a reference, or a one-dimensional array of any of them (api/compiler/oracle.json "arrays").
func Sampleable(t JType) bool {
	if t.Kind == Array {
		return t.Elem != nil && (t.Elem.Kind == Prim || t.Elem.Kind == Str || t.Elem.Kind == Ref)
	}
	return t.Kind == Prim || t.Kind == Str || t.Kind == Ref
}

// Comparable reports whether a result of this type can be compared (a reference only as null, or through its
// accessors when oracle.json's "results" lists it; an array of references only when it holds no object).
func Comparable(t JType) bool {
	return t.Kind == Void || Sampleable(t)
}

func ints(vs ...int64) []Value {
	out := make([]Value, len(vs))
	for i, v := range vs {
		out[i] = strconv.FormatInt(v, 10)
	}
	return out
}

func floats(vs ...float32) []Value {
	out := make([]Value, len(vs))
	for i, v := range vs {
		out[i] = "f:" + strconv.FormatInt(int64(int32(math.Float32bits(v))), 10)
	}
	return out
}

func doubles(vs ...float64) []Value {
	out := make([]Value, len(vs))
	for i, v := range vs {
		out[i] = "d:" + strconv.FormatInt(int64(math.Float64bits(v)), 10)
	}
	return out
}

// StringValue is a Java string's canonical value.
func StringValue(units []uint16) Value {
	parts := make([]string, len(units))
	for i, u := range units {
		parts[i] = strconv.FormatUint(uint64(u), 16)
	}
	return "s:" + strings.Join(parts, " ")
}

func strs(vs ...string) []Value {
	out := make([]Value, len(vs))
	for i, v := range vs {
		out[i] = StringValue(utf16.Encode([]rune(v)))
	}
	return out
}

// Samples are each type's inputs: boundaries, small values, and characters and strings beyond ASCII.
func Samples(t JType) []Value {
	switch t.Kind {
	case Str:
		// no null: a null D string is the empty string (R26), a documented difference the replay can't show
		s := strs("", "a", "abc", "ABC", "a-b", "rwx", "rw-r--r--", "0", "123", "-1", " ", "été", "\U0001F600")
		return append(s, StringValue([]uint16{0xd800}))
	case Ref:
		return []Value{"null"}
	case Array:
		if !Sampleable(t) {
			return nil
		}
		return arraySamples(t)
	}
	switch t.Name {
	case "boolean":
		return []Value{"true", "false"}
	case "byte":
		return ints(0, 1, -1, 2, 7, 42, 127, -128, -42)
	case "short":
		return ints(0, 1, -1, 2, 1000, 32767, -32768, 255, -1000)
	case "char":
		return ints('a', 'z', 'A', 'Z', '0', '9', '-', '_', ' ', 'r', 'w', 'x', 0xe9, 0x3c0, 0xd800, 0xdc00, 0xffff, 0,
			'\n', 0x7f, 0x80)
	case "int":
		return ints(0, 1, -1, 2, 3, 7, 10, 31, 32, 63, 64, 100, -100, 255, 256, 1000, 65535, 65536, math.MaxInt32,
			math.MinInt32, math.MaxInt32-1, math.MinInt32+1, 0x12345678, -0x12345678)
	case "long":
		return ints(0, 1, -1, 2, 31, 32, 63, 64, 1000, math.MaxInt32, math.MinInt32, math.MaxInt64, math.MinInt64,
			1<<40, -(1 << 40), 0x123456789abcdef)
	case "float":
		return floats(0, float32(math.Copysign(0, -1)), 1, -1, 0.5, 1.5, -2.5, 100, 0.1, float32(math.NaN()),
			float32(math.Inf(1)), float32(math.Inf(-1)), math.SmallestNonzeroFloat32, math.MaxFloat32, 2147483648, 1e10)
	case "double":
		return doubles(0, math.Copysign(0, -1), 1, -1, 0.5, 1.5, -2.5, 100, 0.1, math.NaN(), math.Inf(1), math.Inf(-1),
			math.SmallestNonzeroFloat64, math.MaxFloat64, 2147483648, 9.3e18, 1e300)
	}
	return nil
}

// Inputs are a body's sampled argument lists: every combination when there are few, else a deterministic sample
// seeded by the element (each value of each parameter still appears).
func Inputs(element string, params []JType, literals ...map[string][]Value) [][]Value {
	return InputsOf(element, params, nil, literals...)
}

// InputsOf is Inputs where the reference types in values are D value types (a struct or enum such as Locale): they
// can't be null in D, so their pool is only the samples the literals give them (constants, factory calls).
func InputsOf(element string, params []JType, values map[string]bool, literals ...map[string][]Value) [][]Value {
	pools := make([][]Value, len(params))
	total := 1
	for i, p := range params {
		pools[i] = Samples(p)
		if p.Kind == Ref && values[p.Name] {
			pools[i] = nil
		}
		for _, l := range literals {
			pools[i] = merge(pools[i], l[poolKey(p)])
		}
		if len(pools[i]) == 0 {
			return nil
		}
		if total <= MaxCases() {
			total *= len(pools[i])
		}
	}
	if len(params) == 0 {
		return [][]Value{{}}
	}
	var out [][]Value
	if total <= MaxCases() {
		idx := make([]int, len(params))
		for {
			c := make([]Value, len(params))
			for i := range params {
				c[i] = pools[i][idx[i]]
			}
			out = append(out, c)
			k := len(idx) - 1
			for k >= 0 {
				idx[k]++
				if idx[k] < len(pools[k]) {
					break
				}
				idx[k] = 0
				k--
			}
			if k < 0 {
				return out
			}
		}
	}
	longest := 0
	for _, p := range pools {
		if len(p) > longest {
			longest = len(p)
		}
	}
	for i := 0; i < longest; i++ { // every value appears: the i-th of each pool, cycling
		c := make([]Value, len(params))
		for j := range params {
			c[j] = pools[j][i%len(pools[j])]
		}
		out = append(out, c)
	}
	seed := sha256.Sum256([]byte(element))
	state := binary.LittleEndian.Uint64(seed[:8]) | 1
	next := func(n int) int {
		state ^= state << 13
		state ^= state >> 7
		state ^= state << 17
		return int(state % uint64(n))
	}
	for len(out) < MaxCases() {
		c := make([]Value, len(params))
		for j := range params {
			c[j] = pools[j][next(len(pools[j]))]
		}
		out = append(out, c)
	}
	return withNullTwins(params, out)
}

// ---- Java ----

// JavaClassLiteral is the class literal of a parameter type for reflection.
func JavaClassLiteral(t JType) string {
	switch t.Kind {
	case Prim:
		return t.Name + ".class"
	case Str:
		return "String.class"
	case Ref:
		// load() tries the binary names a dotted id can have, so a nested parameter type
		// (java.security.Provider.Service) loads as java.security.Provider$Service; a generic interface parameter
		// (oracle.json "interfaces") is its erasure
		return "load(\"" + rawName(t.Name) + "\")"
	case Array:
		if t.Elem != nil && t.Elem.Kind == Ref {
			return JavaClassLiteral(*t.Elem) + ".arrayType()"
		}
		if t.Elem != nil && (t.Elem.Kind == Prim || t.Elem.Kind == Str) {
			return javaElemName(*t.Elem) + "[].class"
		}
	}
	return "Object.class"
}

// NewValue is a sampled object: the reference type it builds and the constructor's parameter types and arguments
// (each a primitive or a String). Its canonical form is `new:<type id>(<parameter types>)=<arg>|<arg>`.
type NewValue struct {
	Type   string
	Params []JType
	Args   []Value
}

// Value is the canonical form of an object sample.
func (n NewValue) Value() Value {
	names := make([]string, len(n.Params))
	for i, p := range n.Params {
		names[i] = javaTypeName(p)
		if p.Kind == Prim {
			names[i] = p.Name
		}
	}
	return "new:" + n.Type + "(" + strings.Join(names, ",") + ")=" + strings.Join(n.Args, "|")
}

// ParseNew reads an object sample's canonical form.
func ParseNew(v Value) (NewValue, bool) {
	rest, ok := strings.CutPrefix(v, "new:")
	if !ok {
		return NewValue{}, false
	}
	head, args, ok := strings.Cut(rest, "=")
	open := strings.IndexByte(head, '(')
	if !ok || open < 0 || !strings.HasSuffix(head, ")") {
		return NewValue{}, false
	}
	n := NewValue{Type: head[:open]}
	if params := head[open+1 : len(head)-1]; params != "" {
		for _, p := range strings.Split(params, ",") {
			if p == "String" {
				n.Params = append(n.Params, TString)
			} else {
				n.Params = append(n.Params, JType{Kind: Prim, Name: p})
			}
		}
	}
	if args != "" {
		n.Args = strings.Split(args, "|")
	}
	if len(n.Args) != len(n.Params) {
		return NewValue{}, false
	}
	return n, true
}

// A value sample of a D value type (a struct or enum, which has no null): one of the type's own constants,
// `static:<type id>#<FIELD>` (Locale.US, RoundingMode.UP), or a static factory call with literal arguments from the
// type's port plan, `call:<type id>#<method>(<arguments>)` (Currency.getInstance("USD")). Both are spelled the same
// way in Java and in D, through the type.
const (
	staticPrefix = "static:"
	callPrefix   = "call:"
)

// StaticValue is the canonical form of a constant of a type.
func StaticValue(typeID, field string) Value { return staticPrefix + typeID + "#" + field }

var factoryCallRe = regexp.MustCompile(`^([A-Za-z_]\w*)\(((?:"[ !#-\[\]-~]*"|-?\d+L?)(?:, ?(?:"[ !#-\[\]-~]*"|-?\d+L?))*)?\)$`)

// CallValue is the canonical form of a static factory call of a type, or "" when the call isn't a method name with
// ASCII string and integer literal arguments only (the forms Java and D spell alike).
func CallValue(typeID, call string) Value {
	if !factoryCallRe.MatchString(call) {
		return ""
	}
	return callPrefix + typeID + "#" + call
}

// valueSample splits a static or call sample into (type id, member text).
func valueSample(v Value) (string, string, bool) {
	for _, prefix := range []string{staticPrefix, callPrefix} {
		if rest, ok := strings.CutPrefix(v, prefix); ok {
			typeID, member, found := strings.Cut(rest, "#")
			return typeID, member, found
		}
	}
	return "", "", false
}

// JavaValue spells a canonical value as a Java expression of the type.
func JavaValue(v Value, t JType) string {
	if v == "null" {
		return "null"
	}
	if typeID, member, ok := valueSample(v); ok {
		if strings.HasPrefix(v, staticPrefix) {
			return "built(() -> load(\"" + typeID + "\").getField(\"" + member + "\").get(null))"
		}
		return "built(() -> " + typeID + "." + member + ")"
	}
	if elems, ok := ParseArray(v); ok && t.Kind == Array && t.Elem != nil {
		// an array is passed as one Object, never spread into the driver's varargs
		if t.Elem.Kind == Ref {
			return "(Object) java.lang.reflect.Array.newInstance(" + JavaClassLiteral(*t.Elem) + ", " +
				strconv.Itoa(len(elems)) + ")"
		}
		parts := make([]string, len(elems))
		for i, e := range elems {
			parts[i] = JavaValue(e, *t.Elem)
		}
		return "(Object) new " + javaElemName(*t.Elem) + "[] {" + strings.Join(parts, ", ") + "}"
	}
	if raw, java, ok := interfaceSample(v); ok {
		_ = raw
		return "(Object) (" + java + ")"
	}
	if typeID, java, _, ok := ParseExpr(v); ok {
		_ = typeID
		return "built(() -> " + java + ")" // built by reflection: a failure skips the case, never the driver
	}
	if n, ok := ParseNew(v); ok {
		// built by reflection inside a guard: a constructor that throws, or a class that turns out abstract, skips
		// the case (S) instead of losing the body
		classes := make([]string, len(n.Params))
		args := make([]string, len(n.Params))
		for i, p := range n.Params {
			classes[i] = JavaClassLiteral(p)
			args[i] = JavaValue(n.Args[i], p)
		}
		return "built(() -> load(\"" + n.Type + "\").getConstructor(" + strings.Join(classes, ", ") +
			").newInstance(" + strings.Join(args, ", ") + "))"
	}
	switch {
	case strings.HasPrefix(v, "s:"):
		var b strings.Builder
		b.WriteString("\"")
		for _, h := range strings.Fields(v[2:]) {
			n, _ := strconv.ParseUint(h, 16, 16)
			// javac turns a \u escape into its character before it reads the literal (JLS 3.3), so a quote, a
			// backslash or a line break is written as its ordinary escape instead
			switch n {
			case '"':
				b.WriteString(`\"`)
			case '\\':
				b.WriteString(`\\`)
			case '\n':
				b.WriteString(`\n`)
			case '\r':
				b.WriteString(`\r`)
			default:
				fmt.Fprintf(&b, "\\u%04x", n)
			}
		}
		b.WriteString("\"")
		return b.String()
	case strings.HasPrefix(v, "f:"):
		return "Float.intBitsToFloat(" + v[2:] + ")"
	case strings.HasPrefix(v, "d:"):
		return "Double.longBitsToDouble(" + v[2:] + "L)"
	}
	switch t.Name {
	case "byte", "short", "char":
		return "(" + t.Name + ")" + v
	case "long":
		return v + "L"
	}
	return v
}

// OracleBody is what the driver needs to call one body through reflection.
type OracleBody struct {
	Element string
	Type    string // the declaring type's id
	Name    string // the Java method name ("<init>" for a constructor body)
	Static  bool
	Params  []JType
	Returns JType
	Inputs  [][]Value
	// Ctor types the constructor that makes the receiver (Inputs then start with its arguments); nil calls an
	// instance member on an object made without a constructor.
	Ctor []JType
	// Observers are the zero-argument methods a constructor body's cases call.
	Observers []string
	// Abstract makes the receiver (or a constructor body's object) as an instance of a minimal concrete subclass
	// whose constructor calls Ctor (oracle.json "receivers").
	Abstract bool
	// SkipUnmade leaves out a case whose receiver's constructor throws (oracle.json "receivers").
	SkipUnmade bool
	// Concrete is the class whose constructor (typed by Ctor) makes the receiver, when it is not Type itself: a
	// compiled concrete subclass or implementation that inherits the body (oracle.json "library" concreteReceivers).
	// The body is still looked up on Type and runs by Java's dispatch, which reaches it since nothing overrides it.
	Concrete string
	// Inherited looks the method up on Type's superclasses and interfaces when Type doesn't declare it: a default
	// method the whole-library compile copies into an implementing class (CL26).
	Inherited bool
	// Fields are read from the object after a case returns (oracle.json "library" effects): each case's line then
	// carries "\tfields:" and their values.
	Fields []FieldProbe
	// ResultFields are read from a non-null object result of the declared result class (oracle.json "library"
	// objectResults): the case records "obj:" and the result's class, then "\tfields:" and their values.
	ResultFields []FieldProbe
	// Statics are the static fields a static body writes, read before and after each call (oracle.json "library"
	// staticEffects): the case's line carries "\tstatics:" before ">" after.
	Statics []FieldProbe
	// ArgEffects reads the arrays passed in back after each call (oracle.json "library" argumentEffects): the line
	// carries "\targs:" and one value per argument.
	ArgEffects bool
	// Messages records a thrown exception's getMessage() too (an "E" line carries "\tmsg:" and its value).
	Messages bool
	// Factory, when set, is the static method of Type (by Java name, typed by Ctor) that makes the receiver instead of
	// a constructor (oracle.json "library" validInputs: a class no constructor makes).
	Factory string
	// Prep, when set, is a zero-argument method of the receiver's class that the inputs from PrepFrom on call on the
	// receiver before the body (oracle.json "library" advanceWith): Java state a fresh object never has.
	Prep     string
	PrepFrom int
}

// JavaDriver is a single-file Java program (run with `java --add-opens ... Driver.java`) printing one line per case:
// `<body index>\t<case index>\tR\t<value>` or `...\tE\t<exception class>`. Instance members run on an object made
// without a constructor (Unsafe.allocateInstance): the oracle only samples bodies that never read their receiver.
func JavaDriver(bodies []OracleBody) string {
	var b strings.Builder
	b.WriteString(`// Generated by flint-porter's body oracle; not stored.
import java.lang.reflect.*;

public class Driver {
    static Class<?> load(String id) throws Exception {
        String name = id;
        while (true) {
            try { return Class.forName(name); } catch (ClassNotFoundException e) {
                int dot = name.lastIndexOf('.');
                if (dot < 0) throw e;
                name = name.substring(0, dot) + "$" + name.substring(dot + 1);
            }
        }
    }
    // An abstract class gets an empty subclass in its own package, so an instance exists without a constructor.
    static java.util.Map<Class<?>, Class<?>> concretes = new java.util.HashMap<>();
    static Class<?> concrete(Class<?> c) throws Exception {
        if (!Modifier.isAbstract(c.getModifiers()) || c.isInterface()) return c;
        Class<?> made = concretes.get(c);
        if (made != null) return made;
        java.io.ByteArrayOutputStream bytes = new java.io.ByteArrayOutputStream();
        java.io.DataOutputStream out = new java.io.DataOutputStream(bytes);
        out.writeInt(0xCAFEBABE);
        out.writeShort(0);
        out.writeShort(52);
        out.writeShort(5);
        out.writeByte(1);
        out.writeUTF(c.getName().replace('.', '/') + "$FlintPortOracle");
        out.writeByte(7);
        out.writeShort(1);
        out.writeByte(1);
        out.writeUTF(c.getName().replace('.', '/'));
        out.writeByte(7);
        out.writeShort(3);
        out.writeShort(0x1031);
        out.writeShort(2);
        out.writeShort(4);
        for (int i = 0; i < 4; i++) out.writeShort(0);
        made = java.lang.invoke.MethodHandles.privateLookupIn(c, java.lang.invoke.MethodHandles.lookup())
            .defineClass(bytes.toByteArray());
        concretes.put(c, made);
        return made;
    }
    // A sampled object whose construction fails skips its case (S) rather than the whole body.
    static final Object UNBUILT = new Object();
    static Object built(java.util.concurrent.Callable<Object> make) {
        try { return make.call(); } catch (Throwable e) { return UNBUILT; }
    }
    static boolean unbuilt(Object[] args) {
        for (Object x : args) if (x == UNBUILT) return true;
        return false;
    }
    // An abstract class's object, for a body that reads it: a generated subclass whose only constructor calls the
    // class's own constructor with these parameter types (oracle.json "receivers"), and implements nothing else.
    static int made = 0;
    static Constructor<?> concreteWith(Class<?> c, Class<?>... params) throws Exception {
        String self = c.getName().replace('.', '/') + "$FlintPortOracle" + (made++);
        String descriptor = java.lang.invoke.MethodType.methodType(void.class, params).toMethodDescriptorString();
        java.io.ByteArrayOutputStream code = new java.io.ByteArrayOutputStream();
        code.write(0x2a);
        int slot = 1;
        for (Class<?> p : params) {
            int op = p == long.class ? 0x16 : p == float.class ? 0x17 : p == double.class ? 0x18
                : p.isPrimitive() ? 0x15 : 0x19;
            code.write(op);
            code.write(slot);
            slot += p == long.class || p == double.class ? 2 : 1;
        }
        code.write(0xb7);
        code.write(0);
        code.write(8);
        code.write(0xb1);
        java.io.ByteArrayOutputStream bytes = new java.io.ByteArrayOutputStream();
        java.io.DataOutputStream out = new java.io.DataOutputStream(bytes);
        out.writeInt(0xCAFEBABE);
        out.writeShort(0);
        out.writeShort(52);
        out.writeShort(10);
        out.writeByte(1);
        out.writeUTF(self);
        out.writeByte(7);
        out.writeShort(1);
        out.writeByte(1);
        out.writeUTF(c.getName().replace('.', '/'));
        out.writeByte(7);
        out.writeShort(3);
        out.writeByte(1);
        out.writeUTF("<init>");
        out.writeByte(1);
        out.writeUTF(descriptor);
        out.writeByte(12);
        out.writeShort(5);
        out.writeShort(6);
        out.writeByte(10);
        out.writeShort(4);
        out.writeShort(7);
        out.writeByte(1);
        out.writeUTF("Code");
        out.writeShort(0x1031);
        out.writeShort(2);
        out.writeShort(4);
        out.writeShort(0);
        out.writeShort(0);
        out.writeShort(1);
        out.writeShort(0x0001);
        out.writeShort(5);
        out.writeShort(6);
        out.writeShort(1);
        out.writeShort(9);
        out.writeInt(12 + code.size());
        out.writeShort(slot);
        out.writeShort(slot);
        out.writeInt(code.size());
        out.write(code.toByteArray());
        out.writeShort(0);
        out.writeShort(0);
        out.writeShort(0);
        Class<?> sub = java.lang.invoke.MethodHandles.privateLookupIn(c, java.lang.invoke.MethodHandles.lookup())
            .defineClass(bytes.toByteArray());
        return sub.getDeclaredConstructor(params);
    }
    // The method a body is, declared by c or, for one the compiled library copies into c, inherited by it.
    static Method find(Class<?> c, boolean inherited, String name, Class<?>... params) throws Exception {
        try {
            return c.getDeclaredMethod(name, params);
        } catch (NoSuchMethodException e) {
            if (!inherited) throw e;
            java.util.ArrayDeque<Class<?>> todo = new java.util.ArrayDeque<>();
            if (c.getSuperclass() != null) todo.add(c.getSuperclass());
            todo.addAll(java.util.Arrays.asList(c.getInterfaces()));
            while (!todo.isEmpty()) {
                Class<?> s = todo.poll();
                try {
                    return s.getDeclaredMethod(name, params);
                } catch (NoSuchMethodException next) {
                    if (s.getSuperclass() != null) todo.add(s.getSuperclass());
                    todo.addAll(java.util.Arrays.asList(s.getInterfaces()));
                }
            }
            throw e;
        }
    }
    // The fields a case reads from the object after the body returns (the whole-library oracle's effects): each
    // declaring class and name; null when the body has none.
    static String[][] FS = null, RFS = null, SS = null;
    static boolean AS = false, MS = false;
    // a thrown exception's class, and its message when the body records it (OracleBody.Messages)
    static String thrown(boolean ms, Throwable t) {
        return "E\t" + t.getClass().getName() + (ms ? "\tmsg:" + snap(t.getMessage(), String.class) : "");
    }
    // a throwable's Java state (ThrowableState): getMessage(), getCause() by null-ness, getClass().getName()
    static String throwable(Object o, String what) {
        Throwable t = (Throwable) o;
        switch (what) {
            case "message": return snap(t.getMessage(), String.class);
            case "cause": return t.getCause() == null ? "null" : "ref";
            default: return canon(o.getClass().getName(), String.class);
        }
    }
    // the static fields a static body writes (oracle.json "library" staticEffects), read before and after a call
    static String statics(String[][] spec) {
        StringBuilder b = new StringBuilder();
        for (int i = 0; i < spec.length; i++) {
            if (i > 0) b.append('|');
            try {
                Field f = load(spec[i][0]).getDeclaredField(spec[i][1]);
                f.setAccessible(true);
                b.append(snap(f.get(null), f.getType()));
            } catch (Throwable e) {
                return "!";
            }
        }
        return b.toString();
    }
    // the arrays passed in, read back after a call (oracle.json "library" argumentEffects); "-" for any other argument
    static String argsAfter(boolean on, Object[] args) {
        if (!on) return "";
        StringBuilder b = new StringBuilder("\targs:");
        boolean any = false;
        for (int i = 0; i < args.length; i++) {
            if (i > 0) b.append('|');
            Object a = args[i];
            if (a != null && a.getClass().isArray() && (a.getClass().getComponentType().isPrimitive()
                    || a.getClass().getComponentType() == String.class)) {
                b.append(canon(a, a.getClass()));
                any = true;
            } else {
                b.append('-');
            }
        }
        return any ? b.toString() : "";
    }
    // a non-null object result, compared by its class and its fields (the whole-library oracle's objectResults)
    static String object(Object r, String canon, String[][] spec) {
        if (spec == null || r == null || !canon.equals("ref")) return canon;
        String f = fields(r, spec);
        return f.equals("\tfields:!") ? canon : "obj:" + r.getClass().getName() + f;
    }
    static String fields(Object o, String[][] spec) {
        if (spec == null || o == null) return "";
        StringBuilder b = new StringBuilder("\tfields:");
        for (int i = 0; i < spec.length; i++) {
            if (i > 0) b.append('|');
            try {
                if (spec[i][0].equals("#throwable")) {
                    b.append(throwable(o, spec[i][1]));
                    continue;
                }
                if (spec[i].length == 4) {
                    // a field of the object a reference field holds (FieldProbe.Parent): "nil" when it holds null
                    Field p = load(spec[i][0]).getDeclaredField(spec[i][1]);
                    p.setAccessible(true);
                    Object held = p.get(o);
                    if (held == null) {
                        b.append("nil");
                        continue;
                    }
                    Field f = load(spec[i][2]).getDeclaredField(spec[i][3]);
                    f.setAccessible(true);
                    b.append(snap(f.get(held), f.getType()));
                    continue;
                }
                Field f = load(spec[i][0]).getDeclaredField(spec[i][1]);
                f.setAccessible(true);
                b.append(snap(f.get(o), f.getType()));
            } catch (Throwable e) {
                return "\tfields:!";
            }
        }
        return b.toString();
    }
    static String snap(Object v, Class<?> t) {
        // an array of references, or a long one (a buffer), by its length
        if (t.isArray() && (!t.getComponentType().isPrimitive() || v != null && Array.getLength(v) > 64))
            return "len:" + (v == null ? 0 : Array.getLength(v));
        if (v instanceof String s && s.length() > 256) return "long"; // a long text isn't compared
        if (t.isPrimitive() || t == String.class || t.isArray()) return canon(v, t);
        return v == null ? "null" : "ref";
    }
    // an object sample built from its parts (ExprValue): by reflection, so a class the driver can't name or a member it
    // can't reach fails the case at run time, never the driver's compile
    static Object newObj(String type, Class<?>[] ps, Object... args) throws Exception {
        Constructor<?> k = load(type).getDeclaredConstructor(ps);
        k.setAccessible(true);
        return k.newInstance(args);
    }
    static Object newInner(Object outer, String type, Class<?>[] ps, Object... args) throws Exception {
        Class<?>[] all = new Class<?>[ps.length + 1];
        all[0] = outer.getClass();
        System.arraycopy(ps, 0, all, 1, ps.length);
        Object[] values = new Object[args.length + 1];
        values[0] = outer;
        System.arraycopy(args, 0, values, 1, args.length);
        Class<?> c = load(type);
        for (Constructor<?> k : c.getDeclaredConstructors()) {
            Class<?>[] kp = k.getParameterTypes();
            if (kp.length == all.length && kp[0].isInstance(outer)) {
                boolean same = true;
                for (int i = 1; i < kp.length; i++) same = same && kp[i] == all[i];
                if (same) {
                    k.setAccessible(true);
                    return k.newInstance(values);
                }
            }
        }
        throw new NoSuchMethodException(type);
    }
    static Object callStatic(String type, String name, Class<?>[] ps, Object... args) throws Exception {
        Method m = load(type).getDeclaredMethod(name, ps);
        m.setAccessible(true);
        return m.invoke(null, args);
    }
    static Object getStatic(String type, String name) throws Exception {
        Field f = load(type).getDeclaredField(name);
        f.setAccessible(true);
        return f.get(null);
    }
    static Object receiver(Class<?> c) throws Exception {
        c = concrete(c);
        Field f = Class.forName("sun.misc.Unsafe").getDeclaredField("theUnsafe");
        f.setAccessible(true);
        Object u = f.get(null);
        return u.getClass().getMethod("allocateInstance", Class.class).invoke(u, c);
    }
    static final java.util.Map<String, String[]> observed = new java.util.HashMap<>();
    static String canon(Object v, Class<?> t) {
        if (t == void.class) return "void";
        if (v == null) return "null";
        if (v instanceof Character ch) return Integer.toString(ch.charValue());
        if (v instanceof Float f) return "f:" + Float.floatToIntBits(f);
        if (v instanceof Double d) return "d:" + Double.doubleToLongBits(d);
        if (v instanceof String s) {
            StringBuilder b = new StringBuilder("s:");
            for (int i = 0; i < s.length(); i++) {
                if (i > 0) b.append(' ');
                b.append(Integer.toHexString(s.charAt(i)));
            }
            return b.toString();
        }
        if (v instanceof Number || v instanceof Boolean) return v.toString();
        if (v.getClass().isArray()) {
            // element by element; an array holding an object (or another array) isn't compared
            StringBuilder b = new StringBuilder("[");
            for (int i = 0; i < Array.getLength(v); i++) {
                String e = canon(Array.get(v, i), v.getClass().getComponentType());
                if (e.equals("ref") || e.startsWith("[") || e.startsWith("val:")) return "ref";
                if (i > 0) b.append(',');
                b.append(e);
            }
            return b.append(']').toString();
        }
        String[] accessors = observed.get(t.getName());
        if (accessors != null) {
            // a value-like result (oracle.json "results"): its accessors' values, or what they throw
            StringBuilder b = new StringBuilder("val:");
            for (int i = 0; i < accessors.length; i++) {
                if (i > 0) b.append('|');
                try {
                    Method o = t.getMethod(accessors[i]);
                    String e = canon(o.invoke(v), o.getReturnType());
                    if (e.equals("ref") || e.startsWith("[") || e.startsWith("val:")) return "ref";
                    b.append(e);
                } catch (InvocationTargetException e) {
                    b.append('!').append(e.getCause().getClass().getName());
                } catch (Exception e) {
                    return "ref";
                }
            }
            return b.toString();
        }
        return "ref";
    }
    // Every call runs on a daemon worker with a time limit: a body that blocks (a park with no permit, a wait)
    // prints T for its remaining cases instead of hanging the recording, and main exits past the stuck worker.
    static java.util.concurrent.ExecutorService worker = newWorker();
    static java.util.Set<Integer> timedOut = new java.util.HashSet<>();
    static java.util.concurrent.ExecutorService newWorker() {
        return java.util.concurrent.Executors.newSingleThreadExecutor(r -> {
            Thread t = new Thread(r, "flint-port-oracle");
            t.setDaemon(true);
            return t;
        });
    }
    static void timed(int body, int index, java.util.concurrent.Callable<String> call) {
        String out;
        if (timedOut.contains(body)) {
            out = "T\ttimeout";
        } else {
            java.util.concurrent.Future<String> f = worker.submit(call);
            try {
                out = f.get(` + fmt.Sprint(CallTimeoutMillis()) + `, java.util.concurrent.TimeUnit.MILLISECONDS);
            } catch (java.util.concurrent.TimeoutException e) {
                f.cancel(true);
                worker.shutdownNow();
                worker = newWorker();
                timedOut.add(body);
                out = "T\ttimeout";
            } catch (Throwable e) {
                out = "X\t" + e;
            }
        }
        System.out.println(body + "\t" + index + "\t" + out);
    }
    static void run(int body, int index, Method m, Object self, Object... args) {
        String[][] fs = FS, rfs = RFS, ss = SS;
        boolean as = AS, ms = MS;
        timed(body, index, () -> {
        if (unbuilt(args)) return "S\tunbuilt";
        String out;
        try {
            String before = ss == null ? null : statics(ss);
            Object r = m.invoke(self, args);
            out = "R\t" + (self != null && r == self ? "self" : object(r, canon(r, m.getReturnType()), rfs))
                + fields(self, fs) + argsAfter(as, args)
                + (ss == null ? "" : "\tstatics:" + before + ">" + statics(ss));
        } catch (InvocationTargetException e) {
            out = thrown(ms, e.getCause());
        } catch (Throwable e) {
            out = "X\t" + e;
        }
        return out;
        });
    }
    // a receiver is made by a constructor, or by a static factory of its class (OracleBody.Factory)
    static Object build(Object k, Object[] cargs) throws Exception {
        if (k instanceof Constructor<?> c) return c.newInstance(cargs);
        return ((Method) k).invoke(null, cargs);
    }
    static void make(int body, int index, Object k, Object[] cargs, Method m, Object... args) {
        make(body, index, k, cargs, false, m, args);
    }
    // skip: a case whose receiver isn't made (its constructor throws) is left out (oracle.json "receivers")
    static void make(int body, int index, Object k, Object[] cargs, boolean skip, Method m, Object... args) {
        make(body, index, k, cargs, skip, null, m, args);
    }
    // the receiver's method a prepared case calls first (OracleBody.Prep), found up its class chain: no argument, or
    // one int or long, called with 1
    static void prepare(Object self, String name) throws Exception {
        for (Class<?> x = self.getClass(); x != null; x = x.getSuperclass()) {
            for (Method p : x.getDeclaredMethods()) {
                if (!p.getName().equals(name) || Modifier.isStatic(p.getModifiers())) continue;
                Class<?>[] ts = p.getParameterTypes();
                if (ts.length == 0) {
                    p.setAccessible(true);
                    p.invoke(self);
                    return;
                }
                if (ts.length == 1 && (ts[0] == int.class || ts[0] == long.class)) {
                    p.setAccessible(true);
                    p.invoke(self, ts[0] == long.class ? (Object) 1L : (Object) 1);
                    return;
                }
            }
        }
        throw new NoSuchMethodException(name);
    }
    // prep: a prepared case advances the receiver first (its Prep method); a receiver it can't advance skips the case
    static void make(int body, int index, Object k, Object[] cargs, boolean skip, String prep, Method m,
            Object... args) {
        String[][] fs = FS, rfs = RFS;
        boolean as = AS, ms = MS;
        timed(body, index, () -> {
        if (unbuilt(cargs) || unbuilt(args)) return "S\tunbuilt";
        String out;
        try {
            Object self;
            try {
                self = build(k, cargs);
                if (prep != null) prepare(self, prep);
            } catch (InvocationTargetException e) {
                if (skip || prep != null) return "S\tunmade";
                throw e;
            }
            Object r = m.invoke(self, args);
            out = "R\t" + (self != null && r == self ? "self" : object(r, canon(r, m.getReturnType()), rfs))
                + fields(self, fs) + argsAfter(as, args);
        } catch (InvocationTargetException e) {
            out = thrown(ms, e.getCause());
        } catch (Throwable e) {
            out = "X\t" + e;
        }
        return out;
        });
    }
    static void observe(int body, int index, Constructor<?> k, Method[] observers, Object... cargs) {
        String[][] fs = FS;
        timed(body, index, () -> {
        if (unbuilt(cargs)) return "S\tunbuilt";
        String out;
        try {
            Object self = k.newInstance(cargs);
            StringBuilder b = new StringBuilder("R\tobs:");
            for (int i = 0; i < observers.length; i++) {
                if (i > 0) b.append('|');
                try {
                    b.append(canon(observers[i].invoke(self), observers[i].getReturnType()));
                } catch (InvocationTargetException e) {
                    b.append('!').append(e.getCause().getClass().getName());
                }
            }
            out = b.toString() + fields(self, fs);
        } catch (InvocationTargetException e) {
            out = "E\t" + e.getCause().getClass().getName();
        } catch (Throwable e) {
            out = "X\t" + e;
        }
        return out;
        });
    }
    public static void main(String[] a) throws Exception {
`)
	for _, r := range tables.ResultRows() {
		names := make([]string, len(r.Observers))
		for i, o := range r.Observers {
			names[i] = strconv.Quote(o.Method)
		}
		fmt.Fprintf(&b, "        observed.put(%q, new String[] {%s});\n", r.Java, strings.Join(names, ", "))
	}
	// the bodies run from methods of at most bodiesPerRun each: one method of thousands of calls passes the JVM's 64
	// KB limit on a method's code
	const bodiesPerRun = 1000
	for i := 0; i < len(bodies); i += bodiesPerRun {
		fmt.Fprintf(&b, "        run%d();\n", i/bodiesPerRun)
	}
	b.WriteString("        System.out.flush();\n        Runtime.getRuntime().halt(0); // past any worker a timed-out call left blocked\n    }\n")
	for i := range bodies {
		if i%bodiesPerRun == 0 {
			if i > 0 {
				b.WriteString("    }\n")
			}
			fmt.Fprintf(&b, "    static void run%d() {\n", i/bodiesPerRun)
		}
		fmt.Fprintf(&b, "        try { body%d(); } catch (Throwable e) { System.out.println(\"%d\\t-1\\tX\\t\" + e); }\n", i, i)
	}
	if len(bodies) > 0 {
		b.WriteString("    }\n")
	}
	for i, body := range bodies {
		classes := make([]string, len(body.Params))
		for j, p := range body.Params {
			classes[j] = JavaClassLiteral(p)
		}
		fmt.Fprintf(&b, "    static void body%d() throws Exception {\n", i)
		for _, set := range []struct {
			name   string
			probes []FieldProbe
		}{{"FS", body.Fields}, {"RFS", body.ResultFields}, {"SS", body.Statics}} {
			if len(set.probes) == 0 {
				fmt.Fprintf(&b, "        %s = null;\n", set.name)
				continue
			}
			specs := make([]string, len(set.probes))
			for j, f := range set.probes {
				specs[j] = fmt.Sprintf("{%q, %q}", f.Owner, f.Name)
				if f.Parent != nil {
					specs[j] = fmt.Sprintf("{%q, %q, %q, %q}", f.Parent.Owner, f.Parent.Name, f.Owner, f.Name)
				}
			}
			fmt.Fprintf(&b, "        %s = new String[][] {%s};\n", set.name, strings.Join(specs, ", "))
		}
		fmt.Fprintf(&b, "        AS = %t;\n        MS = %t;\n", body.ArgEffects, body.Messages)
		fmt.Fprintf(&b, "        Class<?> c = load(%q);\n", body.Type)
		if body.Ctor != nil {
			kc := make([]string, len(body.Ctor))
			for j, p := range body.Ctor {
				kc[j] = JavaClassLiteral(p)
			}
			switch {
			case body.Abstract:
				fmt.Fprintf(&b, "        Constructor<?> k = concreteWith(c%s);\n", prefixed(kc))
			case body.Concrete != "":
				fmt.Fprintf(&b, "        Constructor<?> k = load(%q).getDeclaredConstructor(%s);\n", body.Concrete,
					strings.Join(kc, ", "))
			case body.Factory != "":
				fmt.Fprintf(&b, "        Method k = c.getDeclaredMethod(%q%s);\n", body.Factory, prefixed(kc))
			default:
				fmt.Fprintf(&b, "        Constructor<?> k = c.getDeclaredConstructor(%s);\n", strings.Join(kc, ", "))
			}
			b.WriteString("        k.setAccessible(true);\n")
		}
		if body.Name == "<init>" {
			b.WriteString("        Method[] obs = new Method[] {")
			for j, o := range body.Observers {
				if j > 0 {
					b.WriteString(", ")
				}
				fmt.Fprintf(&b, "c.getDeclaredMethod(%q)", o)
			}
			b.WriteString("};\n        for (Method o : obs) o.setAccessible(true);\n")
			for k, in := range body.Inputs {
				fmt.Fprintf(&b, "        observe(%d, %d, k, obs%s);\n", i, k, prefixed(javaArgs(in, body.Ctor)))
			}
			b.WriteString("    }\n")
			continue
		}
		fmt.Fprintf(&b, "        Method m = find(c, %t, %q%s);\n", body.Inherited, body.Name, prefixed(classes))
		b.WriteString("        m.setAccessible(true);\n")
		if body.Ctor != nil {
			n := len(body.Ctor)
			for k, in := range body.Inputs {
				skip := ""
				if body.SkipUnmade {
					skip = "true, "
				}
				if body.Prep != "" && k >= body.PrepFrom {
					// a prepared case: the receiver advanced by its Prep method first
					skip = fmt.Sprintf("%t, %q, ", body.SkipUnmade, body.Prep)
				}
				fmt.Fprintf(&b, "        make(%d, %d, k, new Object[] {%s}, %sm%s);\n", i, k,
					strings.Join(javaArgs(in[:n], body.Ctor), ", "), skip, prefixed(javaArgs(in[n:], body.Params)))
			}
			b.WriteString("    }\n")
			continue
		}
		if body.Static {
			b.WriteString("        Object self = null;\n")
		} else {
			b.WriteString("        Object self = receiver(c);\n")
		}
		for k, in := range body.Inputs {
			args := make([]string, len(in))
			for j, v := range in {
				args[j] = JavaValue(v, body.Params[j])
				if v == "null" {
					args[j] = "(" + javaTypeName(body.Params[j]) + ") null"
				}
			}
			fmt.Fprintf(&b, "        run(%d, %d, m, self%s);\n", i, k, prefixed(args))
		}
		b.WriteString("    }\n")
	}
	b.WriteString("}\n")
	return b.String()
}

func javaArgs(in []Value, types []JType) []string {
	out := make([]string, len(in))
	for j, v := range in {
		out[j] = JavaValue(v, types[j])
		if v == "null" {
			out[j] = "(" + javaTypeName(types[j]) + ") null"
		}
	}
	return out
}

func javaTypeName(t JType) string {
	if t.Kind == Str {
		return "String"
	}
	return "Object"
}

func prefixed(items []string) string {
	if len(items) == 0 {
		return ""
	}
	return ", " + strings.Join(items, ", ")
}

// ---- D ----

// DValue spells a canonical value as a D expression of the type (R14: a string's lone surrogate is U+FFFD).
func DValue(v Value, t JType) (string, error) {
	if v == "null" {
		if t.Kind == Str {
			return "", fmt.Errorf("a null String (R26)")
		}
		return nullOf(t, nil), nil
	}
	switch {
	case strings.HasPrefix(v, "s:"):
		var units []uint16
		for _, h := range strings.Fields(v[2:]) {
			n, _ := strconv.ParseUint(h, 16, 16)
			units = append(units, uint16(n))
		}
		return stringD(utf8Of(units)), nil
	case strings.HasPrefix(v, "f:"):
		bits, _ := strconv.ParseInt(v[2:], 10, 64)
		f := math.Float32frombits(uint32(int32(bits)))
		if f == 0 && math.Signbit(float64(f)) {
			return "-0.0f", nil
		}
		return floatExact(float64(f), true), nil
	case strings.HasPrefix(v, "d:"):
		bits, _ := strconv.ParseInt(v[2:], 10, 64)
		f := math.Float64frombits(uint64(bits))
		if f == 0 && math.Signbit(f) {
			return "-0.0", nil
		}
		return floatExact(f, false), nil
	}
	n, err := strconv.ParseInt(v, 10, 64)
	switch t.Name {
	case "boolean":
		return v, nil
	case "char":
		return charD(uint16(n)), err
	case "byte", "short":
		return "cast(" + PrimD(t.Name) + ") " + intOperand(n, false), err
	case "long":
		return intOperand(n, true), err
	}
	return intOperand(n, false), err
}

func intOperand(n int64, long bool) string {
	s := intD(n, long)
	if n < 0 && !strings.HasSuffix(s, ".min") {
		return "(" + s + ")"
	}
	return s
}

// floatExact is a floating value that survives any intermediate precision: hexadecimal unless it is special.
func floatExact(v float64, isFloat bool) string {
	switch {
	case math.IsNaN(v):
		if isFloat {
			return "float.nan"
		}
		return "double.nan"
	case math.IsInf(v, 1), math.IsInf(v, -1):
		s := "double.infinity"
		if isFloat {
			s = "float.infinity"
		}
		if v < 0 {
			return "-" + s
		}
		return s
	}
	bits, suffix := 64, ""
	if isFloat {
		bits, suffix = 32, "f"
	}
	return strconv.FormatFloat(v, 'x', -1, bits) + suffix
}

// DReplay is one body's unittest: each case calls the D member and compares with the golden. exception maps a Java
// exception class to the D class to expect (and records its import); an unmapped class refuses the body.
// setup, when not empty, makes the unittest @system and runs before the cases (an instance made without a
// constructor).
// ReplayTarget says how a replay reaches the body. Call is the callee ("C.m", "self.C.m", or the member name when
// New constructs a receiver per case from Case.Ctor typed by CtorParams). A constructor body's replay sets New and
// Observers (D member names, typed by ObserverTypes) and leaves Call empty.
type ReplayTarget struct {
	Call, New, Setup string
	CtorParams       []JType
	Observers        []string
	ObserverTypes    []JType
	// Names spell the reference parameter types in the replay's module (Java type id -> D type), for typed nulls.
	Names map[string]string
	// Values are the reference types that are D value types (struct or enum): sampled without null, a sampled
	// object built without new.
	Values map[string]bool
	// Spread writes each case that doesn't fit one line with every argument and expected value in a local of its
	// own (long strings built piece by piece), for a replay whose compact form dfmt leaves over 120 columns.
	Spread bool
	// Sandbox runs the replay in a fresh private directory (Sandboxed): its cases create files.
	Sandbox bool
	// Abstract makes New's objects as std.typecons.BlackHole!(New), a minimal concrete subclass with New's
	// constructors, for an abstract class's body that reads its object (oracle.json "receivers").
	Abstract bool
	// NullFields marks a receiver made without a constructor, every field null (the whole-library oracle's,
	// oracle.json "library" r26Fields): a String result Temurin spells with "null" is also met by D's text for an
	// empty field (NullText).
	NullFields bool
	// Via is the concrete class whose constructor makes New's object (the whole-library oracle's, oracle.json
	// "library" concreteReceivers): a compiled subclass or implementation that inherits the body, its object typed as
	// New (the declaring type, as the subclass instance sees it) so the call reaches the body under test.
	Via string
	// Unbox compares a non-null result of a box type through its accessor (the whole-library oracle's, oracle.json
	// "library" boxes): Temurin records a box by its value, D's result is the compiled box class.
	Unbox *Unboxing
	// Fields are the object's fields a case that recorded them compares after the body returns (the whole-library
	// oracle's effects, oracle.json "library" effects): New's object made per case, or a constructor body's.
	Fields []FieldProbe
	// LongArrays, when set, compares an array result of more elements than it by its length and a digest of its
	// elements instead of a literal (the whole-library oracle's: a 2^25-element literal exhausts the compiler).
	LongArrays int
	// ArgEffects compares the arrays passed in after a case returns (Case.ArgsAfter), and Statics the static fields
	// the body writes, set to Temurin's values before the call and compared after it (Case.StaticsBefore and
	// Statics; oracle.json "library" argumentEffects and staticEffects).
	ArgEffects bool
	Statics    []FieldProbe
	// Prep is the call (D member and arguments, "skip(1)") a prepared case's receiver makes before the body
	// (Case.Prepared).
	Prep string
	// Factory is the D static member of New that makes the receiver instead of a constructor.
	Factory string
	// MessageRuntime, for a body whose sole action is throwing, is the tree's runtime prefix whose
	// throwables.javaGetMessage reads the thrown exception's message, compared with Case.ThrowsMessage.
	MessageRuntime string
	// OwnMinimal makes an abstract class's objects as MinimalSubclass, declared in the module copy, instead of
	// std.typecons.BlackHole (oracle.json "library" ownMinimalSubclass).
	OwnMinimal bool
	// MaskIdentity compares a String result through oracleMaskIdentity when Temurin's text holds a class name
	// followed by '@' and an identity hash (Object.toString's spelling): the hash differs between two runs of one
	// JVM, so both sides' hex digits are masked and the class name and the rest of the text are compared (oracle.json
	// "library" identityHashes).
	MaskIdentity bool
	// ResultFields are an object result's fields, compared with a case's "obj:" result (oracle.json "library"
	// objectResults); ResultClass maps the class Temurin's result has to the D class name typeid gives (a template
	// instance's name ends with "!(": its arguments are compared by the fields) or "" when it isn't compiled.
	ResultFields []FieldProbe
	ResultClass  func(java string) string
}

// fieldReader is the replay's local template that reads a field of an object by its declaring class's depth in the
// D base-class chain and its D name; tupleof reaches a private field of a base class declared in another module.
const fieldReader = `    static auto ref oracleField(size_t depth, string name, T)(T o) @trusted
    {
        import std.meta : AliasSeq;
        import std.traits : BaseClassesTuple;

        alias C = AliasSeq!(T, BaseClassesTuple!T)[depth];
        auto c = cast(C) o;
        static foreach (i; 0 .. C.tupleof.length)
            static if (__traits(identifier, C.tupleof[i]) == name)
                return c.tupleof[i];
    }

`

// hasFields reports whether a case compares the object's fields after the body returns.
func (t ReplayTarget) hasFields(c Case) bool {
	if c.Result != nil && strings.HasPrefix(*c.Result, "obj:") {
		return len(c.Fields) == len(t.ResultFields)
	}
	return len(t.Fields) > 0 && len(c.Fields) == len(t.Fields) && c.Throws == ""
}

// objectResult writes the checks of a case's object result: not null, of the class Temurin's result has, and holding
// its recorded fields.
func objectResult(b *strings.Builder, indent, invoke string, target ReplayTarget, c Case,
	exception func(string) (string, error)) error {
	java := strings.TrimPrefix(*c.Result, "obj:")
	class := ""
	if target.ResultClass != nil {
		class = target.ResultClass(java)
	}
	if class == "" {
		return fmt.Errorf("an object result of %s, which isn't compiled", java)
	}
	fmt.Fprintf(b, "%s{\n%s    auto got = %s;\n", indent, indent, invoke)
	msg := stringD("oracle: the result differs from Temurin's " + java)
	fmt.Fprintf(b, "%s    assert(got !is null, %s);\n", indent, msg)
	if prefix, ok := strings.CutSuffix(class, "!("); ok {
		fmt.Fprintf(b, "%s    assert(typeid(got).name.length > %d && typeid(got).name[0 .. %d] == %s, %s);\n", indent,
			len(class), len(class), stringD(prefix+"!("), msg)
	} else {
		fmt.Fprintf(b, "%s    assert(typeid(got).name == %s, %s);\n", indent, stringD(class), msg)
	}
	if err := fieldChecks(b, indent+"    ", "got", target.ResultFields, c.Fields, exception); err != nil {
		return err
	}
	fmt.Fprintf(b, "%s}\n", indent)
	return nil
}

// fieldChecks writes, for each field of obj a case recorded, the assertion that D's field holds Temurin's value;
// each assertion names the field, so a failure says which one differs.
func fieldChecks(b *strings.Builder, indent, obj string, probes []FieldProbe, values []Value,
	exception func(string) (string, error)) error {
	for i, p := range probes {
		expr := probeExpr(p, obj)
		v := values[i]
		var cond string
		switch {
		case v == "nil": // the parent reference field holds null
			continue
		case p.Kind == "ref" && v == "null":
			cond = expr + " is null"
		case p.Kind == "ref" && v == "ref":
			cond = expr + " !is null"
		case p.Kind == "ref", v == "long":
			continue
		case p.Kind == "word":
			// a volatile field's atomic word (B46): Java's boolean or integral value as the word holds it
			n, err := strconv.ParseInt(v, 10, 64)
			switch v {
			case "true":
				n, err = 1, nil
			case "false":
				n, err = 0, nil
			}
			if err != nil {
				continue
			}
			cond = fmt.Sprintf("%s.get() == %s", expr, intD(n, true)) // long.min by name: -9223372036854775808L overflows
		case p.Kind == "length" || p.Kind == "array" && strings.HasPrefix(v, "len:"):
			n, err := strconv.Atoi(strings.TrimPrefix(v, "len:"))
			if err != nil || !strings.HasPrefix(v, "len:") {
				continue
			}
			cond = fmt.Sprintf("%s.length == %d", expr, n)
		case (p.Kind == "string" || p.Kind == "array") && v == "null":
			cond = expr + ".length == 0" // R26: a null String or array field is empty in D
		default:
			line, _, err := expectation(expr, v, p.Type, exception)
			if err != nil || !strings.HasPrefix(line, "assert(") || !strings.HasSuffix(line, ");") {
				continue
			}
			cond = strings.TrimSuffix(strings.TrimPrefix(line, "assert("), ");")
		}
		if p.Parent != nil {
			// a field of the object a reference field holds: that object first (its null-ness is the parent's own probe)
			cond = "(" + probeExpr(*p.Parent, obj) + " !is null && " + cond + ")"
		}
		msg := stringD("oracle: field " + p.Owner + "." + p.Name + " differs from Temurin's " + head(v, 60))
		// a field the compiled class doesn't declare (a pending field the compile left out) reads as void or doesn't
		// compile: it has nothing to compare
		fmt.Fprintf(b, "%sstatic if (__traits(compiles, %s) && !is(typeof(%s) == void))\n%s    assert(%s, %s);\n",
			indent, expr, expr, indent, cond, msg)
	}
	return nil
}

// Unboxing is how a box result is compared: its accessor and the primitive it returns.
type Unboxing struct {
	Accessor string
	Type     JType
}

// statement is an expression written as a statement: a minimal subclass's object made only for its constructor's
// effects is not cast to its class, a cast D rejects as having no effect.
func statement(expression string) string {
	for _, minimal := range []string{"BlackHole", MinimalSubclass} {
		if strings.HasPrefix(expression, "(cast(") && strings.Contains(expression, ") new "+minimal+"!(") &&
			strings.HasSuffix(expression, ")") {
			return expression[strings.Index(expression, ") new "+minimal+"!(")+2 : len(expression)-1]
		}
	}
	return expression
}

// TypedObjectNull, as a key of a replay's Names, makes a null Object argument typed with Names' spelling of
// java.lang.Object (the whole-library oracle's); the per-type porter's committed replays keep an untyped null.
const TypedObjectNull = "#typedObjectNull"

// MinimalSubclass is the whole-library oracle's minimal concrete subclass template (MinimalSubclassD), declared in
// the module copy the replays run in (oracle.json "library" ownMinimalSubclass).
const MinimalSubclass = "OracleMinimal"

// MinimalSubclassD declares MinimalSubclass: a subclass of an abstract class B that forwards every constructor of B
// (its default arguments included) and implements each abstract method D's introspection sees by returning its result
// type's default value, as std.typecons.BlackHole does. Declared in B's own module copy, it overrides the package and
// protected abstract methods that BlackHole, declared in std.typecons, can't reach, and never names a result type's
// own `init` member (a Java method named init). __traits(getOverloads) skips an overload set's first member when it
// isn't public (DMD and LDC alike), so an abstract method that heads such a set stays unimplemented: the factory's
// static assert then names it, and the replay that needs the object has no oracle.
const MinimalSubclassD = `
// port:oracle the whole-library oracle's minimal subclass of an abstract class
class OracleMinimal(B) : B
{
    import std.traits : Parameters, ReturnType;

    this(A...)(auto ref A args)
    {
        super(args);
    }

    static foreach (name; __traits(allMembers, B))
        static if (name != "__ctor" && name != "__dtor")
            static foreach (i, f; __traits(getOverloads, B, name, true))
                static if (__traits(isAbstractFunction, f))
                    mixin(oracleMinimalOverride!(B, name, i));
}

template oracleMinimalOverride(B, string name, size_t i)
{
    import std.traits : ReturnType;

    alias f = __traits(getOverloads, B, name, true)[i];
    enum string attributes = () {
        string s;
        static foreach (a; __traits(getFunctionAttributes, f))
            s ~= " " ~ a;
        return s;
    }();
    enum string overload = "__traits(getOverloads, B, \"" ~ name ~ "\", true)[" ~ i.stringof ~ "]";
    enum oracleMinimalOverride = "override " ~ (is(ReturnType!f == void) ? "void" : "ReturnType!(" ~ overload ~ ")")
        ~ " " ~ name ~ "(Parameters!(" ~ overload ~ ") args)" ~ attributes ~ " { "
        ~ (is(ReturnType!f == void) ? "" : "ReturnType!(" ~ overload ~ ") result; return result; ") ~ "}";
}

template oracleMinimalClass(B)
{
    static assert(!__traits(isAbstractClass, OracleMinimal!B),
        "oracle: an abstract method D's introspection can't see (an overload set whose first member isn't public)");
    alias oracleMinimalClass = OracleMinimal!B;
}
`

// construct is the expression that makes New's object from the arguments' D text: an abstract class's through
// its minimal concrete subclass, typed as the class itself (whose package and private members the subclass, declared
// in std.typecons, doesn't reach).
func (t ReplayTarget) construct(args string) string {
	if t.Abstract && t.OwnMinimal {
		return "(cast(" + t.New + ") new " + MinimalSubclass + "!(" + t.New + ")(" + args + "))"
	}
	if t.Abstract {
		return "(cast(" + t.New + ") new BlackHole!(" + t.New + ")(" + args + "))"
	}
	if t.Via != "" {
		return "(cast(" + t.New + ") new " + t.Via + "(" + args + "))"
	}
	if t.Factory != "" {
		return t.New + "." + t.Factory + "(" + args + ")" // a static factory of the class makes it
	}
	return "new " + t.New + "(" + args + ")"
}

// prologue is what a replay and a record import before their cases.
func (t ReplayTarget) prologue() string {
	if t.Abstract && t.OwnMinimal {
		// the factory's static assert names an abstract method the subclass can't implement
		return "    alias oracleMinimalChecked = oracleMinimalClass!(" + t.New + ");\n\n"
	}
	if t.Abstract {
		return "    import std.typecons : BlackHole;\n\n"
	}
	return ""
}

// NullText is, for a String result Temurin spelled with "null" on a receiver whose fields are all null, the same
// text with each "null" removed: D's string conversion of a null String or array field is empty (R26), so either is
// D's outcome.
func (t ReplayTarget) NullText(c Case, returns JType) (Value, bool) {
	if !t.NullFields || returns.Kind != Str || c.Result == nil || !strings.HasPrefix(*c.Result, "s:") {
		return "", false
	}
	const null = "6e 75 6c 6c"
	units := " " + strings.TrimPrefix(*c.Result, "s:") + " "
	if !strings.Contains(units, " "+null+" ") {
		return "", false
	}
	for strings.Contains(units, " "+null+" ") {
		units = strings.Replace(units, " "+null+" ", " ", 1)
	}
	return Value("s:" + strings.TrimSpace(units)), true
}

// NullStrings counts the cases that pass a null String or array (as a receiver constructor's or the body's argument):
// R26 makes a null D string the empty string and a null D array the empty array, so they are not replayed. npe
// reports whether Temurin threw NullPointerException for any of them, the difference the body's row then cites as R26.
func NullStrings(cases []Case, params, ctorParams []JType) (n int, npe bool) {
	for _, c := range cases {
		if nullString(c, params, ctorParams) {
			n++
			npe = npe || c.Throws == "java.lang.NullPointerException"
		}
	}
	return n, npe
}

// nullArrays counts the cases NullStrings skips that pass a null array.
func nullArrays(cases []Case, params, ctorParams []JType) int {
	n := 0
	for _, c := range cases {
		if nullSlice(c, params, ctorParams, Array) {
			n++
		}
	}
	return n
}

func nullString(c Case, params, ctorParams []JType) bool {
	return nullSlice(c, params, ctorParams, Str) || nullSlice(c, params, ctorParams, Array)
}

// nullSlice reports whether a case passes null for a parameter of a kind D spells as a slice.
func nullSlice(c Case, params, ctorParams []JType, kind Kind) bool {
	for i, v := range c.Args {
		if v == "null" && i < len(params) && params[i].Kind == kind {
			return true
		}
	}
	for i, v := range c.Ctor {
		if v == "null" && i < len(ctorParams) && ctorParams[i].Kind == kind {
			return true
		}
	}
	return false
}

// nullOf is a null of a reference type, typed by its D spelling in the replay's module (names: a nested type's
// `Locale.Category` or hoisted `ProviderService`), else its simple name (R1), so that an overload set such as
// getInstance(String, String) and getInstance(String, Provider) stays unambiguous; Object and unknown types stay null.
func nullOf(t JType, names map[string]string) string {
	if t.IsAny() {
		return "Any.init"
	}
	if names[t.Name] == "Any" {
		return "Any.init"
	}
	if d := names[t.Name]; t.Kind == Ref && t.Name == "java.lang.Object" && d != "" && names[TypedObjectNull] != "" {
		// a compiled Object (the whole-library oracle's Object_): typed, so an overload set taking both Object_ and
		// another reference (StringBuilder.insert) resolves as Java's does
		return "cast(" + d + ") null"
	}
	if t.Kind != Ref || t.Name == Unknown || t.Name == "java.lang.Object" {
		return "null"
	}
	switch d := names[t.Name]; d {
	case "Any":
		return "Any.init" // R23: Java's null Object
	case "":
	default:
		return "cast(" + d + ") null"
	}
	simple := t.Name[strings.LastIndexAny(t.Name, ".$")+1:]
	if simple == "" || !regexp.MustCompile(`^[A-Z]\w*$`).MatchString(simple) {
		return "null"
	}
	return "cast(" + simple + ") null"
}

func dArgs(in []Value, types []JType, names map[string]string, values map[string]bool) ([]string, error) {
	out := make([]string, len(in))
	for i, v := range in {
		if typeID, _, d, ok := ParseExpr(v); ok {
			out[i] = asParam(d, typeID, types[i], names)
			continue
		}
		if n, ok := ParseNew(v); ok {
			spelled := names[n.Type]
			if spelled == "" {
				return nil, fmt.Errorf("no D spelling of the sampled %s", n.Type)
			}
			args, err := dArgs(n.Args, n.Params, nil, nil)
			if err != nil {
				return nil, err
			}
			out[i] = "new " + spelled + "(" + strings.Join(args, ", ") + ")"
			if values[n.Type] {
				out[i] = spelled + "(" + strings.Join(args, ", ") + ")" // a struct is built without new
			}
			out[i] = asParam(out[i], n.Type, types[i], names)
			continue
		}
		if typeID, member, ok := valueSample(v); ok {
			spelled := names[typeID]
			if spelled == "" {
				return nil, fmt.Errorf("no D spelling of the sampled %s", typeID)
			}
			if strings.HasPrefix(v, staticPrefix) {
				member = dName(member)
			}
			out[i] = asParam(spelled+"."+member, typeID, types[i], names)
			continue
		}
		if v == "null" && types[i].Kind == Ref && values[types[i].Name] {
			return nil, fmt.Errorf("a null %s, a D value type", types[i].Name)
		}
		if _, _, ok := interfaceSample(v); ok {
			d, err := interfaceD(v, names[types[i].Name])
			if err != nil {
				return nil, err
			}
			out[i] = d
			continue
		}
		if types[i].Kind == Array {
			d, err := arrayD(v, types[i], names)
			if err != nil {
				return nil, err
			}
			out[i] = d
			continue
		}
		if v == "null" && types[i].Kind != Str {
			out[i] = nullOf(types[i], names)
			continue
		}
		d, err := DValue(v, types[i])
		if err != nil {
			return nil, err
		}
		if names[types[i].Name] == "Any" {
			d = "Any.of(" + d + ")" // R23: a sampled String passed as an Object
		}
		out[i] = d
	}
	return out, nil
}

// expect writes the assertion that a call yields a canonical value. When the one-line assertion would pass the
// 120-column limit (dfmt can't wrap `assert(threw!X(collectException(...)))` or a long `== "..."` on
// its own), the call is bound to a local first and long string literals are split with `~`, a layout dfmt wraps
// (layout.go).
func expect(b *strings.Builder, indent, invoke, r string, returns JType,
	exception func(string) (string, error)) error {
	line, bound, err := expectation(invoke, r, returns, exception)
	if err != nil {
		return err
	}
	if bound == nil || fitsLine(indent, line) {
		fmt.Fprintf(b, "%s%s\n", indent, fitted(indent, line))
		return nil
	}
	b.WriteString(indent + "{\n")
	for _, l := range bound {
		fmt.Fprintf(b, "%s    %s\n", indent, fitted(indent+"    ", l))
	}
	b.WriteString(indent + "}\n")
	return nil
}

// expectation is the one-line assertion that a call yields a canonical value, and the same assertion over a local
// the call is bound to first (nil for a void call, which has nothing to bind).
func expectation(invoke, r string, returns JType, exception func(string) (string, error)) (string, []string, error) {
	got := "auto got = " + invoke + ";"
	switch {
	case strings.HasPrefix(r, "!"):
		d, err := exception(r[1:])
		if err != nil {
			return "", nil, err
		}
		return fmt.Sprintf("assert(threw!%s(collectException(%s)));", d, invoke),
			[]string{"auto thrown = collectException(" + invoke + ");", "assert(threw!" + d + "(thrown));"},
			nil
	case returns.Kind == Void:
		return invoke + ";", nil, nil
	case returns.Kind == Array:
		line, err := arrayExpectation(invoke, r, returns)
		if err != nil {
			return "", nil, err
		}
		bound, err := arrayExpectation("got", r, returns)
		return line, []string{got, bound}, err
	case r == "null":
		return fmt.Sprintf("assert(%s is null);", invoke), []string{got, "assert(got is null);"}, nil
	case returns.Kind == Ref && strings.HasPrefix(r, "val:"):
		line, err := observedExpectation(invoke, r, returns, exception)
		return line, nil, err
	case returns.Kind == Ref:
		return "", nil, fmt.Errorf("a non-null %s result", returns)
	case returns.Floating():
		d, err := DValue(r, returns)
		if err != nil {
			return "", nil, err
		}
		if strings.HasSuffix(d, ".nan") {
			return fmt.Sprintf("assert(isNaN(%s));", invoke), []string{got, "assert(isNaN(got));"}, nil
		}
		return fmt.Sprintf("assert(isIdentical(%s, %s));", invoke, d),
			[]string{got, "assert(isIdentical(got, " + d + "));"}, nil
	case returns.Bool() && r == "true":
		return fmt.Sprintf("assert(%s);", invoke), []string{got, "assert(got);"}, nil
	case returns.Bool() && r == "false":
		return fmt.Sprintf("assert(!%s);", invoke), []string{got, "assert(!got);"}, nil
	}
	d, err := DValue(r, returns)
	if err != nil {
		return "", nil, err
	}
	return fmt.Sprintf("assert(%s == %s);", invoke, d), []string{got, "assert(got == " + d + ");"}, nil
}

// DReplay is one body's unittest: each case calls the D member and compares with the golden. exception maps a Java
// exception class to the D class to expect (and records its import); an unmapped class refuses the body.
func DReplay(element string, target ReplayTarget, params []JType, returns JType, cases []Case,
	exception func(string) (string, error)) (string, error) {
	var b strings.Builder
	attr := ""
	if target.Setup != "" {
		attr = "@system "
	}
	label := stringD("port:oracle " + element)
	fmt.Fprintf(&b, "@(%s)\n%sunittest\n{\n", strings.TrimSuffix(fitted("@(", label+")"), ")"), attr)
	needsFloat := floatingIn(returns) || target.Unbox != nil && target.Unbox.Type.Floating()
	for _, f := range append(append(append([]FieldProbe{}, target.Fields...), target.ResultFields...), target.Statics...) {
		needsFloat = needsFloat || f.Type.Floating() || f.Type.Elem != nil && f.Type.Elem.Floating()
	}
	for _, p := range params {
		// an array passed in is compared after the call (ArgEffects), element by element
		needsFloat = needsFloat || target.ArgEffects && p.Kind == Array && p.Elem != nil && p.Elem.Floating()
	}
	thrown := false
	for _, t := range target.ObserverTypes {
		needsFloat = needsFloat || t.Floating()
	}
	for _, c := range cases {
		if nullString(c, params, target.CtorParams) {
			continue
		}
		thrown = thrown || c.Throws != ""
		for _, o := range c.Observed {
			thrown = thrown || strings.HasPrefix(o, "!")
		}
		if c.Result != nil && strings.HasPrefix(*c.Result, "val:") {
			thrown = thrown || strings.Contains(*c.Result, "|!") || strings.HasPrefix(*c.Result, "val:!")
		}
	}
	if needsFloat {
		b.WriteString("    import std.math : isIdentical, isNaN;\n\n")
	}
	if thrown {
		// threw: the exact class Java threw; a body that throws nothing fails its assertion instead of crashing the
		// runner on typeid(null) (Signature.isSpi(null), which Java rejects with NullPointerException)
		b.WriteString("    import std.exception : collectException;\n\n" +
			"    static bool threw(E)(Exception e)\n    {\n        return e !is null && typeid(e) is typeid(E);\n    }\n\n")
	}
	b.WriteString(target.prologue())
	for _, c := range cases {
		if target.hasFields(c) {
			b.WriteString(fieldReader)
			break
		}
	}
	for _, c := range cases {
		if _, ok := maskedIdentity(derefOr(c.Result)); ok && target.MaskIdentity && c.Throws == "" {
			b.WriteString(identityMasker)
			break
		}
	}
	for _, c := range cases {
		if c.Prepared && target.Prep != "" {
			fmt.Fprintf(&b, "    static T oraclePrepared(T)(T receiver)\n    {\n        receiver.%s;\n        return receiver;\n    }\n\n",
				target.Prep)
			break
		}
	}
	b.WriteString(sampleImports(cases))
	if target.Sandbox {
		b.WriteString("    import flint.java.internal.oraclesandbox : OracleSandbox;\n\n" +
			"    auto sandbox = OracleSandbox.enter(); // the files the cases create go in a private directory\n" +
			"    scope (exit)\n        sandbox.leave();\n")
	}
	b.WriteString(target.Setup)
	if n := r14Twinned(cases, params, target.CtorParams); n > 0 {
		fmt.Fprintf(&b, "    // R14: %d recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.\n", n)
	}
	if n := emptyAsNull(cases, params, target.CtorParams); n > 0 {
		fmt.Fprintf(&b, "    // R26: %d recorded case(s) with an empty array, where Java tells it from null, are not replayed.\n", n)
	}
	if n, _ := NullStrings(cases, params, target.CtorParams); n > 0 {
		if nullArrays(cases, params, target.CtorParams) == 0 {
			fmt.Fprintf(&b, "    // R26: %d recorded case(s) with a null String argument are not replayed (a null D string is \"\").\n", n)
		} else {
			fmt.Fprintf(&b, "    // R26: %d recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).\n", n)
		}
	}
	gated, versions := map[string]*strings.Builder{}, []string(nil)
	// a case whose arrays passed in or statics are compared opens a block for their locals and settings; its
	// assertions and the block's end are written when the case is (pending, at the next case or the loop's end)
	var pending string
	var pendingW *strings.Builder
	flush := func() {
		if pendingW != nil {
			pendingW.WriteString(pending)
			pending, pendingW = "", nil
		}
	}
	for _, c := range cases {
		flush()
		if nullString(c, params, target.CtorParams) || r26Empty(c, cases, params, target.CtorParams) ||
			r14Replayed(c, cases, params, target.CtorParams) {
			continue
		}
		// a case that builds a sample needing native code (oracle.json "natives") goes in that version's block
		w := &b
		if version := nativeVersion(c); version != "" {
			if gated[version] == nil {
				gated[version] = &strings.Builder{}
				versions = append(versions, version)
			}
			w = gated[version]
		}
		args, err := dArgs(c.Args, params, target.Names, target.Values)
		if err != nil {
			return "", err
		}
		if open, close, bound, ok := caseState(c, params, args, target, exception); ok {
			w.WriteString(open)
			args, pending, pendingW = bound, close, w
		}
		var invoke, receiver string
		switch {
		case target.New != "" && target.Call == "": // a constructor body
			invoke = target.construct(strings.Join(args, ", "))
		case target.New != "":
			cargs, err := dArgs(c.Ctor, target.CtorParams, target.Names, target.Values)
			if err != nil {
				return "", err
			}
			receiver = target.construct(strings.Join(cargs, ", "))
			if c.Prepared && target.Prep != "" {
				receiver = "oraclePrepared(" + receiver + ")" // the receiver advanced by its Prep method first
			}
			invoke = receiver + "." + target.Call + "(" + strings.Join(args, ", ") + ")"
		default:
			invoke = target.Call + "(" + strings.Join(args, ", ") + ")"
		}
		if alt, ok := target.NullText(c, returns); ok {
			// R26 on the object made without a constructor: Java's string conversion spells its null String or
			// array fields "null", D's are empty
			want, _ := DValue(*c.Result, returns)
			other, _ := DValue(alt, returns)
			fmt.Fprintf(w, "    {\n        %s\n        %s\n    }\n", fitted("        ", "auto got = "+invoke+";"),
				fitted("        ", "assert(got == "+want+" || got == "+other+"); // R26: a null field is empty in D"))
			continue
		}
		if c.Result != nil && *c.Result == SelfResult {
			// the body returns its own object (a fluent setter): compared by identity with the receiver
			if err := expectSelf(w, target, receiver, args); err != nil {
				return "", err
			}
			continue
		}
		// a box result Temurin recorded by its value is compared through its accessor (oracle.json "library" boxes)
		caseReturns, unbox := returns, func(call string) string { return call }
		if target.Unbox != nil && returns.Kind == Ref && c.Throws == "" && c.Result != nil && *c.Result != "null" &&
			!strings.HasPrefix(*c.Result, "val:") {
			caseReturns = target.Unbox.Type
			unbox = func(call string) string { return "(" + call + ")." + target.Unbox.Accessor + "()" }
			invoke = unbox(invoke)
			if caseReturns.Kind == Str && !strings.HasPrefix(*c.Result, "s:") {
				// Temurin records a java.lang.Number by its toString text: the String D's accessor returns
				units := []uint16{}
				for _, r := range *c.Result {
					units = append(units, utf16.Encode([]rune{r})...)
				}
				text := StringValue(units)
				c.Result = &text
			}
		}
		if target.MaskIdentity && caseReturns.Kind == Str && c.Throws == "" {
			if masked, ok := maskedIdentity(derefOr(c.Result)); ok {
				// every spelling of the call is masked: the one-line assertion and the receiver-bound one
				c.Result, invoke = &masked, "oracleMaskIdentity("+invoke+")"
				unboxed := unbox
				unbox = func(call string) string { return "oracleMaskIdentity(" + unboxed(call) + ")" }
			}
		}
		if elems, ok := ParseArray(derefOr(c.Result)); ok && target.LongArrays > 0 && returns.Kind == Array &&
			len(elems) > target.LongArrays && c.Throws == "" {
			if line, ok := digestExpectation(invoke, elems, returns); ok {
				fmt.Fprintf(w, "    %s\n", line)
				continue
			}
		}
		if c.Result != nil && strings.HasPrefix(*c.Result, "obj:") {
			// an object result, by its class and fields (oracle.json "library" objectResults)
			if err := objectResult(w, "    ", invoke, target, c, exception); err != nil {
				return "", err
			}
			continue
		}
		if target.hasFields(c) && receiver != "" && c.Result != nil && *c.Result != SelfResult {
			// the object's fields after the body returns (oracle.json "library" effects)
			fmt.Fprintf(w, "    {\n        auto receiver = %s;\n", receiver)
			if err := expect(w, "        ", unbox("receiver."+target.Call+"("+strings.Join(args, ", ")+")"),
				*c.Result, caseReturns, exception); err != nil {
				return "", err
			}
			if err := fieldChecks(w, "        ", "receiver", target.Fields, c.Fields, exception); err != nil {
				return "", err
			}
			w.WriteString("    }\n")
			continue
		}
		if target.Spread && caseReturns == returns {
			cargs, err := dArgs(c.Ctor, target.CtorParams, target.Names, target.Values)
			if err != nil {
				return "", err
			}
			done, err := spreadCase(w, c, args, cargs, target, returns, invoke, exception)
			if err != nil {
				return "", err
			}
			if done {
				continue
			}
		}
		if target.New != "" && target.Call == "" && c.Throws == "" {
			if len(c.Observed) != len(target.Observers) {
				return "", fmt.Errorf("observations do not match the observers")
			}
			if len(c.Observed) == 0 && !target.hasFields(c) {
				fmt.Fprintf(w, "    %s\n", fitted("    ", statement(invoke)+";"))
				continue
			}
			fmt.Fprintf(w, "    {\n        %s\n", fitted("        ", "auto made = "+invoke+";"))
			for i, o := range c.Observed {
				if err := expect(w, "        ", "made."+target.Observers[i]+"()", o, target.ObserverTypes[i],
					exception); err != nil {
					return "", err
				}
			}
			if target.hasFields(c) {
				if err := fieldChecks(w, "        ", "made", target.Fields, c.Fields, exception); err != nil {
					return "", err
				}
			}
			w.WriteString("    }\n")
			continue
		}
		if c.Throws != "" && c.ThrowsMessage != "" && c.ThrowsMessage != "long" && target.MessageRuntime != "" {
			// the sole action is throwing: its class and message are the whole behaviour (oracle.json "library"
			// soleThrows)
			d, err := exception(c.Throws)
			if err != nil {
				return "", err
			}
			message := fmt.Sprintf("imported!%q.javaGetMessage(thrown)", target.MessageRuntime+".throwables")
			cond := message + ".length == 0" // R26: Java's null message is D's empty one
			if c.ThrowsMessage != "null" {
				want, err := DValue(c.ThrowsMessage, TString)
				if err != nil {
					return "", err
				}
				cond = message + " == " + want
			}
			// the failure carries D's message: a compiler stub's ("compiler: ...") is then told from a real difference
			fmt.Fprintf(w, "    {\n        %s\n        assert(threw!%s(thrown));\n        assert(%s,\n            %s ~ %s);\n    }\n",
				fitted("        ", "auto thrown = collectException("+invoke+");"), d, cond,
				stringD("oracle: the message differs from Temurin's: "), message)
			continue
		}
		r := ""
		switch {
		case c.Throws != "":
			r = "!" + c.Throws
		case c.Result == nil:
			return "", fmt.Errorf("a case with neither result nor exception")
		default:
			r = *c.Result
		}
		line, _, err := expectation(invoke, r, caseReturns, exception)
		if err != nil {
			return "", err
		}
		// a receiver made outside the assertion must not throw: only a case that returns hoists it
		if receiver == "" || fitsLine("    ", line) || strings.HasPrefix(r, "!") {
			if err := expect(w, "    ", invoke, r, caseReturns, exception); err != nil {
				return "", err
			}
			continue
		}
		// a call on a receiver made per case: the receiver first, then the call on it, each laid out to fit
		fmt.Fprintf(w, "    {\n        %s\n", fitted("        ", "auto receiver = "+receiver+";"))
		call := unbox("receiver." + target.Call + "(" + strings.Join(args, ", ") + ")")
		if err := expect(w, "        ", call, r, caseReturns, exception); err != nil {
			return "", err
		}
		w.WriteString("    }\n")
	}
	flush()
	for _, version := range versions {
		fmt.Fprintf(&b, "    // these cases build a real object that needs native code (oracle.json \"natives\"): without %s\n"+
			"    // they are skipped, as the hand tests that need it are\n    version (%s)\n    {\n", version, version)
		for _, line := range strings.SplitAfter(gated[version].String(), "\n") {
			if strings.TrimSpace(line) != "" {
				b.WriteString("    ")
			}
			b.WriteString(line)
		}
		b.WriteString("    }\n")
	}
	b.WriteString("}")
	return b.String(), nil
}

// SelfResult is a recorded result that is the body's own object (oracle.json "receivers" selfResult).
const SelfResult Value = "self"

// expectSelf writes the assertion that a call returns its receiver: the receiver made per case, or the object made
// without a constructor.
func expectSelf(b *strings.Builder, target ReplayTarget, receiver string, args []string) error {
	call := target.Call + "(" + strings.Join(args, ", ") + ")"
	switch {
	case receiver != "":
		fmt.Fprintf(b, "    {\n        %s\n", fitted("        ", "auto receiver = "+receiver+";"))
		fmt.Fprintf(b, "        %s\n    }\n", fitted("        ", "assert(receiver."+call+" is receiver);"))
	case strings.HasPrefix(target.Call, "self."):
		fmt.Fprintf(b, "    %s\n", fitted("    ", "assert("+call+" is self);"))
	default:
		return fmt.Errorf("a body without a receiver returns its own object")
	}
	return nil
}

// spreadCase writes a case as a block whose arguments and expected values are locals, when its compact form
// doesn't fit one line; it reports whether it wrote the case.
func spreadCase(b *strings.Builder, c Case, args, cargs []string, target ReplayTarget, returns JType, invoke string,
	exception func(string) (string, error)) (bool, error) {
	ctorBody := target.New != "" && target.Call == ""
	const in = "        "
	fits := true
	switch {
	case ctorBody && c.Throws == "":
		fits = fitsLine(in, "auto made = "+invoke+";")
		for i, o := range c.Observed {
			if i < len(target.Observers) {
				line, _, err := expectation("made."+target.Observers[i]+"()", o, target.ObserverTypes[i], exception)
				fits = fits && err == nil && fitsLine(in, line)
			}
		}
	case c.Throws != "":
		line, _, err := expectation(invoke, "!"+c.Throws, returns, exception)
		fits = err == nil && fitsLine("    ", line)
	case c.Result != nil:
		line, _, err := expectation(invoke, *c.Result, returns, exception)
		fits = err == nil && fitsLine("    ", line)
	}
	if fits {
		return false, nil // the compact form
	}
	var lines []string
	local := func(name, value string) string {
		if strings.HasPrefix(value, `"`) && strings.HasSuffix(value, `"`) && len(value) > spreadWidth {
			pieces := splitLiteral(value, spreadWidth)
			lines = append(lines, "string "+name+" = "+pieces[0]+";")
			for _, p := range pieces[1:] {
				lines = append(lines, name+" ~= "+p+";")
			}
			return name
		}
		lines = append(lines, "auto "+name+" = "+value+";")
		return name
	}
	cnames := make([]string, len(cargs))
	for i, a := range cargs {
		cnames[i] = local(fmt.Sprintf("c%d", i+1), a)
	}
	anames := make([]string, len(args))
	for i, a := range args {
		anames[i] = local(fmt.Sprintf("a%d", i+1), a)
	}
	// want is the expected value through a local when it is a long string
	want := func(r string, t JType, got, name string) (string, error) {
		if !strings.HasPrefix(r, "!") && r != "null" && t.Kind == Str {
			d, err := DValue(r, t)
			if err != nil {
				return "", err
			}
			if len(d) > spreadWidth {
				return "assert(" + got + " == " + local(name, d) + ");", nil
			}
		}
		line, _, err := expectation(got, r, t, exception)
		return line, err
	}
	switch {
	case ctorBody && c.Throws == "":
		lines = append(lines, "auto made = "+target.construct(strings.Join(anames, ", "))+";")
		for i, o := range c.Observed {
			if i >= len(target.Observers) {
				return false, fmt.Errorf("observations do not match the observers")
			}
			lines = append(lines, "auto got"+fmt.Sprint(i+1)+" = made."+target.Observers[i]+"();")
			line, err := want(o, target.ObserverTypes[i], fmt.Sprintf("got%d", i+1), fmt.Sprintf("want%d", i+1))
			if err != nil {
				return false, err
			}
			lines = append(lines, line)
		}
	default:
		call := target.Call + "(" + strings.Join(anames, ", ") + ")"
		switch {
		case ctorBody:
			call = target.construct(strings.Join(anames, ", "))
		case target.New != "" && c.Throws != "":
			call = target.construct(strings.Join(cnames, ", ")) + "." + call
		case target.New != "":
			lines = append(lines, "auto receiver = "+target.construct(strings.Join(cnames, ", "))+";")
			call = "receiver." + call
		}
		switch {
		case c.Throws != "":
			d, err := exception(c.Throws)
			if err != nil {
				return false, err
			}
			lines = append(lines, "auto thrown = collectException("+call+");",
				"assert(threw!"+d+"(thrown));")
		case c.Result == nil:
			return false, fmt.Errorf("a case with neither result nor exception")
		case returns.Kind == Void:
			lines = append(lines, statement(call)+";")
		default:
			lines = append(lines, "auto got = "+call+";")
			line, err := want(*c.Result, returns, "got", "want")
			if err != nil {
				return false, err
			}
			lines = append(lines, line)
		}
	}
	b.WriteString("    {\n")
	for _, l := range lines {
		b.WriteString(in + SplitLongStrings(l, spreadWidth) + "\n")
	}
	b.WriteString("    }\n")
	return true, nil
}

// spreadWidth is the longest string literal piece of a spread case, quotes included.
const spreadWidth = 40

func poolKey(t JType) string {
	if t.Kind == Str {
		return "String"
	}
	return t.Name
}

func merge(pool, extra []Value) []Value {
	seen := map[Value]bool{}
	for _, v := range pool {
		seen[v] = true
	}
	for _, v := range extra {
		if !seen[v] {
			seen[v] = true
			pool = append(pool, v)
		}
	}
	return pool
}

// Literals are a Java body's own constants as samples, so the cases reach its branches (`case 1024:`, `x == '-'`):
// each integral literal with its neighbours, as int and long; each char and String literal.
func Literals(ast *Node) map[string][]Value {
	out := map[string][]Value{}
	if ast == nil {
		return out
	}
	add := func(kind string, v Value) {
		for _, x := range out[kind] {
			if x == v {
				return
			}
		}
		out[kind] = append(out[kind], v)
	}
	ast.Walk(func(n *Node) bool {
		switch n.K {
		case "decimal_integer_literal", "hex_integer_literal", "octal_integer_literal", "binary_integer_literal":
			v, long, err := integral(n.Text())
			if err != nil {
				return true
			}
			for _, x := range []int64{v - 1, v, v + 1} {
				if !long && x >= math.MinInt32 && x <= math.MaxInt32 {
					add("int", strconv.FormatInt(x, 10))
					if x >= -32768 && x <= 32767 {
						add("short", strconv.FormatInt(x, 10))
					}
					if x >= -128 && x <= 127 {
						add("byte", strconv.FormatInt(x, 10))
					}
				}
				add("long", strconv.FormatInt(x, 10))
			}
		case "character_literal":
			if u, err := charValue(n.Text()); err == nil {
				add("char", strconv.Itoa(int(u)))
			}
		case "string_literal":
			text := n.Text()
			if !strings.HasPrefix(text, `"""`) && len(text) <= 42 {
				if units, err := javaString(text[1 : len(text)-1]); err == nil {
					add("String", StringValue(units))
				}
			}
		}
		return true
	})
	return out
}

// Sandboxed is why a body's oracle runs in a fresh private directory per body ("" when it needn't): it constructs a
// file stream or calls a File operation that changes the file system, so the names it samples ("abc", "a-b") are
// files. Temurin records it in a fresh working directory of its own, and its replay enters
// flint.java.internal.oraclesandbox's directory, removed afterwards: neither leaves a file where it runs.
func Sandboxed(ast *Node) string {
	why := ""
	if ast == nil {
		return why
	}
	ast.Walk(func(n *Node) bool {
		switch {
		case why != "":
		case n.K == "object_creation_expression":
			if t := n.Field("type"); t != nil && tables.FileStream(lastDotted(t.Text())) {
				why = "it opens a file (new " + lastDotted(t.Text()) + ")"
			}
		case n.K == "method_invocation" && tables.FileOperation(n.Field("name").Text()):
			why = "it changes the file system (" + n.Field("name").Text() + ")"
		}
		return why == ""
	})
	return why
}

func lastDotted(s string) string {
	if i := strings.LastIndexByte(s, '.'); i >= 0 {
		return s[i+1:]
	}
	return s
}

// Blocking is why the oracle never calls a body on Temurin ("" when it may): the body makes a call that blocks or
// crashes the JVM when the oracle's sampled object makes it (a deterministic list). LockSupport.park, parkNanos and
// parkUntil wait for a permit nobody gives; LockSupport.setBlocker writes through Unsafe at a field offset of a
// Thread the oracle may have made without a constructor; Object.wait waits for a notify nobody sends. Such bodies
// are verified by their unittests instead.
func Blocking(ast *Node) string {
	why := ""
	if ast == nil {
		return why
	}
	ast.Walk(func(n *Node) bool {
		if why != "" || n.K != "method_invocation" {
			return why == ""
		}
		name, object := n.Field("name").Text(), n.Field("object")
		receiver := ""
		if object != nil {
			receiver = dotted(object)
		}
		args := 0
		if a := n.Field("arguments"); a != nil {
			args = len(a.Kids())
		}
		for _, b := range tables.BlockingRows() {
			if b.Matches(name, receiver, args) {
				why = strings.ReplaceAll(b.Why, "{call}", strings.TrimPrefix(receiver+"."+name, "."))
				break
			}
		}
		return why == ""
	})
	return why
}

func derefOr(v *Value) Value {
	if v == nil {
		return ""
	}
	return *v
}

// digestExpectation is the assertion that a long array result of a primitive type has Temurin's length and elements:
// a 64-bit FNV-style digest of each element's value (a float's or double's bits, NaN canonical as Java's), computed
// here from the recorded values and in D from the result.
func digestExpectation(invoke string, elems []Value, returns JType) (string, bool) {
	if returns.Elem != nil && returns.Elem.Kind == Ref {
		// an array of references compares only when every element is null: by its length and a loop
		for _, e := range elems {
			if e != "null" {
				return "", false
			}
		}
		return fmt.Sprintf("{ auto elements = %s; assert(elements.length == %d); foreach (e; elements) "+
			"assert(e is null); }", invoke, len(elems)), true
	}
	if returns.Elem == nil || returns.Elem.Kind != Prim {
		return "", false
	}
	const offset, prime = uint64(14695981039346656037), uint64(1099511628211)
	h := offset
	for _, e := range elems {
		var v int64
		var err error
		switch {
		case e == "true":
			v = 1
		case e == "false":
			v = 0
		case strings.HasPrefix(e, "f:"), strings.HasPrefix(e, "d:"):
			v, err = strconv.ParseInt(e[2:], 10, 64)
		default:
			v, err = strconv.ParseInt(e, 10, 64)
		}
		if err != nil {
			return "", false
		}
		h = (h ^ uint64(v)) * prime
	}
	value := "cast(long) e"
	switch returns.Elem.Name {
	case "float":
		value = "(e != e ? 2_143_289_344L : cast(long) *cast(int*) &e)"
	case "double":
		value = "(e != e ? 9_221_120_237_041_090_560L : *cast(long*) &e)"
	}
	step := fmt.Sprintf("digest = (digest ^ cast(ulong) %s) * %dUL;", value, prime)
	if returns.Elem.Floating() {
		step = "() @trusted { " + step + " }();" // a float's bits
	}
	return fmt.Sprintf("{ auto elements = %s; assert(elements.length == %d); ulong digest = %dUL; "+
		"foreach (e; elements) %s assert(digest == %dUL); }", invoke, len(elems), offset, step, h), true
}

// identityMasker is the replay's local function that replaces the hex digits of each identity hash in a text with
// '#': a run of 1 to 8 lowercase hex digits after an '@' that follows a qualified class name (Object.toString's
// getClass().getName()), ending the text or followed by a character that continues neither a number, a name nor a
// dotted name (maskIdentity is the same rule in Go).
const identityMasker = `    static string oracleMaskIdentity(string text)
    {
        static bool hex(char c) => c >= '0' && c <= '9' || c >= 'a' && c <= 'f';
        static bool name(char c) => c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9'
            || c == '_' || c == '$';
        // a qualified class name ends the text: name characters and dots, with a dot, ending in a name character
        static bool qualified(string before)
        {
            size_t k = before.length;
            bool dot;
            while (k > 0 && (name(before[k - 1]) || before[k - 1] == '.'))
            {
                dot = dot || before[k - 1] == '.';
                k--;
            }
            return dot && before.length > 0 && name(before[$ - 1]);
        }
        string out_;
        size_t i;
        while (i < text.length)
        {
            if (text[i] == '@' && qualified(text[0 .. i]))
            {
                size_t j = i + 1;
                while (j < text.length && j - i <= 8 && hex(text[j]))
                    j++;
                if (j > i + 1 && (j == text.length || !hex(text[j]) && !name(text[j]) && text[j] != '.'))
                {
                    out_ ~= "@#";
                    i = j;
                    continue;
                }
            }
            out_ ~= text[i];
            i++;
        }
        return out_;
    }

`

// maskIdentity is identityMasker's rule over UTF-16 units; ok reports whether some identity hash was masked.
func maskIdentity(units []uint16) ([]uint16, bool) {
	hex := func(c uint16) bool { return c >= '0' && c <= '9' || c >= 'a' && c <= 'f' }
	name := func(c uint16) bool {
		return c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '_' || c == '$'
	}
	var out []uint16
	masked := false
	qualified := func(before []uint16) bool {
		k, dot := len(before), false
		for k > 0 && (name(before[k-1]) || before[k-1] == '.') {
			dot = dot || before[k-1] == '.'
			k--
		}
		return dot && len(before) > 0 && name(before[len(before)-1])
	}
	for i := 0; i < len(units); {
		if units[i] == '@' && qualified(units[:i]) {
			j := i + 1
			for j < len(units) && j-i <= 8 && hex(units[j]) {
				j++
			}
			if j > i+1 && (j == len(units) || !hex(units[j]) && !name(units[j]) && units[j] != '.') {
				out, i, masked = append(out, '@', '#'), j, true
				continue
			}
		}
		out = append(out, units[i])
		i++
	}
	return out, masked
}

// maskedIdentity is a String result's canonical value with its identity hashes masked, when it has any.
func maskedIdentity(v Value) (Value, bool) {
	if !strings.HasPrefix(v, "s:") {
		return "", false
	}
	var units []uint16
	for _, f := range strings.Fields(v[2:]) {
		u, err := strconv.ParseUint(f, 16, 16)
		if err != nil {
			return "", false
		}
		units = append(units, uint16(u))
	}
	out, ok := maskIdentity(units)
	if !ok {
		return "", false
	}
	return StringValue(out), true
}

// caseState is, for a case whose arrays passed in or static fields are compared (ReplayTarget.ArgEffects, Statics),
// the block that opens it (each compared array bound to a local, each static set to Temurin's value before the call),
// the assertions and the block's end that close it, and the arguments with the locals in place. ok is false when the
// case compares neither.
func caseState(c Case, params []JType, args []string, target ReplayTarget,
	exception func(string) (string, error)) (open, close string, bound []string, ok bool) {
	if c.Throws != "" || c.Result == nil {
		return "", "", nil, false
	}
	var o, cl strings.Builder
	bound = append([]string{}, args...)
	for i, line := range argChecks(c, params, target) {
		local := fmt.Sprintf("oracleArg%d", i)
		if line == "" {
			continue
		}
		fmt.Fprintf(&o, "        auto %s = %s;\n", local, args[i])
		bound[i] = local
		fmt.Fprintf(&cl, "        %s\n", line)
		ok = true
	}
	if sets, settable := staticSets(c, target); settable {
		o.WriteString(sets)
		if err := fieldChecks(&cl, "        ", "", target.Statics, c.Statics, exception); err == nil {
			ok = true
		}
	}
	if !ok {
		return "", "", nil, false
	}
	return "    {\n" + o.String(), cl.String() + "    }\n", bound, true
}

// argChecks are, per argument, the assertion that the array passed in holds Temurin's contents after the call
// (comparing the local oracleArg<i>), or "" for an argument that isn't compared.
func argChecks(c Case, params []JType, target ReplayTarget) []string {
	out := make([]string, len(c.Args))
	if !target.ArgEffects || len(c.ArgsAfter) != len(c.Args) {
		return out
	}
	for i, v := range c.ArgsAfter {
		if v == "-" || i >= len(params) || params[i].Kind != Array || c.Args[i] == "null" {
			continue
		}
		local := fmt.Sprintf("oracleArg%d", i)
		elems, okArray := ParseArray(v)
		if !okArray {
			continue
		}
		if target.LongArrays > 0 && len(elems) > target.LongArrays {
			if line, ok := digestExpectation(local, elems, params[i]); ok {
				out[i] = line
			}
			continue
		}
		if line, err := arrayExpectation(local, v, params[i]); err == nil {
			out[i] = line
		}
	}
	return out
}

// staticSets are the statements that set each static the body writes to Temurin's value before the call; settable is
// false when one of them can't be set (a reference, a long array or text), and the case compares no static.
func staticSets(c Case, target ReplayTarget) (string, bool) {
	if len(target.Statics) == 0 || len(c.StaticsBefore) != len(target.Statics) || len(c.Statics) != len(target.Statics) {
		return "", false
	}
	var b strings.Builder
	for i, p := range target.Statics {
		v, expr := c.StaticsBefore[i], probeExpr(p, "")
		var value string
		switch {
		case v == "long" || strings.HasPrefix(v, "len:") || p.Kind == "ref" || p.Kind == "length":
			return "", false
		case p.Kind == "word":
			n, err := strconv.ParseInt(v, 10, 64)
			switch v {
			case "true":
				n, err = 1, nil
			case "false":
				n, err = 0, nil
			}
			if err != nil {
				return "", false
			}
			fmt.Fprintf(&b, "        static if (__traits(compiles, %s.set(0)))\n            %s.set(%s);\n", expr, expr,
				intD(n, true))
			continue
		case v == "null":
			value = "null"
		case p.Kind == "array":
			d, err := arrayD(v, p.Type, nil)
			if err != nil {
				return "", false
			}
			value = d
		default:
			d, err := DValue(v, p.Type)
			if err != nil {
				return "", false
			}
			value = "cast(typeof(" + expr + ")) (" + d + ")"
		}
		fmt.Fprintf(&b, "        static if (__traits(compiles, %s = %s))\n            %s = %s;\n", expr, expr, expr, value)
	}
	return b.String(), true
}

// Evidence is how strong a verified body's verdict is, from the cases its replay compares: "result" (a returned value
// was compared), "effects" (the object's fields, a constructed object's state, the arrays passed in or the statics
// written were compared), "construction" (a constructor body whose object's state nothing compared) or "exception"
// (only what each case threw, or that it threw nothing). why names the cause of a weak verdict (oracle.json
// "library" evidenceBuckets).
func Evidence(target ReplayTarget, params []JType, returns JType, cases []Case) (kind, why string) {
	ctor := target.New != "" && target.Call == ""
	var result, effects, quiet, messages bool
	for _, c := range cases {
		messages = messages || c.Throws != "" && c.ThrowsMessage != "" && c.ThrowsMessage != "long" &&
			target.MessageRuntime != ""
		if nullString(c, params, target.CtorParams) || r26Empty(c, cases, params, target.CtorParams) ||
			r14Replayed(c, cases, params, target.CtorParams) || c.Throws != "" {
			continue
		}
		quiet = true
		if !ctor && returns.Kind != Void && c.Result != nil {
			result = true
		}
		if len(c.Observed) > 0 || target.hasFields(c) && someCompared(fieldsOf(target, c), c.Fields) {
			effects = true
		}
		for _, line := range argChecks(c, params, target) {
			effects = effects || line != ""
		}
		if _, settable := staticSets(c, target); settable && someCompared(target.Statics, c.Statics) {
			effects = true
		}
	}
	switch {
	case result:
		return "result", ""
	case effects:
		return "effects", ""
	case !quiet && messages:
		// the body's sole action is throwing, and its class and message were compared: its whole behaviour
		return "contract", ""
	case !quiet:
		return "exception", "every replayed case throws: only the exception is compared"
	case ctor:
		return "construction", "a constructor whose object has no state the oracle reads"
	case target.Setup != "":
		return "exception", "a void body on an object made without a constructor: its fields aren't compared (R26)"
	case target.New != "":
		return "exception", "a void body whose object has no field the oracle reads"
	}
	return "exception", "a static void body that writes no static field or array argument the oracle reads"
}

// fieldsOf are the probes a case's Fields answer: an object result's, or the object's.
func fieldsOf(target ReplayTarget, c Case) []FieldProbe {
	if c.Result != nil && strings.HasPrefix(*c.Result, "obj:") {
		return target.ResultFields
	}
	return target.Fields
}

// someCompared reports whether fieldChecks compares at least one of the values.
func someCompared(probes []FieldProbe, values []Value) bool {
	for i, p := range probes {
		if i >= len(values) {
			break
		}
		v := values[i]
		if v == "long" || v == "!" || v == "nil" || p.Kind == "ref" && v != "null" && v != "ref" {
			continue
		}
		return true
	}
	return false
}

// asParam is an object sample's D expression typed as its parameter when it builds a subtype of it (a StringBuffer for
// a CharSequence): an overload set that takes both (insert(int, CharSequence), insert(int, StringBuffer)) then
// resolves as Java's call does.
func asParam(expr, built string, param JType, names map[string]string) string {
	if param.Kind != Ref || rawName(param.Name) == built || names[param.Name] == "" || names[param.Name] == "Any" ||
		names[TypedObjectNull] == "" { // the whole-library oracle's: the porter's committed replays stay as they are
		return expr
	}
	return "cast(" + names[param.Name] + ") " + expr
}

// exprPrefix marks an object sample built from its parts: its type, its Java expression (the driver's reflective
// helpers newObj, newInner, callStatic, getStatic) and its D expression, as the whole-library oracle builds it
// recursively (oracle.json "library" objectDepth).
const exprPrefix = "expr:"

// ExprValue is an object sample's canonical form: `expr:<type id>#<Java>#<D>` (neither expression holds a '#').
func ExprValue(typeID, java, d string) Value {
	if strings.Contains(java, "#") || strings.Contains(d, "#") {
		return ""
	}
	return exprPrefix + typeID + "#" + java + "#" + d
}

// ParseExpr reads an object sample built from its parts.
func ParseExpr(v Value) (typeID, java, d string, ok bool) {
	rest, ok := strings.CutPrefix(v, exprPrefix)
	if !ok {
		return "", "", "", false
	}
	parts := strings.SplitN(rest, "#", 3)
	if len(parts) != 3 {
		return "", "", "", false
	}
	return parts[0], parts[1], parts[2], true
}

// DArg is one argument's D text, as a replay spells it (no reference spelling: primitives, Strings, arrays of them
// and object samples built from their parts).
func DArg(v Value, t JType) (string, error) {
	out, err := dArgs([]Value{v}, []JType{t}, nil, nil)
	if err != nil {
		return "", err
	}
	return out[0], nil
}

// JavaArg is one argument's Java text inside an object sample's expression: an object sample's own expression, or
// JavaValue's text.
func JavaArg(v Value, t JType) string {
	if _, java, _, ok := ParseExpr(v); ok {
		return java
	}
	if v == "null" {
		return "(" + javaTypeName(t) + ") null"
	}
	return JavaValue(v, t)
}
