// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"regexp"
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/py"
)

// The R6 accessor shape (tools/port-spring/accessors.py): trivial Java getters and setters as D member functions.

var (
	getterRe = py.Full(`\{\s*return\s+(?:this\.)?(\w+)\s*;\s*\}`)
	setterRe = py.Full(`\{\s*this\.(\w+)\s*=\s*(\w+)\s*;\s*\}`)
)

var primitives = map[string]string{"boolean": "bool", "byte": "byte", "short": "short", "int": "int",
	"long": "long", "float": "float", "double": "double"}

var boxed = map[string]string{"Boolean": "bool", "Byte": "byte", "Short": "short", "Integer": "int",
	"Long": "long", "Float": "float", "Double": "double"}

var collections = map[string]string{"java.util.List": "List", "java.util.Set": "Set",
	"java.util.Collection": "Collection"}

// dKeywords are the identifiers D reserves (R19): its keywords, plus names Java allows and D rejects.
var dKeywords = func() map[string]bool {
	m := map[string]bool{}
	for _, w := range strings.Fields(`abstract alias align asm assert auto body bool break byte case cast catch cdouble
cent cfloat char class const continue creal dchar debug default delegate delete deprecated do double else enum export
extern false final finally float for foreach foreach_reverse function goto idouble if ifloat immutable import in inout
int interface invariant ireal is lazy long macro mixin module new nothrow null out override package pragma private
protected public pure real ref return scope shared short static struct super switch synchronized template this throw
true try typeid typeof ubyte ucent uint ulong union unittest ushort version void wchar while with`) {
		m[w] = true
	}
	return m
}()

var structured = map[string]bool{"struct": true, "enum": true, "uda": true}

// dThrowables is R8: Java's Throwable and Exception are D's own classes.
var dThrowables = map[string]string{"java.lang.Throwable": "Throwable", "java.lang.Exception": "Exception"}

// jdkGetter is what every JDK hand port's plan records for a trivial getter (jdk-port.md rule 6).
var jdkGetter = []string{"const", "pure", "nothrow", "@nogc"}

// constReturnable reports whether a const method can return a field of D type dtype unchanged: a value type, a string
// or a Nullable of one. A class, interface or mutable array field would come back const and no longer convert.
func constReturnable(dtype string) bool {
	switch dtype {
	case "bool", "byte", "ubyte", "short", "ushort", "int", "uint", "long", "ulong", "float", "double", "real", "char",
		"wchar", "dchar", "string":
		return true
	}
	if inner, ok := strings.CutPrefix(dtype, "Nullable!"); ok {
		return constReturnable(strings.TrimSuffix(strings.TrimPrefix(inner, "("), ")"))
	}
	return false
}

// dropConst is attributes without "const".
func dropConst(attributes []string) []string {
	var out []string
	for _, a := range attributes {
		if a != "const" {
			out = append(out, a)
		}
	}
	return out
}

// DName is accessors.d_name: `$` becomes `_` and a D keyword takes R19's underscore.
func DName(name string) string {
	name = strings.ReplaceAll(name, "$", "_")
	if dKeywords[name] {
		return name + "_"
	}
	return name
}

// IsJDK reports whether a pinned type is ported from the JDK (the openjdk licence-matrix entry).
func IsJDK(u *Universe, typeID string) bool {
	entry, ok := u.Types[typeID]
	if !ok || u.Pins == nil {
		return false
	}
	pin := u.Pin(entry.Project, entry.Tag)
	if pin == nil {
		return false
	}
	if pin.Matrix != nil {
		return *pin.Matrix == "openjdk"
	}
	return pin.Project == "openjdk"
}

// JDKLeaf is (leaf module, D symbol) of a top-level JDK type under jdk-port.md's rule 1.
func JDKLeaf(pkg, name string) (string, string) {
	parts := []string{"flint"}
	for _, p := range strings.Split(pkg, ".") {
		parts = append(parts, DName(p))
	}
	parts = append(parts, DName(strings.ToLower(name)))
	module := strings.Join(parts, ".")
	return module, module + "." + name
}

