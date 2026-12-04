// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"sort"
	"strings"
)

// The declaration passes of B3 (compiler-ir.md 2.1, L2-L6: select, place, types, members, constants) read the corpus,
// the world and the rule tables (api/compiler), plus what the porter alone knows about the batch: each Java type's
// mapping row (or its R1 prediction), its port plan, the D facts of hand-written bases, the port:hand blocks, and the
// source facts flint.jtree/1 does not carry yet (annotations, Javadoc, @Nullable). DeclInputs is that interface: the
// porter serves it from its Universe (internal/porter/irdecls.go), and a golden case from its inputs.json.

// DeclInputs are the declaration passes' inputs beyond the corpus and the tables.
type DeclInputs interface {
	// Type is a Java type by canonical ID: its row, its plan and the manifest's facts; nil when no pin has it.
	Type(java string) *TypeInfo
	// Source is a declaration's source facts by element ID (nil: no annotations and no Javadoc).
	Source(element string) *SourceInfo
	// Hand is a type's port:hand block (nil: none).
	Hand(java string) *HandInfo
	// Facts are the D facts of a type's bases, as the pre-IR emitter's describe rounds give them (nil: none known).
	Facts(java string) *BaseFacts
	// Overrides reports whether a Java superclass declares the same non-private instance method (javac's
	// overrides, until jtree records them).
	Overrides(java, sig string) bool
	// ThrowableChain answers, for a Throwable whose D base facts are unknown, whether its D base chain declares a
	// method Java inherits (R8, P3): declared, and whether the chain stays within the pinned types (known).
	ThrowableChain(java, sig string) (declared, known bool)
	// Emit reports whether the inputs are an emit batch's (overload aliases and R13's inherited member types
	// apply only there).
	Emit() bool
}

// TypeInfo is what the declaration passes know of one Java type.
type TypeInfo struct {
	D         string `json:"d,omitempty"`         // its row's D symbol: mapped, or predicted (R1) for a batch type
	Predicted bool   `json:"predicted,omitempty"` // the row is R1's prediction
	Excluded  string `json:"excluded,omitempty"`  // an excluded row's category
	// NoSlot is why the type's DUB package can't import flint:conc's ProcessSlot, which B45's lazy statics are
	// stored in ("" when it can, or isn't known).
	NoSlot    string `json:"noSlot,omitempty"`
	Kind      string `json:"kind,omitempty"`      // its plan kind ("" without a plan)
	Templated bool   `json:"templated,omitempty"` // its plan's storage is templated (not erased)
	JDK       bool   `json:"jdk,omitempty"`       // ported from the JDK (jdk-port.md rule 1 places it in a leaf)
	// Params are the manifest's type parameters: name and first bound (a canonical type ID, "" for none).
	Params []TypeParamInfo `json:"params,omitempty"`
	// Arity is the D template's parameter count [fewest, most] (most -1: variadic; 0: not a template), when known.
	Arity     []int  `json:"arity,omitempty"`
	Throwable bool   `json:"throwable,omitempty"` // its Java superclass chain reaches Throwable (R8)
	Parent    string `json:"parent,omitempty"`    // its Java superclass's ID (the manifest's)
	// DefaultMethods: an interface whose manifest declares default methods (R3, when no D facts decide).
	DefaultMethods bool `json:"defaultMethods,omitempty"`
	// Value: its D counterpart is a struct or an enum, which is never null (a plan value kind, a D declaration).
	Value bool `json:"value,omitempty"`
	// Plan is its port plan entry, for a type the batch declares (nil: none).
	Plan *PlanInfo `json:"plan,omitempty"`
}

// TypeParamInfo is one Java type parameter.
type TypeParamInfo struct {
	Name  string `json:"name"`
	Bound string `json:"bound,omitempty"`
}

