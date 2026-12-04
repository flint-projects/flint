// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"fmt"
	"regexp"
	"strings"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/tables"
)

// The types pass's spelling (L4): a Java type, as javac resolved it (a JVM generic signature), in D. The rules are
// the type map's (api/compiler/type-map.json: R5, R10, R14, R23, R4's refusal, R8's druntime throwables), the mapping
// rows' D symbols (R1, with R13's nested spelling), and R27's references: a type parameter of the type (or of a
// member template) by its name, a mapped generic type as its template instance, an unbounded wildcard as the type
// parameter's bound. A form without a rule is a refusal with the porter's wording, so a pending member reads the same.

// sigType is a parsed signature.
type sigType struct {
	kind  byte // 'P' primitive, '[' array, 'L' class, 'T' type variable, '*' unbounded, '+' extends, '-' super
	name  string
	elem  *sigType // array element, wildcard bound
	args  []*sigType
	outer *sigType // a member type of a parameterized type: its enclosing class type
}

// parseSig parses a FIR type signature.
func parseSig(sig string) (*sigType, error) {
	p := &sigParser{s: sig}
	t, err := p.typ()
	if err != nil {
		return nil, err
	}
	if p.i != len(sig) {
		return nil, fmt.Errorf("signature %q: trailing text", sig)
	}
	return t, nil
}

type sigParser struct {
	s string
	i int
}

func (p *sigParser) typ() (*sigType, error) {
	if p.i >= len(p.s) {
		return nil, fmt.Errorf("signature %q: truncated", p.s)
	}
	c := p.s[p.i]
	switch c {
	case 'Z', 'B', 'S', 'C', 'I', 'J', 'F', 'D', 'V':
		p.i++
		return &sigType{kind: 'P', name: string(c)}, nil
	case '[':
		p.i++
		e, err := p.typ()
		if err != nil {
			return nil, err
		}
		return &sigType{kind: '[', elem: e}, nil
	case 'T':
		j := strings.IndexByte(p.s[p.i:], ';')
		if j < 0 {
			return nil, fmt.Errorf("signature %q: type variable", p.s)
		}
		t := &sigType{kind: 'T', name: p.s[p.i+1 : p.i+j]}
		p.i += j + 1
		return t, nil
	case '*':
		p.i++
		return &sigType{kind: '*'}, nil
	case '+', '-':
		p.i++
		b, err := p.typ()
		if err != nil {
			return nil, err
		}
		return &sigType{kind: c, elem: b}, nil
	case '!':
		p.i++ // a captured wildcard spells as its wildcard
		return p.typ()
	case 'L':
		p.i++
		var t *sigType
		for {
			start := p.i
			for p.i < len(p.s) && p.s[p.i] != ';' && p.s[p.i] != '<' && p.s[p.i] != '.' {
				p.i++
			}
			name := strings.ReplaceAll(p.s[start:p.i], "/", ".")
			cur := &sigType{kind: 'L', name: name, outer: t}
			if t != nil {
				cur.name = t.name + "$" + name
			}
			if p.i < len(p.s) && p.s[p.i] == '<' {
				p.i++
				for p.i < len(p.s) && p.s[p.i] != '>' {
					a, err := p.typ()
					if err != nil {
						return nil, err
					}
					cur.args = append(cur.args, a)
				}
				p.i++
			}
			t = cur
			if p.i < len(p.s) && p.s[p.i] == '.' {
				p.i++
				continue
			}
			break
		}
		if p.i >= len(p.s) || p.s[p.i] != ';' {
			return nil, fmt.Errorf("signature %q: class type", p.s)
		}
		p.i++
		return t, nil
	}
	return nil, fmt.Errorf("signature %q: unknown form at %d", p.s, p.i)
}

// canonicalOf is a binary type name's canonical (source) spelling.
func canonicalOf(binary string) string { return strings.ReplaceAll(binary, "$", ".") }

// headOf and lastOf split a dotted name at its last dot.
func headOf(s string) string {
	if i := strings.LastIndex(s, "."); i >= 0 {
		return s[:i]
	}
	return s
}

func lastOf(s string) string { return s[strings.LastIndex(s, ".")+1:] }