// NestedRef spells a mapped type in D and names what to import for it: (spelled, name, symbol). A nested type whose
// D symbol sits inside its mapped outer type's (`flint.java.util.Locale.Category`) is spelled through the outer type
// (`Locale.Category`) and imports the outermost one; any other type is its last name, imported as itself.
func NestedRef(u *Universe, typeID string, row *Row) (string, string, string) {
	d := row.DName()
	if outer := headPart(typeID); u != nil && outer != typeID {
		if _, ok := u.Types[outer]; ok {
			if orow := MappedRow(u, outer); orow != nil && orow.DName() != "" && strings.HasPrefix(d, orow.DName()+".") {
				spelled, name, symbol := NestedRef(u, outer, orow)
				return spelled + "." + lastPart(d), name, symbol
			}
		}
	}
	return lastPart(d), lastPart(d), d
}

// ---- the Java side ----

// Used is Scope.used: D name -> fully qualified D symbol, in insertion order.
type Used struct {
	Keys []string
	M    map[string]string
}

func newUsed() *Used { return &Used{M: map[string]string{}} }

// Set records a D name.
func (u *Used) Set(name, symbol string) {
	if leafResolver != nil {
		symbol = leafResolver.Resolve(symbol)
	}
	if _, ok := u.M[name]; !ok {
		u.Keys = append(u.Keys, name)
	}
	u.M[name] = symbol
}

func (u *Used) clone() *Used {
	c := newUsed()
	for _, k := range u.Keys {
		c.Set(k, u.M[k])
	}
	return c
}

// Scope resolves simple Java type names at one class: its nested types, imports, package and java.lang.
type Scope struct {
	U             *Universe
	Package       string
	Imports       map[string]string
	Wildcards     []string
	Nested        map[string]string
	Used          *Used
	TypeVariables map[string]bool
	// Params are the type parameters a signature may use (R27): the type's own, and a generic method's.
	Params map[string]bool
	// Self is the scope's type id, and SelfRow the row a batch gives it (R27: a type may always name itself).
	Self    string
	SelfRow *Row
	// Unreachable names the DUB package that declares a D module the scope's package cannot reach (neither a
	// direct nor a transitive dependency), or "" when it can or the module is unknown. Nil checks nothing.
	Unreachable func(module string) string
	// Chain is the declarations from the top-level type down to the scope's type, whose supertypes' member types a
	// simple name also finds (JLS 8.5: member types are inherited).
	Chain      []ChainLink
	inheriting bool
}

// reachGuard refuses a signature type whose D module the owning package cannot reach, so the member naming it stays
// pending ("type in an unreachable package: <pkg>") instead of the whole type diverging. The type itself is exempt.
func reachGuard(scope *Scope, full, symbol string) error {
	if scope == nil || scope.Unreachable == nil || full == scope.Self {
		return nil
	}
	if leafResolver != nil {
		symbol = leafResolver.Resolve(symbol)
	}
	if pkg := scope.Unreachable(headPart(symbol)); pkg != "" {
		return Unsupportedf("type in an unreachable package: %s", pkg)
	}
	return nil
}

// ChainLink is one (type id, declaration) from the top-level type to the scope's type.
type ChainLink struct {
	ID   string
	Decl *TypeDecl
}