// PlanInfo is a type's port plan entry (api/port-plan, flint.port-plan/2) as the declaration passes read it.
type PlanInfo struct {
	Kind    string `json:"kind,omitempty"`
	Storage string `json:"storage,omitempty"`
	// Default marks the default plan of a type without an entry (DefaultPlan).
	Default bool                `json:"default,omitempty"`
	Methods map[string][]string `json:"methods,omitempty"` // attributes by member signature
	// Accessors are R6's attributes by accessor kind; HasAccessors when the plan names any (even none).
	Accessors    map[string][]string `json:"accessors,omitempty"`
	HasAccessors bool                `json:"hasAccessors,omitempty"`
	// Defaults are the plan file's defaults (plan v2): the JDK getters' attributes.
	Defaults map[string][]string `json:"defaults,omitempty"`
	// Interfaces is the plan's D base list for the Java interfaces (P4), when it sets one.
	Interfaces    []string `json:"interfaces,omitempty"`
	HasInterfaces bool     `json:"hasInterfaces,omitempty"`
	State         string   `json:"state,omitempty"` // "hand": private state is hand-designed
	// Optimize is plan v2's per-type optimizer choices ({"O4": true}); select records O4's on the Type (Facts).
	Optimize map[string]bool `json:"optimize,omitempty"`
}

// SourceInfo is a declaration's source facts that jtree doesn't carry yet.
type SourceInfo struct {
	// Annotations are the annotations' names as written, in order.
	Annotations []string `json:"annotations,omitempty"`
	Nullable    bool     `json:"nullable,omitempty"`   // @Nullable on the declaration or in its type
	Deprecated  []string `json:"deprecated,omitempty"` // the D prefix @Deprecated gives (deprecated("..."))
	Inline      []string `json:"inline,omitempty"`     // pragma(inline) prefixes
	Doc         string   `json:"doc,omitempty"`        // the D documentation text, tags stripped
	// Params are each parameter's annotations and nullability.
	Params []SourceParam `json:"params,omitempty"`
	// Unknown is the first annotation the rule table neither ignores nor applies (CheckAnnotations' refusal).
	Unknown string `json:"unknown,omitempty"`
	// Literal is a field initializer as written, when it is a literal the porter copies (true, null, 1_000L, "a\n").
	Literal string `json:"literal,omitempty"`
	// Getter and Setter: the method is R6's accessor of the named field (the body is `return this.f;` or
	// `this.f = p;`; until the IR recognizes the shape).
	Accessor string `json:"accessor,omitempty"`
	// Element is the member's element ID as the source spells its parameter types, when it differs from B1's
	// spelling rule's (a member no manifest lists: Signature#isSpi(Service), not isSpi(Provider.Service)).
	Element string `json:"element,omitempty"`
}

// SourceParam is one parameter's source facts.
type SourceParam struct {
	Annotations []string `json:"annotations,omitempty"`
	Nullable    bool     `json:"nullable,omitempty"`
}

// HandInfo is a type's port:hand block: its lines and the member names it declares.
type HandInfo struct {
	Lines []string `json:"lines"`
	Names []string `json:"names,omitempty"`
}

// BaseFacts are the D facts of a type's bases (the pre-IR emitter's Facts).
type BaseFacts struct {
	// Overloads are the D base class's constructors' parameters; HasOverloads when known.
	Overloads    [][]string `json:"overloads,omitempty"`
	HasOverloads bool       `json:"hasOverloads,omitempty"`
	// Members are the base chain's non-private function names; HasMembers when known.
	Members    []string `json:"members,omitempty"`
	HasMembers bool     `json:"hasMembers,omitempty"`
	// DDefaults are the D interfaces declaring `mixin template Defaults`; HasDDefaults when known.
	DDefaults    []string `json:"dDefaults,omitempty"`
	HasDDefaults bool     `json:"hasDDefaults,omitempty"`
	// Methods are the base chain's and interfaces' signatures by member name (nil: unknown).
	Methods map[string][]DSig `json:"methods,omitempty"`
	// Bases are each direct base's member signatures, by its described symbol.
	Bases map[string]map[string][]DSig `json:"bases,omitempty"`
}