// javaKeyword is a primitive descriptor's Java keyword.
func javaKeyword(desc string) string {
	if k, ok := jprims[desc]; ok {
		return k
	}
	return "void"
}

// spelling is the context one declaration's types are spelled in.
type spelling struct {
	in      DeclInputs
	pkg     string          // the declaring type's Java package (R14's scope)
	params  map[string]bool // R27: the type's own type parameters and a member template's
	outer   map[string]bool // an enclosing type's type parameters (refused: R13 hoists nested types)
	self    string          // the declaring type's ID
	selfD   string          // its D symbol (a type may always name itself)
	rules   map[string]bool // rules the spellings apply (the row's)
	imports map[string]string
}

// declRefusal is a declaration form without a rule: the porter's wording, and the slice a later rule belongs to.
type declRefusal struct {
	msg   string
	slice string
}

func (r *declRefusal) Error() string { return r.msg }

func refuseDecl(format string, args ...any) *declRefusal {
	return &declRefusal{msg: fmt.Sprintf(format, args...), slice: "B3"}
}

func (s *spelling) addRules(ids []string) {
	for _, id := range ids {
		s.rules[id] = true
	}
}

func (s *spelling) use(name, symbol string) {
	if s.imports != nil {
		s.imports[name] = symbol
	}
}

// Binder is the whole-library compile's per-module name table: Bind reports whether a module (the one the type self
// is declared in) may bind a simple name to a symbol, which it then does; false when the name already denotes
// another symbol there (the module's own type of that name, or another import).
type Binder interface {
	Bind(self, name, symbol string) bool
}

// bind records a reference's import and returns its spelling: in the whole-library compile, a name the module
// already binds to another symbol is spelled through its module, statically imported (`#module`).
func (s *spelling) bind(target, name, symbol string) string {
	if b, ok := s.in.(Binder); ok && Library(s.in) && !b.Bind(s.self, name, symbol) {
		module := headOf(symbol)
		s.use("#"+module, module)
		return module + "." + target
	}
	s.use(name, symbol)
	return target
}

// typeD spells a signature: nullable is an R5 @Nullable declaration, element a collection element or array
// component, throwables spells Java's Throwable and Exception as druntime's (R8).
func (s *spelling) typeD(sig string, nullable, element, throwables bool) (string, error) {
	t, err := parseSig(sig)
	if err != nil {
		return "", refuseDecl("%v", err)
	}
	return s.spell(t, nullable, element, throwables)
}

func (s *spelling) spell(t *sigType, nullable, element, throwables bool) (string, error) {
	switch t.kind {
	case '[':
		inner, err := s.spell(t.elem, false, true, throwables)
		if err != nil {
			return "", err
		}
		return inner + "[]", nil
	case 'P':
		row := tables.Primitive(javaKeyword(t.name))
		if row == nil {
			return "void", nil
		}
		if !row.InScope(s.pkg) {
			return "", refuseDecl("%s", row.Outside)
		}
		s.addRules(row.Rules)
		return row.D, nil
	case '+', '-':
		return s.spell(t.elem, nullable, element, throwables) // DType reads `? extends B` and `? super B` as B
	case '*':
		return "", refuseDecl("unbounded wildcard")
	case 'T':
		if s.params[t.name] {
			return body.DName(t.name), nil
		}
		if s.outer[t.name] {
			return "", refuseDecl("type variable %s", t.name)
		}
		return "", refuseDecl("type %s does not resolve to a pinned type", t.name)
	}
	full := canonicalOf(t.name)
	base := lastOf(full)
	if row := tables.Type(full); row != nil && !(Library(s.in) && libraryYields(full, row)) {
		if d, ok, err := s.mapped(row, base, t.args, nullable, element, throwables); ok || err != nil {
			return d, err
		}
	}
	info := s.in.Type(full)
	if len(t.args) > 0 {
		return s.generic(full, base, info, t.args, nullable, element, throwables)
	}
	d := s.rowD(full, info)
	if d == "" {
		if info != nil && info.Excluded != "" {
			return "", refuseDecl("type %s is excluded (%s)", full, info.Excluded)
		}
		return "", refuseDecl("type %s is not mapped to a D symbol", full)
	}
	if info != nil && info.Templated {
		return "", refuseDecl("type %s has templated storage", full)
	}
	if info != nil && len(info.Params) > 0 && full != s.self {
		if len(info.Arity) == 2 && info.Arity[1] != 0 {
			return "", refuseDecl("raw generic type %s", full)
		}
	}
	target, name, symbol := s.nestedRef(full, d)
	target = s.bind(target, name, symbol)
	if nullable && !element && info != nil && tables.ValueKind(info.Kind) {
		spelled, added := tables.NullableValue(target)
		s.addRules(added)
		return spelled, nil
	}
	return target, nil
}