// NewScope is accessors.Scope.
func NewScope(u *Universe, tree *Tree, chain []ChainLink) *Scope {
	s := &Scope{U: u, Package: tree.Package, Imports: map[string]string{}, Nested: map[string]string{},
		Used: newUsed(), TypeVariables: map[string]bool{}, Params: map[string]bool{}, Self: chain[len(chain)-1].ID,
		Chain: chain}
	for _, i := range tree.ReferenceImports {
		if i.Static {
			continue
		}
		if i.Wildcard {
			s.Wildcards = append(s.Wildcards, i.Path)
		} else {
			s.Imports[lastPart(i.Path)] = i.Path
		}
	}
	for _, link := range chain {
		for _, inner := range link.Decl.Types {
			s.Nested[inner.Name] = link.ID + "." + inner.Name
		}
	}
	// R27: the type's own type parameters are its D template parameters; an enclosing type's stay refused (a nested
	// type is hoisted under R13, outside the enclosing template).
	for i, link := range chain {
		if link.Decl.TypeParameters == nil {
			continue
		}
		for _, name := range TypeParameterNames(*link.Decl.TypeParameters) {
			if i == len(chain)-1 {
				s.Params[name] = true
			} else {
				s.TypeVariables[name] = true
			}
		}
	}
	return s
}

// plan is the port plan entry of the scope's own type, or nil.
func (s *Scope) plan() *Plan {
	if s == nil || s.U == nil || s.Self == "" {
		return nil
	}
	return s.U.Plans[s.Self]
}

// Resolve is Scope.resolve: the pinned type id a Java name denotes.
func (s *Scope) Resolve(name string) (string, error) {
	head, rest, dotted := strings.Cut(name, ".")
	var candidates []string
	if n, ok := s.Nested[head]; ok {
		candidates = append(candidates, n)
	}
	if n, ok := s.Imports[head]; ok {
		candidates = append(candidates, n)
	}
	candidates = append(candidates, s.Package+"."+head)
	for _, w := range s.Wildcards {
		candidates = append(candidates, w+"."+head)
	}
	candidates = append(candidates, "java.lang."+head, head)
	for _, c := range candidates {
		full := c
		if dotted && rest != "" {
			full += "." + rest
		}
		if _, ok := s.U.Types[full]; ok {
			return full, nil
		}
		if _, ok := s.U.Rows[full]; ok {
			return full, nil
		}
	}
	if full := s.inherited(head); full != "" {
		if dotted && rest != "" {
			full += "." + rest
		}
		if _, ok := s.U.Types[full]; ok {
			return full, nil
		}
	}
	return "", Unsupportedf("type %s does not resolve to a pinned type", name)
}

// inherited finds a member type a type of the chain inherits from its supertypes (JLS 8.5), innermost type first:
// `Attribute` inside KeyStore.PrivateKeyEntry, which implements KeyStore.Entry, is KeyStore.Entry.Attribute. It
// applies in emit mode: in the gate's corpus it would declare more members of three hand-compared types whose
// splice already fails to compile (NoOpCache, NoopTimer, KeysetScrollPosition), which needs their own triage.
func (s *Scope) inherited(head string) string {
	// emit mode only (a batch): the gate's corpus compares hand ports as the porter derived them before P4
	if s.inheriting || s.U == nil || s.U.Batch == nil {
		return ""
	}
	s.inheriting = true
	defer func() { s.inheriting = false }()
	for i := len(s.Chain) - 1; i >= 0; i-- {
		decl := s.Chain[i].Decl
		var supers []string
		for _, name := range append([]string{str(decl.Superclass)}, SplitArguments(str(decl.Interfaces))...) {
			stripped, _ := StripAnnotations(name)
			stripped, _, _ = strings.Cut(stripped, "<")
			if stripped = py.Strip(stripped); stripped == "" {
				continue
			}
			if full, err := s.Resolve(stripped); err == nil {
				supers = append(supers, full)
			}
		}
		seen := map[string]bool{}
		for len(supers) > 0 {
			super := supers[0]
			supers = supers[1:]
			if seen[super] {
				continue
			}
			seen[super] = true
			if _, ok := s.U.Types[super+"."+head]; ok {
				return super + "." + head
			}
			entry, ok := s.U.Types[super]
			if !ok {
				continue
			}
			for _, e := range entry.T.Extends {
				e = genericTailRe.ReplaceAllString(e, "")
				for _, c := range []string{e, entry.T.PackageOr(headPart(super)) + "." + e, headPart(super) + "." + e} {
					if _, ok := s.U.Types[c]; ok {
						supers = append(supers, c)
						break
					}
				}
			}
		}
	}
	return ""
}