// DSig is one D function signature as a description spells it.
type DSig struct {
	Returns string   `json:"returns"`
	Params  []string `json:"params,omitempty"`
}

// ---- a golden case's inputs ----

// InputsFileSchema is a golden case's inputs.json schema.
const InputsFileSchema = "flint.fir-decl-inputs/1"

// InputsFile is inputs.json: the DeclInputs of a golden case, as data.
type InputsFile struct {
	Schema    string                 `json:"schema"`
	EmitBatch bool                   `json:"emit,omitempty"`
	Types     map[string]*TypeInfo   `json:"types,omitempty"`
	Sources   map[string]*SourceInfo `json:"sources,omitempty"`
	Hands     map[string]*HandInfo   `json:"hands,omitempty"`
	BaseFacts map[string]*BaseFacts  `json:"facts,omitempty"`
	// OverridesOf are the element IDs a Java superclass declares too.
	OverridesOf []string `json:"overrides,omitempty"`
}

// ReadInputs reads an inputs.json.
func ReadInputs(path string) (DeclInputs, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	// inputs.json is written by hand, so it is read strictly (no unknown field) but not as canonical FIR bytes
	var f InputsFile
	dec := json.NewDecoder(bytes.NewReader(data))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&f); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	if f.Schema != InputsFileSchema {
		return nil, fmt.Errorf("%s: schema %q, want %q", path, f.Schema, InputsFileSchema)
	}
	sort.Strings(f.OverridesOf)
	return &f, nil
}

func (f *InputsFile) Type(java string) *TypeInfo        { return f.Types[java] }
func (f *InputsFile) Source(element string) *SourceInfo { return f.Sources[element] }
func (f *InputsFile) Hand(java string) *HandInfo        { return f.Hands[java] }
func (f *InputsFile) Facts(java string) *BaseFacts      { return f.BaseFacts[java] }
func (f *InputsFile) Emit() bool                        { return f.EmitBatch }
func (f *InputsFile) Overrides(java, sig string) bool {
	i := sort.SearchStrings(f.OverridesOf, java+"#"+sig)
	return i < len(f.OverridesOf) && f.OverridesOf[i] == java+"#"+sig
}
func (f *InputsFile) ThrowableChain(string, string) (bool, bool) { return false, false }

// noInputs are the inputs of a corpus without a batch: no type has a row or a plan, so every declaration that names
// one is refused as B3's.
type noInputs struct{}

func (noInputs) Type(string) *TypeInfo                      { return nil }
func (noInputs) Source(string) *SourceInfo                  { return nil }
func (noInputs) Hand(string) *HandInfo                      { return nil }
func (noInputs) Facts(string) *BaseFacts                    { return nil }
func (noInputs) Overrides(string, string) bool              { return false }
func (noInputs) ThrowableChain(string, string) (bool, bool) { return false, false }
func (noInputs) Emit() bool                                 { return false }

// ---- D facts helpers (a description's spellings) ----

// canonicalDType is a D type for a signature comparison: storage classes dropped and ubyte spelled byte (the
// porter's canonicalType: Java has no const, and Java's byte is the base's ubyte under R26).
func canonicalDType(t string) string {
	words := strings.Fields(t)
	for len(words) > 1 && (words[0] == "scope" || words[0] == "return" || words[0] == "in") {
		words = words[1:]
	}
	t = strings.TrimPrefix(strings.Join(words, " "), "const ")
	for {
		i := strings.Index(t, "const(")
		if i < 0 {
			break
		}
		j := strings.IndexAny(t[i+6:], "()")
		if j < 0 || t[i+6+j] != ')' {
			break
		}
		t = t[:i] + t[i+6:i+6+j] + t[i+6+j+1:]
	}
	return strings.ReplaceAll(t, "ubyte", "byte")
}

