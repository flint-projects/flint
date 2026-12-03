// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

// Package tables reads the porter's rule tables: the api/compiler/*.json files (ADR-037 Phase B, B2;
// docs/spring/phase2/compiler-ir.md section 3), each under its schema in api/compiler/schema. The tables are policy,
// so they are data; the rules of Java and D themselves stay Go.
//
// The checkout is FLINT_ROOT when set, else the nearest parent of the executable, then of the working directory,
// that holds api/compiler. The tables load once, on first use; a missing or malformed table is a fatal error.
package tables

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
)

// Tables are every api/compiler table, loaded.
type Tables struct {
	Identifiers Identifiers
	Annotations Annotations
	TypeMap     TypeMap
	Areas       Areas
	Helpers     Helpers
	JavaObject  JavaObject
	Oracle      Oracle
	CFE         ControlFlowExceptions
	Rules       RuleTable

	reserved    map[string]bool
	annotations map[string]*Annotation
	types       map[string]*TypeRow
	valueKinds  map[string]bool
	sets        map[string]map[string]bool
}

// Files are the tables by file name, with the schema each declares.
var Files = map[string]string{
	"identifiers.json":             "flint.compiler.identifiers/1",
	"annotations.json":             "flint.compiler.annotations/1",
	"type-map.json":                "flint.compiler.type-map/1",
	"areas.json":                   "flint.compiler.areas/1",
	"helpers.json":                 "flint.compiler.helpers/1",
	"java-object.json":             "flint.compiler.java-object/1",
	"oracle.json":                  "flint.compiler.oracle/1",
	"control-flow-exceptions.json": "flint.compiler.cfe/1",
	"rules.json":                   "flint.compiler.rules/1",
}

// Names is a documented list of names.
type Names struct {
	Names  []string `json:"names"`
	Reason string   `json:"reason"`
}

// Identifiers is identifiers.json: Java names in D (R19) and digit grouping (B2).
type Identifiers struct {
	Schema      string `json:"schema"`
	Description string `json:"description"`
	Replace     []struct {
		Java   string `json:"java"`
		D      string `json:"d"`
		Rule   string `json:"rule"`
		Reason string `json:"reason"`
	} `json:"replace"`
	Reserved struct {
		Rule   string   `json:"rule"`
		Suffix string   `json:"suffix"`
		Reason string   `json:"reason"`
		Words  []string `json:"words"`
	} `json:"reserved"`
	DigitGrouping struct {
		Rule      string `json:"rule"`
		MinDigits int    `json:"minDigits"`
		Group     int    `json:"group"`
		Separator string `json:"separator"`
		Reason    string `json:"reason"`
	} `json:"digitGrouping"`
}

// Annotation is one annotations.json row.
type Annotation struct {
	Name   string   `json:"name"`
	Java   []string `json:"java"`
	Effect string   `json:"effect"` // ignore, nullable, deprecated or pragma
	Pragma string   `json:"pragma"`
	Local  bool     `json:"local"`
	Rules  []string `json:"rules"`
	Reason string   `json:"reason"`
}

// Annotations is annotations.json.
type Annotations struct {
	Schema      string        `json:"schema"`
	Description string        `json:"description"`
	Annotations []*Annotation `json:"annotations"`
}

// Spelling is a type's D spelling with the rules it adds to the declaration's row.
type Spelling struct {
	D     string   `json:"d"`
	Rules []string `json:"rules"`
}

// TypeRow is one type-map.json row.
type TypeRow struct {
	Java          string    `json:"java"`
	Primitive     bool      `json:"primitive"`
	D             string    `json:"d"`
	Rules         []string  `json:"rules"`
	Rule          string    `json:"rule"`
	Element       *Spelling `json:"element"`
	Nullable      *Spelling `json:"nullable"`
	Scope         []string  `json:"scope"`
	Outside       string    `json:"outside"`
	Spelled       string    `json:"spelled"`
	Symbol        string    `json:"symbol"`
	Import        []string  `json:"import"`
	Arity         int       `json:"arity"`
	Raw           string    `json:"raw"`
	Druntime      string    `json:"druntime"`
	ThrowableRoot bool      `json:"throwableRoot"`
	Plan          []string  `json:"plan"`
	Refuse        string    `json:"refuse"`
	Base          string    `json:"base"`
	Reason        string    `json:"reason"`
}

// TypeMap is type-map.json.
type TypeMap struct {
	Schema      string     `json:"schema"`
	Description string     `json:"description"`
	Types       []*TypeRow `json:"types"`
	ValueKinds  struct {
		Kinds    []string `json:"kinds"`
		Nullable string   `json:"nullable"`
		Rules    []string `json:"rules"`
		Reason   string   `json:"reason"`
	} `json:"valueKinds"`
	Imports [][2]string `json:"imports"`
}