// MappedRow is accessors.mapped_row: the exact mapped row of a type, or its predicted R1 row; nil otherwise.
func MappedRow(u *Universe, typeID string) *Row {
	if row, ok := u.Rows[typeID]; ok {
		return row
	}
	return u.Predicted(typeID)
}

var (
	nullableRe   = regexp.MustCompile(`@(?:[` + `\p{L}\p{N}_` + `.]+\.)?Nullable` + py.After)
	annotationRe = py.Re(`@[\w.]+(\([^)]*\))?\s*`)
)

// StripAnnotations is accessors.strip_annotations: (the type without annotations, whether it says @Nullable).
func StripAnnotations(java string) (string, bool) {
	nullable := nullableRe.MatchString(java)
	return py.Strip(annotationRe.ReplaceAllString(java, "")), nullable
}

// SplitArguments is accessors.split_arguments: top-level comma-separated parts of a generic argument list.
func SplitArguments(text string) []string {
	var parts []string
	depth, start := 0, 0
	for i := 0; i < len(text); i++ {
		switch text[i] {
		case '<':
			depth++
		case '>':
			depth--
		case ',':
			if depth == 0 {
				parts = append(parts, py.Strip(text[start:i]))
				start = i + 1
			}
		}
	}
	parts = append(parts, py.Strip(text[start:]))
	var out []string
	for _, p := range parts {
		if p != "" {
			out = append(out, p)
		}
	}
	return out
}

// Rules is a set of rule ids.
type Rules map[string]bool

// Sorted is sorted(rules, key=lambda r: int(r[1:])).
func (r Rules) Sorted() []string {
	out := make([]string, 0, len(r))
	for k := range r {
		out = append(out, k)
	}
	sort.SliceStable(out, func(i, j int) bool {
		a, _ := strconv.Atoi(out[i][1:])
		b, _ := strconv.Atoi(out[j][1:])
		if a != b {
			return a < b
		}
		return out[i] < out[j]
	})
	return out
}

var wildcardRe = py.Re(`^\?\s+(extends|super)\s+`)