// rowD is a type's row D symbol, or the declaring type's own.
func (s *spelling) rowD(full string, info *TypeInfo) string {
	if info != nil && info.D != "" {
		return info.D
	}
	if full == s.self {
		return s.selfD
	}
	return ""
}

// mapped spells a type the type map lists; ok is false when the row leaves the type to its mapping row.
func (s *spelling) mapped(row *tables.TypeRow, base string, args []*sigType, nullable, element,
	throwables bool) (string, bool, error) {
	switch {
	case row.Druntime != "":
		return row.Druntime, throwables || Library(s.in), nil
	case row.Refuse != "":
		return "", true, refuseDecl("%s", row.Refuse)
	case row.Arity > 0:
		if len(args) != row.Arity {
			return "", true, refuseDecl("%s", row.RawError(base))
		}
		s.addRules(row.Rules)
		inner := make([]string, len(args))
		for i, a := range args {
			d, err := s.spell(a, false, true, throwables)
			if err != nil {
				return "", true, err
			}
			inner[i] = d
		}
		return row.Instantiate(inner), true, nil
	case row.D == "":
		return "", false, nil
	case element && row.Element != nil:
		s.addRules(row.Element.Rules)
		return row.Element.D, true, nil
	case nullable && !element && row.Nullable != nil:
		s.addRules(row.Nullable.Rules)
		return row.Nullable.D, true, nil
	}
	s.addRules(row.Rules)
	return row.D, true, nil
}

var singleToken = regexp.MustCompile(`^[A-Za-z_][A-Za-z0-9_]*$`)

// templateArgs spells a template instance's arguments as the hand ports do: `!T` for one token, else `!(A, B)`.
func templateArgs(args []string) string {
	if len(args) == 1 && singleToken.MatchString(args[0]) {
		return "!" + args[0]
	}
	return "!(" + strings.Join(args, ", ") + ")"
}

// generic is R27's reference to a mapped generic type: its D template instance.
func (s *spelling) generic(full, base string, info *TypeInfo, args []*sigType, nullable, element,
	throwables bool) (string, error) {
	d := s.rowD(full, info)
	if d == "" {
		if info != nil && info.Excluded != "" {
			return "", refuseDecl("type %s is excluded (%s)", full, info.Excluded)
		}
		return "", refuseDecl("type %s is not mapped to a D symbol", full)
	}
	if info != nil && info.Templated {
		return "", refuseDecl("type %s has templated storage", full)
	}
	if info != nil && len(info.Arity) == 2 {
		lo, hi := info.Arity[0], info.Arity[1]
		if hi == 0 {
			return "", refuseDecl("generic type %s<...>: %s is not a D template", base, d)
		}
		if len(args) < lo || (hi >= 0 && len(args) > hi) {
			return "", refuseDecl("generic type %s<...>: %s takes %s template arguments, not %d", base, d,
				arityText(lo, hi), len(args))
		}
	}
	var params []TypeParamInfo
	if info != nil {
		params = info.Params
	}
	dargs := make([]string, len(args))
	for i, a := range args {
		if a.kind == '*' {
			w, err := s.wildcardBound(full, params, i)
			if err != nil {
				return "", err
			}
			dargs[i] = w
			continue
		}
		w, err := s.spell(a, false, true, throwables)
		if err != nil {
			return "", err
		}
		dargs[i] = w
	}
	target, name, symbol := s.nestedRef(full, d)
	if Library(s.in) {
		target = s.bind(target, name, symbol)
	} else if !rulebookImport(name, symbol) {
		s.use(name, symbol)
	}
	text := target + templateArgs(dargs)
	if nullable && !element && info != nil && tables.ValueKind(info.Kind) {
		spelled, added := tables.NullableValue(text)
		s.addRules(added)
		return spelled, nil
	}
	return text, nil
}