// Areas is areas.json.
type Areas struct {
	Schema      string `json:"schema"`
	Description string `json:"description"`
	Areas       []struct {
		Prefix  string `json:"prefix"`
		Package string `json:"package"`
	} `json:"areas"`
	Default struct {
		Components int    `json:"components"`
		Package    string `json:"package"`
		Reason     string `json:"reason"`
	} `json:"default"`
	LicenceSibling struct {
		Package string `json:"package"`
		Reason  string `json:"reason"`
	} `json:"licenceSibling"`
}

// Helper is one helpers.json row: a D function translated bodies call.
type Helper struct {
	Module   string   `json:"module"`
	Function string   `json:"function"`
	Attrs    []string `json:"attrs"`
	Rule     string   `json:"rule"`
	Operator string   `json:"operator"`
	Type     string   `json:"type"`
	Reason   string   `json:"reason"`
}

// Helpers is helpers.json.
type Helpers struct {
	Schema      string             `json:"schema"`
	Description string             `json:"description"`
	Helpers     map[string]*Helper `json:"helpers"`
}

// JavaObject is java-object.json.
type JavaObject struct {
	Schema          string            `json:"schema"`
	Description     string            `json:"description"`
	R11Heads        map[string]string `json:"r11Heads"`
	MixinMembers    Names             `json:"mixinMembers"`
	DruntimeClasses Names             `json:"druntimeClasses"`
	ObjectMembers   Names             `json:"objectMembers"`
	FinalMethods    Names             `json:"finalMethods"`
	ArraySupertypes Names             `json:"arraySupertypes"`
}

// Blocking is one oracle.json "blocking" row: calls the oracle never runs on Temurin.
type Blocking struct {
	Java      string   `json:"java"`
	Methods   []string `json:"methods"`
	Receivers []string `json:"receivers"`
	MaxArgs   *int     `json:"maxArgs"`
	Why       string   `json:"why"`
}

// Oracle is oracle.json.
type Oracle struct {
	Schema            string `json:"schema"`
	Description       string `json:"description"`
	MaxCases          int    `json:"maxCases"`
	CallTimeoutMillis int    `json:"callTimeoutMillis"`
	VMLimits          struct {
		Throwables []string `json:"throwables"`
		Reason     string   `json:"reason"`
	} `json:"vmLimits"`
	Blocking     []*Blocking `json:"blocking"`
	BlockingNote string      `json:"blockingNote"`
	Sandbox      struct {
		FileStreams    []string `json:"fileStreams"`
		FileOperations []string `json:"fileOperations"`
		Reason         string   `json:"reason"`
	} `json:"sandbox"`
}

// ControlFlowExceptions is control-flow-exceptions.json (O5's table; no pass reads it yet).
type ControlFlowExceptions struct {
	Schema      string `json:"schema"`
	Description string `json:"description"`
	Exceptions  []struct {
		Java    string `json:"java"`
		D       string `json:"d"`
		Hand    string `json:"hand"`
		Via     string `json:"via"`
		Pending string `json:"pending"`
	} `json:"exceptions"`
}

// Rule is one rules.json row.
type Rule struct {
	ID      string   `json:"id"`
	Kind    string   `json:"kind"`
	Title   string   `json:"title"`
	Anchor  string   `json:"anchor"`
	Passes  []string `json:"passes"`
	Tables  []string `json:"tables"`
	Goldens []string `json:"goldens"`
}

// RuleTable is rules.json.
type RuleTable struct {
	Schema      string  `json:"schema"`
	Description string  `json:"description"`
	Rules       []*Rule `json:"rules"`
}

var (
	mu     sync.Mutex
	loaded *Tables
	root   string
)

// SetRoot names the checkout whose tables load; it must run before the first use (cmd/flint-porter's main).
func SetRoot(dir string) {
	mu.Lock()
	defer mu.Unlock()
	if loaded != nil && dir != root {
		panic("tables: SetRoot after the tables loaded from " + root)
	}
	root = dir
}

// Root is the checkout the tables load from.
func Root() string {
	T()
	return root
}

// T is the loaded tables.
func T() *Tables {
	mu.Lock()
	defer mu.Unlock()
	if loaded == nil {
		if root == "" {
			r, err := findRoot()
			if err != nil {
				panic(err)
			}
			root = r
		}
		t, err := Load(root)
		if err != nil {
			panic(err)
		}
		loaded = t
	}
	return loaded
}