// DType is accessors.d_type: the D spelling of a Java type; adds the rules it applies. `throwables` spells Java's
// Throwable and Exception as D's own (R8).
func DType(java string, nullable bool, scope *Scope, rules Rules, element, throwables bool) (string, error) {
	java, _ = StripAnnotations(java)
	java = py.Strip(wildcardRe.ReplaceAllString(java, ""))
	if java == "?" {
		return "", Unsupportedf("unbounded wildcard")
	}
	if strings.HasSuffix(java, "[]") {
		inner, err := DType(java[:len(java)-2], false, scope, rules, true, throwables)
		if err != nil {
			return "", err
		}
		return inner + "[]", nil
	}
	if d, ok := primitives[java]; ok {
		return d, nil
	}
	if java == "char" {
		if !strings.HasPrefix(scope.Package, "java.") && !strings.HasPrefix(scope.Package, "javax.") {
			return "", Unsupportedf("no rule maps Java char")
		}
		rules["R14"] = true
		return "wchar", nil
	}
	base, arguments, generic := strings.Cut(java, "<")
	var args []string
	if generic && arguments != "" {
		args = SplitArguments(arguments[:len(arguments)-lastRuneLen(arguments)])
	}
	if scope.Params[base] {
		return typeParameterType(base, args)
	}
	if scope.TypeVariables[base] {
		return "", Unsupportedf("type variable %s", base)
	}
	full, err := scope.Resolve(base)
	if err != nil {
		return "", err
	}
	if full == "java.lang.String" {
		if nullable && !element {
			rules["R5"] = true
			return "Nullable!string", nil
		}
		return "string", nil
	}
	if d, ok := boxed[base]; ok && strings.HasPrefix(full, "java.lang.") {
		if element {
			return d, nil
		}
		rules["R5"] = true
		return "Nullable!" + d, nil
	}
	if full == "java.lang.Object" {
		rules["R23"] = true
		return "Any", nil
	}
	if c, ok := collections[full]; ok {
		if len(args) != 1 {
			return "", Unsupportedf("raw %s", base)
		}
		inner, err := DType(args[0], false, scope, rules, true, throwables)
		if err != nil {
			return "", err
		}
		return c + "!(" + inner + ")", nil
	}
	if full == "java.util.Map" {
		if len(args) != 2 {
			return "", Unsupportedf("raw Map")
		}
		key, err := DType(args[0], false, scope, rules, true, throwables)
		if err != nil {
			return "", err
		}
		value, err := DType(args[1], false, scope, rules, true, throwables)
		if err != nil {
			return "", err
		}
		return "Map!(" + key + ", " + value + ")", nil
	}
	if full == "java.util.Optional" {
		if len(args) != 1 {
			return "", Unsupportedf("raw Optional")
		}
		rules["R5"] = true
		inner, err := DType(args[0], false, scope, rules, true, throwables)
		if err != nil {
			return "", err
		}
		return "Optional!(" + inner + ")", nil
	}
	if d, ok := dThrowables[full]; ok && throwables {
		return d, nil
	}
	if full == "java.lang.Class" {
		return "", Unsupportedf("Class<?> needs a plan choice (R4: ClassRef or RuntimeClassRef)")
	}
	if len(args) > 0 {
		return genericReference(full, base, args, nullable, element, scope, rules, throwables)
	}
	row := scopeRow(scope, full)
	if row == nil {
		if category := scope.U.Exclusion(full); category != "" {
			return "", &Unsupported{Msg: "type " + full + " is excluded (" + category + ")", Kind: KindExcluded}
		}
		return "", Unsupportedf("type %s is not mapped to a D symbol", full)
	}
	plan := scope.U.Plans[full]
	if !plan.erased() {
		return "", Unsupportedf("type %s has templated storage", full)
	}
	if err := rawGeneric(scope.U, full, row); err != nil {
		return "", err
	}
	target, name, imported := NestedRef(scope.U, full, row)
	if err := reachGuard(scope, full, imported); err != nil {
		return "", err
	}
	scope.Used.Set(name, imported)
	if nullable && !element && structured[plan.kind()] {
		rules["R5"] = true
		return "Nullable!(" + target + ")", nil
	}
	return target, nil
}

func lastRuneLen(s string) int {
	return len(s) - len(py.Head(s, py.Len(s)-1))
}

// ---- the corpus ----

// Accessor is one trivial getter or setter: (kind, method, field declaration).
type Accessor struct {
	Kind       string
	Method     *Callable
	Field      *Field
	Declarator *Declarator
}

// AccessorsOf is accessors.accessors_of.
func AccessorsOf(decl *TypeDecl) []Accessor {
	type fd struct {
		f *Field
		d *Declarator
	}
	fields := map[string]fd{}
	for _, f := range decl.Fields {
		if has(f.Modifiers, "static") {
			continue
		}
		for i := range f.Declarators {
			fields[f.Declarators[i].Name] = fd{f, &f.Declarators[i]}
		}
	}
	var found []Accessor
	for _, method := range decl.Methods {
		if has(method.Modifiers, "static") || str(method.Body) == "" || str(method.TypeParameters) != "" {
			continue
		}
		body := py.JoinFields(*method.Body)
		params := method.Parameters
		var match []string
		if len(params) == 0 {
			match = getterRe.FindStringSubmatch(body)
		} else if len(params) == 1 {
			match = setterRe.FindStringSubmatch(body)
		}
		if match == nil {
			continue
		}
		field, ok := fields[match[1]]
		if !ok {
			continue
		}
		if len(params) > 0 && (match[2] != params[0].Name || params[0].Variadic) {
			continue
		}
		if len(params) == 0 && str(method.Type) == "void" {
			continue
		}
		kind := "getter"
		if len(params) > 0 {
			kind = "setter"
		}
		found = append(found, Accessor{kind, method, field.f, field.d})
	}
	return found
}