// splitDParam is a D parameter's (type with storage classes, name); a default value is not part of the type.
func splitDParam(p string) (string, string) {
	p = strings.TrimSpace(p)
	if eq := strings.Index(p, "="); eq >= 0 {
		p = strings.TrimSpace(p[:eq])
	}
	i := strings.LastIndex(p, " ")
	if i < 0 {
		return p, ""
	}
	return p[:i], p[i+1:]
}

// baseSignature is an override's signature in its base's own types (R26): the base overload that differs from
// (returns, params) only in byte signedness or storage classes, or R23's Any narrowed to a base's class result.
func baseSignature(base []DSig, returns string, params []string) (string, []string, bool) {
	for _, b := range base {
		if len(b.Params) != len(params) ||
			(canonicalDType(b.Returns) != canonicalDType(returns) && !narrowedObject(returns, b.Returns)) {
			continue
		}
		out := make([]string, len(params))
		same, differs := true, b.Returns != returns
		for i, p := range params {
			ours, name := splitDParam(p)
			theirs, _ := splitDParam(b.Params[i])
			if canonicalDType(ours) != canonicalDType(theirs) {
				same = false
				break
			}
			differs = differs || ours != theirs
			out[i] = theirs + " " + name
		}
		if same && differs {
			return b.Returns, out, true
		}
	}
	return "", nil, false
}

func narrowedObject(ours, theirs string) bool {
	if ours != "Any" || theirs == "" || theirs == "Any" {
		return false
	}
	first := theirs[0]
	return first >= 'A' && first <= 'Z' && !strings.ContainsAny(theirs, "[]!*(")
}

// elementBaseMethods are the base signatures a one-parameter generic type's override reads for R27's element
// signatures, by member name: every base is either instantiated with the type's own parameter (`Vector(E) :
// AbstractList!E, List!E`), whose description instantiates the template with Object, so an `Object` there is the
// base's type parameter, ours; or declares no member of the name. methods are the whole chain's signatures (a base's
// description leaves out what its own interfaces declare: Collection!T's contains under List!T), described each
// direct base's. A base without a described symbol leaves the rule out.
func elementBaseMethods(typeParams, bases, baseSymbols []string, methods map[string][]DSig,
	described map[string]map[string][]DSig) map[string][]DSig {
	if len(typeParams) != 1 || len(bases) != len(baseSymbols) {
		return nil
	}
	param := typeParams[0]
	element, other := false, map[string]bool{}
	for i, symbol := range baseSymbols {
		switch {
		case symbol == "":
			return nil
		case strings.HasSuffix(symbol, "!(Object)") && strings.HasSuffix(bases[i], "!"+param):
			element = true
		default:
			for name := range described[symbol] {
				other[name] = true
			}
		}
	}
	if !element {
		return nil
	}
	out := map[string][]DSig{}
	for name, sigs := range methods {
		if !other[name] {
			out[name] = sigs
		}
	}
	return out
}

// elementSignature is R27's override of a generic base's element type (the porter's rule, basesig.go): where Java
// declares Object and the D base its type parameter, the override takes the type parameter in place of R23's Any.
func elementSignature(base []DSig, param, returns string, params []string) (string, []string, bool) {
	match := func(ours, theirs string) (string, bool, bool) {
		o, t := canonicalDType(ours), canonicalDType(theirs)
		switch {
		case o == t || replaceWord(o, param, "Object") == t:
			return ours, true, false
		case o == "Any" && t == "Object":
			return param, true, true
		case o == "Any[]" && t == "Object[]":
			return param + "[]", true, true
		}
		return "", false, false
	}
	for _, b := range base {
		if len(b.Params) != len(params) {
			continue
		}
		r, same, replaced := match(returns, b.Returns)
		if !same {
			continue
		}
		out := make([]string, len(params))
		for i, p := range params {
			ours, name := splitDParam(p)
			theirs, _ := splitDParam(b.Params[i])
			t, ok, rep := match(ours, theirs)
			if !ok {
				same = false
				break
			}
			replaced = replaced || rep
			out[i] = t + " " + name
		}
		if same && replaced {
			return r, out, true
		}
	}
	return "", nil, false
}