func arityText(lo, hi int) string {
	switch {
	case hi < 0:
		return fmt.Sprintf("at least %d", lo)
	case lo == hi:
		return fmt.Sprint(lo)
	}
	return fmt.Sprintf("%d to %d", lo, hi)
}

// wildcardBound is the D type an unbounded wildcard argument stands for (R27): the parameter's bound, or Object.
func (s *spelling) wildcardBound(generic string, params []TypeParamInfo, i int) (string, error) {
	if i >= len(params) {
		return "", refuseDecl("unbounded wildcard")
	}
	bound := params[i].Bound
	if Library(s.in) && (bound == "" || bound == "java.lang.Object" || bound == "Object") {
		bound = "java.lang.Object" // the compiled root class (ADR-038 decision 2)
	} else if bound == "" || bound == "java.lang.Object" || bound == "Object" {
		s.rules["R27"] = true
		return "Object", nil
	}
	if strings.Contains(bound, "<") {
		return "", refuseDecl("unbounded wildcard over a generic bound %s", bound)
	}
	if d := tables.Druntime(bound); d != "" {
		s.rules["R27"] = true
		return d, nil
	}
	info := s.in.Type(bound)
	if info == nil {
		return "", refuseDecl("unbounded wildcard: bound %s does not resolve to a pinned type", bound)
	}
	if len(info.Params) > 0 {
		return "", refuseDecl("unbounded wildcard over a generic bound %s", bound)
	}
	if info.D == "" {
		return "", refuseDecl("type %s is not mapped to a D symbol", bound)
	}
	if info.Templated {
		return "", refuseDecl("type %s has templated storage", bound)
	}
	s.rules["R27"] = true
	target, name, symbol := s.nestedRef(bound, info.D)
	if Library(s.in) {
		target = s.bind(target, name, symbol)
	} else if !rulebookImport(name, symbol) {
		s.use(name, symbol)
	}
	return target, nil
}

// libraryYields reports whether a type-map row yields to the whole-library compile's own declaration: the library
// types (List, Set, Collection, Map, Optional, rows with an arity), and, under ADR-038's decision 2, Java's Object
// (the compiled root class) and the boxes (compiled classes, R5 for compiled code).
func libraryYields(full string, row *tables.TypeRow) bool {
	return row.Arity > 0 || full == "java.lang.Object" || boxes["L"+strings.ReplaceAll(full, ".", "/")+";"] != ""
}

// Library reports whether the declaration inputs are the whole-library compile's (ADR-038): the type map's library
// types (List, Set, Collection, Map, Optional, the rows with an arity) yield to the compiler's own declarations, which
// are imported like any other type.
func Library(in DeclInputs) bool {
	lib, ok := in.(interface{ Library() bool })
	return ok && lib.Library()
}

// rulebookImport reports whether the rulebook import pass already imports a D name from that module (List, Set,
// Collection, Map, Optional from flint.java.util), which a reference must not import twice.
func rulebookImport(name, symbol string) bool {
	for _, entry := range tables.RulebookImports() {
		if entry[0] == name && entry[1] == headOf(symbol) {
			return true
		}
	}
	return false
}

// nestedRef spells a mapped type and names its import (R13): a nested type whose D symbol sits inside its mapped
// outer type's is spelled through the outer type and imports the outermost one; any other is its last name.
func (s *spelling) nestedRef(full, d string) (spelled, name, symbol string) {
	if outer := headOf(full); outer != full && strings.Contains(full, ".") {
		if info := s.in.Type(outer); info != nil {
			od := s.rowD(outer, info)
			if od != "" && strings.HasPrefix(d, od+".") {
				spelled, name, symbol := s.nestedRef(outer, od)
				return spelled + "." + lastOf(d), name, symbol
			}
		}
	}
	return lastOf(d), lastOf(d), d
}