// Signature is a method's element id after the type id, as the manifest (`flint api extract`) spells it:
// `name(ErasedType,...)` with array dimensions and varargs kept, so `update(byte)` and `update(byte[])` differ.
func Signature(method *Callable) string {
	return method.Name + "(" + parameterTypes(method.Parameters) + ")"
}

// parameterTypes are a parameter list's erased types as element ids spell them: generics and annotations dropped,
// `[]` and `...` kept.
func parameterTypes(params []Param) string {
	parts := make([]string, len(params))
	for i, p := range params {
		parts[i] = SignatureType(p.TypeText())
		if p.Variadic {
			parts[i] += "..."
		}
	}
	return strings.Join(parts, ",")
}

// SignatureType is one parameter type as an element id spells it: EraseType, keeping array dimensions and
// varargs.
func SignatureType(text string) string {
	text = eraseAnnotationRe.ReplaceAllString(text, "")
	suffix := ""
	for {
		trimmed := strings.TrimSpace(text)
		switch {
		case strings.HasSuffix(trimmed, "[]"):
			suffix = "[]" + suffix
			text = trimmed[:len(trimmed)-2]
			continue
		case strings.HasSuffix(trimmed, "..."):
			suffix = "..." + suffix
			text = trimmed[:len(trimmed)-3]
			continue
		}
		break
	}
	return EraseType(text) + suffix
}

var (
	eraseAnnotationRe = py.Re(`@[\w.]+(\([^)]*\))?\s*`)
	eraseArgumentsRe  = regexp.MustCompile(`<[^<>]*>`)
)

// EraseType is api_differences.erase_type: a Java type reduced to its simple (or Outer.Inner) name.
func EraseType(text string) string {
	text = eraseAnnotationRe.ReplaceAllString(text, "")
	for strings.Contains(text, "<") {
		next := eraseArgumentsRe.ReplaceAllString(text, "")
		if next == text {
			break // Python loops forever here; nothing pinned reaches it
		}
		text = next
	}
	text = py.Strip(strings.ReplaceAll(strings.ReplaceAll(text, "...", ""), "[]", ""))
	if text == "" {
		return ""
	}
	parts := strings.Split(text, " ")
	return parts[len(parts)-1]
}

var genericTailRe = regexp.MustCompile(`<.*`)

// ParentOf is accessors.parent_of: the Java superclass's type id, from the pinned manifests.
func ParentOf(u *Universe, typeID string) string {
	entry, ok := u.Types[typeID]
	if !ok {
		return ""
	}
	var extends []string
	for _, e := range entry.T.Extends {
		if e != "Object" {
			extends = append(extends, e)
		}
	}
	if len(extends) == 0 || entry.T.Kind != "class" {
		return ""
	}
	name := genericTailRe.ReplaceAllString(extends[0], "")
	pkg := entry.T.PackageOr(headPart(typeID))
	if _, ok := u.Types[pkg+"."+name]; ok {
		return pkg + "." + name
	}
	if _, ok := u.Types[name]; ok {
		return name
	}
	var found []string
	for _, f := range u.BySimple[lastPart(name)] {
		if strings.HasSuffix(f, "."+name) {
			found = append(found, f)
		}
	}
	if len(found) == 1 {
		return found[0]
	}
	return ""
}