func findRoot() (string, error) {
	if r := os.Getenv("FLINT_ROOT"); r != "" {
		return filepath.EvalSymlinks(r)
	}
	var starts []string
	if exe, err := os.Executable(); err == nil {
		if resolved, err := filepath.EvalSymlinks(exe); err == nil {
			starts = append(starts, filepath.Dir(resolved))
		}
	}
	if wd, err := os.Getwd(); err == nil {
		starts = append(starts, wd)
	}
	for _, dir := range starts {
		for d := dir; ; d = filepath.Dir(d) {
			if _, err := os.Stat(filepath.Join(d, "api", "compiler", "rules.json")); err == nil {
				return filepath.EvalSymlinks(d)
			}
			if filepath.Dir(d) == d {
				break
			}
		}
	}
	return "", fmt.Errorf("tables: no Flint checkout (api/compiler) above the executable or the working directory; " +
		"set FLINT_ROOT")
}

// decode reads one table strictly: unknown fields and a wrong schema are errors.
func decode(dir, name string, into any) error {
	path := filepath.Join(dir, "api", "compiler", name)
	raw, err := os.ReadFile(path)
	if err != nil {
		return fmt.Errorf("tables: %v", err)
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	if err := dec.Decode(into); err != nil {
		return fmt.Errorf("tables: %s: %v", path, err)
	}
	var head struct {
		Schema string `json:"schema"`
	}
	_ = json.Unmarshal(raw, &head)
	if head.Schema != Files[name] {
		return fmt.Errorf("tables: %s: schema %q, want %s", path, head.Schema, Files[name])
	}
	return nil
}

// Load reads every table of a checkout and checks what the porter relies on.
func Load(dir string) (*Tables, error) {
	t := &Tables{}
	for name, into := range map[string]any{
		"identifiers.json": &t.Identifiers, "annotations.json": &t.Annotations, "type-map.json": &t.TypeMap,
		"areas.json": &t.Areas, "helpers.json": &t.Helpers, "java-object.json": &t.JavaObject,
		"oracle.json": &t.Oracle, "control-flow-exceptions.json": &t.CFE, "rules.json": &t.Rules,
	} {
		if err := decode(dir, name, into); err != nil {
			return nil, err
		}
	}
	return t, t.index()
}

func (t *Tables) index() error {
	t.reserved = map[string]bool{}
	for _, w := range t.Identifiers.Reserved.Words {
		t.reserved[w] = true
	}
	t.annotations = map[string]*Annotation{}
	for _, a := range t.Annotations.Annotations {
		if _, dup := t.annotations[a.Name]; dup {
			return fmt.Errorf("tables: annotations.json lists %s twice", a.Name)
		}
		switch a.Effect {
		case "ignore", "nullable", "deprecated":
			if a.Reason == "" {
				return fmt.Errorf("tables: annotations.json: %s needs a reason", a.Name)
			}
		case "pragma":
			if a.Pragma == "" {
				return fmt.Errorf("tables: annotations.json: %s needs its pragma", a.Name)
			}
		default:
			return fmt.Errorf("tables: annotations.json: %s has effect %q, which the porter does not apply", a.Name,
				a.Effect)
		}
		t.annotations[a.Name] = a
	}
	t.types = map[string]*TypeRow{}
	for _, r := range t.TypeMap.Types {
		if _, dup := t.types[r.Java]; dup {
			return fmt.Errorf("tables: type-map.json lists %s twice", r.Java)
		}
		t.types[r.Java] = r
	}
	t.valueKinds = map[string]bool{}
	for _, k := range t.TypeMap.ValueKinds.Kinds {
		t.valueKinds[k] = true
	}
	t.sets = map[string]map[string]bool{}
	for name, list := range map[string][]string{
		"druntime": t.JavaObject.DruntimeClasses.Names, "objectMembers": t.JavaObject.ObjectMembers.Names,
		"finalMethods": t.JavaObject.FinalMethods.Names, "arraySupertypes": t.JavaObject.ArraySupertypes.Names,
		"vmLimits": t.Oracle.VMLimits.Throwables, "fileStreams": t.Oracle.Sandbox.FileStreams,
		"fileOperations": t.Oracle.Sandbox.FileOperations,
	} {
		t.sets[name] = map[string]bool{}
		for _, n := range list {
			t.sets[name][n] = true
		}
	}
	for id, h := range t.Helpers.Helpers {
		if h.Module == "" || h.Function == "" {
			return fmt.Errorf("tables: helpers.json: %s needs a module and a function", id)
		}
	}
	return nil
}

// ---- identifiers.json ----

// DName is R19: a Java identifier in D. `$` becomes `_`, and a word D reserves takes the reserved suffix.
func DName(name string) string {
	t := T()
	for _, r := range t.Identifiers.Replace {
		name = strings.ReplaceAll(name, r.Java, r.D)
	}
	if t.reserved[name] {
		return name + t.Identifiers.Reserved.Suffix
	}
	return name
}

// Reserved reports whether D reserves a word (R19).
func Reserved(word string) bool { return T().reserved[word] }

// GroupDigits writes a run of decimal digits in D-Scanner's groups (B2): unchanged below the minimum length.
func GroupDigits(digits string) string {
	g := T().Identifiers.DigitGrouping
	if len(digits) < g.MinDigits {
		return digits
	}
	var b strings.Builder
	for i, c := range digits {
		if i > 0 && (len(digits)-i)%g.Group == 0 {
			b.WriteString(g.Separator)
		}
		b.WriteRune(c)
	}
	return b.String()
}

// ---- annotations.json ----

// Ignored reports whether a declaration's annotation (by simple name) is accepted with no pragma.
func Ignored(simpleName string) bool {
	a := T().annotations[simpleName]
	return a != nil && a.Effect != "pragma"
}

// Inline is the D pragma an annotation becomes ("" when none).
func Inline(simpleName string) string {
	if a := T().annotations[simpleName]; a != nil && a.Effect == "pragma" {
		return a.Pragma
	}
	return ""
}

// LocalNoEffect reports whether an annotation of a local variable, as written, changes nothing at run time.
func LocalNoEffect(written string) bool {
	for _, a := range T().Annotations.Annotations {
		if !a.Local {
			continue
		}
		if written == a.Name {
			return true
		}
		for _, j := range a.Java {
			if written == j {
				return true
			}
		}
	}
	return false
}

// ---- type-map.json ----

// Type is the type-map row of a Java type (a primitive's keyword, or a qualified name), or nil.
func Type(java string) *TypeRow { return T().types[java] }

// Primitive is the type-map row of a Java primitive, or nil.
func Primitive(java string) *TypeRow {
	if r := T().types[java]; r != nil && r.Primitive {
		return r
	}
	return nil
}

// PrimD is the D spelling of a Java primitive (R14 for char), "" for any other name.
func PrimD(java string) string {
	if r := Primitive(java); r != nil {
		return r.D
	}
	return ""
}

// InScope reports whether a row applies in a Java package: it has no scope, or the package has one of its prefixes.
func (r *TypeRow) InScope(javaPackage string) bool {
	if len(r.Scope) == 0 {
		return true
	}
	for _, p := range r.Scope {
		if strings.HasPrefix(javaPackage, p) {
			return true
		}
	}
	return false
}

// Instantiate spells a row of arity N over the D spellings of its type arguments.
func (r *TypeRow) Instantiate(args []string) string {
	out := r.D
	for i := len(args); i >= 1; i-- {
		out = strings.ReplaceAll(out, fmt.Sprintf("$%d", i), args[i-1])
	}
	return out
}

// RawError is the refusal of a raw use of an arity row.
func (r *TypeRow) RawError(written string) string {
	return strings.ReplaceAll(r.Raw, "{written}", written)
}

// Druntime is D's own class that R8 spells a Java throwable as ("" when none).
func Druntime(java string) string {
	if r := T().types[java]; r != nil {
		return r.Druntime
	}
	return ""
}

// ThrowableRoot reports whether a Java class ends bean_types' superclass walk as a Throwable (R8).
func ThrowableRoot(java string) bool {
	r := T().types[java]
	return r != nil && r.ThrowableRoot
}

// DroppedBases are the marker interfaces a D port leaves out of every base list, in table order.
func DroppedBases() []string {
	var out []string
	for _, r := range T().TypeMap.Types {
		if r.Base == "drop" {
			out = append(out, r.Java)
		}
	}
	return out
}

// DroppedBase reports whether a Java interface is left out of D base lists.
func DroppedBase(java string) bool {
	r := T().types[java]
	return r != nil && r.Base == "drop"
}

// ValueKind reports whether a plan kind is a D value type: a @Nullable declaration of it is Nullable (R5).
func ValueKind(kind string) bool { return T().valueKinds[kind] }

// NullableValue spells the nullable form of a value-kind type and returns the rules it adds.
func NullableValue(d string) (string, []string) {
	v := T().TypeMap.ValueKinds
	return strings.ReplaceAll(v.Nullable, "$1", d), v.Rules
}

// RulebookImports are the rulebook types a module imports when its text names them, as (name, module), in order.
func RulebookImports() [][2]string { return T().TypeMap.Imports }

// AnyName names R23's Any as a reference type (the Object row's symbol).
func AnyName() string { return T().types["java.lang.Object"].Symbol }

// AnyImport is the (module, name) R23's Any imports from.
func AnyImport() (string, string) {
	imp := T().types["java.lang.Object"].Import
	return imp[1], imp[0]
}

// ---- areas.json ----

// AreaOf is (Java package prefix, DUB package) of the area a Java package belongs to: the longest listed prefix,
// else the default.
func AreaOf(javaPackage string) (string, string) {
	a := T().Areas
	best, pkg := "", ""
	for _, area := range a.Areas {
		if (javaPackage == area.Prefix || strings.HasPrefix(javaPackage, area.Prefix+".")) && len(area.Prefix) > len(best) {
			best, pkg = area.Prefix, area.Package
		}
	}
	if best != "" {
		return best, pkg
	}
	parts := strings.Split(javaPackage, ".")
	if len(parts) > a.Default.Components {
		parts = parts[:a.Default.Components]
	}
	return strings.Join(parts, "."), strings.ReplaceAll(a.Default.Package, "{last}", parts[len(parts)-1])
}

// HasArea reports whether a Java package prefix is a listed area.
func HasArea(prefix string) bool {
	for _, area := range T().Areas.Areas {
		if area.Prefix == prefix {
			return true
		}
	}
	return false
}

// LicenceSibling is the package whose LICENSE a new area copies.
func LicenceSibling() string { return T().Areas.LicenceSibling.Package }

// ---- helpers.json ----

// HelperOf is a helper by ID; an unknown ID is a programming error.
func HelperOf(id string) *Helper {
	h := T().Helpers.Helpers[id]
	if h == nil {
		panic("tables: helpers.json has no helper " + id)
	}
	return h
}

// DivisionHelper is the B20 helper ID for an integer operator on a Java type ("" when none).
func DivisionHelper(javaType, operator string) string {
	for id, h := range T().Helpers.Helpers {
		if h.Type == javaType && h.Operator == operator {
			return id
		}
	}
	return ""
}

// ---- java-object.json ----

// R11Head is the D head R11 gives a java.lang.Object method of the signature.
func R11Head(signature string) (string, bool) {
	h, ok := T().JavaObject.R11Heads[signature]
	return h, ok
}

// MixinMembers are the functions `mixin JavaObject;` adds to a class.
func MixinMembers() []string { return T().JavaObject.MixinMembers.Names }

// DruntimeClass reports whether a D class name is druntime's own (never generated, never imported).
func DruntimeClass(name string) bool { return T().sets["druntime"][name] }

// ObjectMember reports whether a name is one of Object's members, Java's or D's.
func ObjectMember(name string) bool { return T().sets["objectMembers"][name] }

// ObjectFinal reports whether a method name is one of java.lang.Object's final monitor methods.
func ObjectFinal(name string) bool { return T().sets["finalMethods"][name] }

// ArraySupertype reports whether every array type widens to a Java reference type.
func ArraySupertype(java string) bool { return T().sets["arraySupertypes"][java] }

// ---- oracle.json ----

// MaxCases bounds the inputs of one body.
func MaxCases() int { return T().Oracle.MaxCases }

// CallTimeoutMillis bounds one call on Temurin.
func CallTimeoutMillis() int { return T().Oracle.CallTimeoutMillis }

// VMLimit reports whether a Throwable comes from Temurin's own limits.
func VMLimit(java string) bool { return T().sets["vmLimits"][java] }

// FileStream reports whether a java.io class's constructor opens a file by name (the oracle's sandbox).
func FileStream(simple string) bool { return T().sets["fileStreams"][simple] }

// FileOperation reports whether a java.io.File method changes the file system (the oracle's sandbox).
func FileOperation(name string) bool { return T().sets["fileOperations"][name] }

// BlockingRows are the calls the oracle never runs on Temurin.
func BlockingRows() []*Blocking { return T().Oracle.Blocking }

// Matches reports whether a call (method name, receiver spelling, "" when unqualified, and argument count) is one of
// the row's.
func (b *Blocking) Matches(name, receiver string, args int) bool {
	if b.MaxArgs != nil && args > *b.MaxArgs {
		return false
	}
	found := false
	for _, m := range b.Methods {
		found = found || m == name
	}
	if !found {
		return false
	}
	for _, r := range b.Receivers {
		if r == receiver {
			return true
		}
	}
	return false
}

// ---- rules.json ----

// RuleOf is a rule by ID, or nil.
func RuleOf(id string) *Rule {
	for _, r := range T().Rules.Rules {
		if r.ID == id {
			return r
		}
	}
	return nil
}