// Overrides is accessors.overrides: whether a superclass declares the same non-private instance method.
func Overrides(u *Universe, typeID, sig string) bool {
	seen := map[string]bool{}
	parent := ParentOf(u, typeID)
	for parent != "" && !seen[parent] {
		seen[parent] = true
		for _, m := range u.Types[parent].T.Members {
			vis := str(m.Visibility)
			if m.Kind == "method" && m.Signature != nil && *m.Signature == sig &&
				(vis == "public" || vis == "protected" || vis == "package") && !has(m.Modifiers, "static") {
				return true
			}
		}
		parent = ParentOf(u, parent)
	}
	return false
}

// ThrowableChainDeclares answers, for a Throwable whose D base facts are unknown (its base is generated in the same
// batch), whether the D base chain will declare a method Java inherits: druntime's Throwable, Exception and Error
// declare none of Java's (getMessage, getCause, getLocalizedMessage), so the chain declares it only where a Flint class
// below them does: every landed Flint exception keeps Java's getMessage, getCause and initCause (RuntimeException,
// IOException, Error_), and a class of the batch declares what its Java declaration has. known is false when the
// chain leaves the pinned types.
func ThrowableChainDeclares(u *Universe, typeID, sig string) (declared, known bool) {
	seen := map[string]bool{}
	for parent := ParentOf(u, typeID); parent != "" && !seen[parent]; parent = ParentOf(u, parent) {
		seen[parent] = true
		if _, druntime := dThrowables[parent]; druntime {
			return false, true
		}
		if row := u.Rows[parent]; row != nil && (row.Status == "ported" || row.Status == "adapted") {
			// a landed Flint exception keeps Java's getMessage, getCause and initCause (flint.java.lang's
			// convention, R8): its D class or one below druntime's declares them
			return true, true
		}
		for _, m := range u.Types[parent].T.Members {
			if m.Kind == "method" && m.Signature != nil && *m.Signature == sig && !has(m.Modifiers, "static") {
				return true, true // generated in the batch with it
			}
		}
	}
	return false, false
}

// ---- derivation ----

// AccessorItem is what accessors.derive reads of one accessor.
type AccessorItem struct {
	Accessor
	TypeID      string // the job's type
	Scope       *Scope
	Class       *TypeDecl
	BaseMembers map[string]bool
}

// DerivedAccessor is accessors.derive's result.
type DerivedAccessor struct {
	Text, SafeText, Name string
	Arity                int
	Status               string
	Rules                []string
}

func annotated(list []Annotation, name string) bool {
	for _, a := range list {
		if a.Name == name {
			return true
		}
	}
	return false
}

// DeriveAccessor is accessors.derive for one accessor; a type with no plan entry takes defaultPlan when given.
func DeriveAccessor(item *AccessorItem, u *Universe, defaultPlan *Plan) (*DerivedAccessor, error) {
	method, scope := item.Method, item.Scope
	plan, ok := u.Plans[item.TypeID]
	if !ok {
		plan = defaultPlan
	}
	if plan == nil {
		return nil, Unsupportedf("the type has no port plan entry")
	}
	if !plan.erased() {
		return nil, Unsupportedf("the type has templated storage")
	}
	rules := Rules{}
	name := DName(method.Name)
	if name != method.Name {
		rules["R19"] = true
	}
	visibility := ""
	for _, v := range []string{"public", "protected"} {
		if has(method.Modifiers, v) {
			visibility = v
			break
		}
	}
	if visibility == "" {
		return nil, Unsupportedf("package-private or private accessor")
	}
	methodNullable := annotated(method.Annotations, "Nullable")
	_, typeNullable := StripAnnotations(str(item.Field.Type))
	fieldNullable := annotated(item.Field.Annotations, "Nullable") || typeNullable
	for _, a := range method.Annotations {
		if a.Name != "Override" && a.Name != "Nullable" && a.Name != "SuppressWarnings" {
			return nil, Unsupportedf("annotation @%s", a.Name)
		}
	}
	prefix := []string{visibility}
	javaOverride := annotated(method.Annotations, "Override")
	if !structured[plan.kind()] && (Overrides(u, item.TypeID, Signature(method)) ||
		(javaOverride && item.BaseMembers[name])) {
		prefix = append(prefix, "override")
	}
	if has(method.Modifiers, "final") && plan.kind() != "final class" && plan.kind() != "struct" {
		prefix = append(prefix, "final")
	}
	var attributes []string
	if plan.Accessors != nil {
		attributes = append(attributes, (*plan.Accessors)[item.Kind]...)
	}
	jdkDefault := plan.Accessors == nil && item.Kind == "getter" && !structured[plan.kind()] && IsJDK(u, item.TypeID)
	if jdkDefault {
		attributes = append([]string(nil), jdkGetter...)
	}
	field := DName(item.Declarator.Name)
	for _, m := range item.Class.Methods {
		if DName(m.Name) == field {
			field += "_" // D can't declare a field and a method with one name (R24's private `name_`)
			break
		}
	}
	var head, body string
	if item.Kind == "getter" {
		dtype, err := DType(str(method.Type)+str(method.Dimensions), methodNullable || fieldNullable, scope, rules,
			false, false)
		if err != nil {
			return nil, err
		}
		head = strings.Join(prefix, " ") + " " + dtype + " " + name + "()"
		body = "return this." + field + ";"
		if jdkDefault && !constReturnable(dtype) {
			attributes = dropConst(attributes) // a const getter can't return a mutable class or array field
		}
	} else {
		parameter := method.Parameters[0]
		nullable := annotated(parameter.Annotations, "Nullable") || fieldNullable
		for _, a := range parameter.Annotations {
			if a.Name != "Nullable" {
				return nil, Unsupportedf("parameter annotation @%s", a.Name)
			}
		}
		dtype, err := DType(parameter.TypeText(), nullable, scope, rules, false, false)
		if err != nil {
			return nil, err
		}
		pname := DName(parameter.Name)
		head = strings.Join(prefix, " ") + " void " + name + "(" + dtype + " " + pname + ")"
		body = "this." + field + " = " + pname + ";"
	}
	suffix := ""
	if len(attributes) > 0 {
		suffix = " " + strings.Join(attributes, " ")
	}
	sorted := rules.Sorted()
	status := "ported"
	if len(sorted) > 0 {
		status = "adapted"
	}
	return &DerivedAccessor{
		Text:     head + suffix + "\n{\n    " + body + "\n}",
		SafeText: head + suffix + "\n{\n    assert(0);\n}",
		Name:     name, Arity: len(method.Parameters), Status: status, Rules: sorted,
	}, nil
}

// Indented is accessors.indented: every line after the first gets `indent` unless it is empty.
func Indented(text, indent string) string {
	lines := strings.Split(text, "\n")
	for i := 1; i < len(lines); i++ {
		if lines[i] != "" {
			lines[i] = indent + lines[i]
		}
	}
	return strings.Join(lines, "\n")
}

var (
	firstErrorSkip = regexp.MustCompile(`CTFE failed|template instance|error instantiating`)
	firstErrorHead = py.Re(`^\S+?\(\d+(,\d+)?\): `)
)

// FirstError is accessors.first_error.
func FirstError(diagnostics string) string {
	var errors []string
	lines := py.SplitLines(diagnostics, false)
	for _, line := range lines {
		if strings.Contains(line, "Error:") && !firstErrorSkip.MatchString(line) {
			errors = append(errors, py.Strip(line))
		}
	}
	if len(errors) == 0 {
		for _, line := range lines {
			if strings.Contains(line, "Error:") {
				errors = append(errors, py.Strip(line))
			}
		}
	}
	if len(errors) == 0 {
		return py.Tail(diagnostics, 300)
	}
	return py.Head(firstErrorHead.ReplaceAllString(errors[0], ""), 300)
}
