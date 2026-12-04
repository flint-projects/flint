// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package analysis

import (
	"strings"
)

// Signatures: FIR types are JVM generic signatures with FIR's additions (N, &A&B, |A|B, !*, !+X, !-X). The analysis
// is type-based over erased types (JVMS 4.3.2 descriptors), as javac's checkcasts make the erased static type of
// every value hold at run time. Generic signatures matter only for overriding (JLS 8.4.8.1), where a subclass's
// method overrides a generic supertype's once the supertype's type arguments are substituted.

// sig is a parsed signature.
type sig struct {
	kind  byte // 'P' primitive (and V), '[' array, 'L' class, 'T' type variable, '*' unbounded, '+', '-', 'N' null
	name  string
	elem  *sig // array element, wildcard bound, intersection's first bound
	args  []*sig
	outer *sig
}

type sigParser struct {
	s string
	i int
}

// parseSig parses a signature; a form it can't read is java.lang.Object (sound: the widest erased type).
func parseSig(s string) *sig {
	p := &sigParser{s: s}
	t := p.typ()
	if t == nil || p.i != len(s) {
		return &sig{kind: 'L', name: "java/lang/Object"}
	}
	return t
}

func (p *sigParser) typ() *sig {
	if p.i >= len(p.s) {
		return nil
	}
	c := p.s[p.i]
	switch c {
	case 'Z', 'B', 'S', 'C', 'I', 'J', 'F', 'D', 'V':
		p.i++
		return &sig{kind: 'P', name: string(c)}
	case 'N':
		p.i++
		return &sig{kind: 'N'}
	case '[':
		p.i++
		e := p.typ()
		if e == nil {
			return nil
		}
		return &sig{kind: '[', elem: e}
	case 'T':
		j := strings.IndexByte(p.s[p.i:], ';')
		if j < 0 {
			return nil
		}
		t := &sig{kind: 'T', name: p.s[p.i+1 : p.i+j]}
		p.i += j + 1
		return t
	case '*':
		p.i++
		return &sig{kind: '*'}
	case '+', '-':
		p.i++
		b := p.typ()
		if b == nil {
			return nil
		}
		return &sig{kind: c, elem: b}
	case '!':
		p.i++ // a captured wildcard reads as its wildcard
		return p.typ()
	case '&', '|':
		// an intersection or union: erases to its first member (JLS 4.6), which the analysis treats as the declared type
		p.i++
		first := p.typ()
		for p.i < len(p.s) && (p.s[p.i] == c) {
			p.i++
			if p.typ() == nil {
				return nil
			}
		}
		if c == '|' {
			return &sig{kind: 'L', name: "java/lang/Throwable"} // a multi-catch: the members' common supertype
		}
		return first
	case 'L':
		p.i++
		var t *sig
		for {
			start := p.i
			for p.i < len(p.s) && p.s[p.i] != ';' && p.s[p.i] != '<' && p.s[p.i] != '.' {
				p.i++
			}
			name := p.s[start:p.i]
			cur := &sig{kind: 'L', name: name, outer: t}
			if t != nil {
				cur.name = t.name + "$" + name
			}
			if p.i < len(p.s) && p.s[p.i] == '<' {
				p.i++
				for p.i < len(p.s) && p.s[p.i] != '>' {
					a := p.typ()
					if a == nil {
						return nil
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
			return nil
		}
		p.i++
		return t
	}
	return nil
}

// bounds maps a type variable's name to its first bound's signature, innermost scope first.
type bounds []map[string]string

func (b bounds) lookup(name string) (string, bool) {
	for i := len(b) - 1; i >= 0; i-- {
		if s, ok := b[i][name]; ok {
			return s, true
		}
	}
	return "", false
}

// erase is the JVM descriptor of a parsed signature under the type variables' bounds.
func (t *sig) erase(b bounds) string {
	return t.eraseDepth(b, 0)
}

func (t *sig) eraseDepth(b bounds, depth int) string {
	if depth > 16 {
		return "Ljava/lang/Object;"
	}
	switch t.kind {
	case 'P':
		return t.name
	case 'N', '*', '-':
		return "Ljava/lang/Object;"
	case '+':
		return t.elem.eraseDepth(b, depth+1)
	case '[':
		return "[" + t.elem.eraseDepth(b, depth+1)
	case 'T':
		if s, ok := b.lookup(t.name); ok && s != "" {
			return parseSig(s).eraseDepth(b, depth+1)
		}
		return "Ljava/lang/Object;"
	}
	return "L" + t.name + ";"
}

// eraseSig erases a signature string.
func eraseSig(s string, b bounds) string {
	if s == "" {
		return ""
	}
	return parseSig(s).erase(b)
}

// subst replaces type variables by the signatures vars maps them to (a raw or unknown view leaves them alone).
func (t *sig) subst(vars map[string]*sig) *sig {
	if t == nil || len(vars) == 0 {
		return t
	}
	switch t.kind {
	case 'T':
		if r, ok := vars[t.name]; ok {
			return r
		}
		return t
	case '[', '+', '-':
		return &sig{kind: t.kind, elem: t.elem.subst(vars)}
	case 'L':
		if len(t.args) == 0 && t.outer == nil {
			return t
		}
		out := &sig{kind: 'L', name: t.name, outer: t.outer.subst(vars)}
		for _, a := range t.args {
			out.args = append(out.args, a.subst(vars))
		}
		return out
	}
	return t
}

// isRef reports whether a descriptor is a reference type.
func isRef(desc string) bool { return desc != "" && (desc[0] == 'L' || desc[0] == '[') }

// descBinary is a class descriptor's binary name (java/util/Map$Entry → java.util.Map$Entry).
func descBinary(desc string) string {
	return strings.ReplaceAll(strings.TrimSuffix(strings.TrimPrefix(desc, "L"), ";"), "/", ".")
}

// primKeywords are the Java keywords of the primitive descriptors (JVMS 4.3.2), for array type names.
func primKeyword(c byte) string {
	switch c {
	case 'Z':
		return "boolean"
	case 'B':
		return "byte"
	case 'S':
		return "short"
	case 'C':
		return "char"
	case 'I':
		return "int"
	case 'J':
		return "long"
	case 'F':
		return "float"
	case 'D':
		return "double"
	}
	return "void"
}

// descSym is the analysis's type symbol of a descriptor: T:<binary name> for a class, T:<element>[] for an array.
func descSym(desc string) string {
	if desc == "" {
		return ""
	}
	if desc[0] == '[' {
		inner := desc[1:]
		if len(inner) == 1 {
			return "T:" + primKeyword(inner[0]) + "[]"
		}
		return descSym(inner) + "[]"
	}
	if desc[0] == 'L' {
		return "T:" + descBinary(desc)
	}
	return ""
}

// splitMethod splits M:owner.name(desc)ret.
func splitMethod(sym string) (owner, name, params, ret string) {
	s := strings.TrimPrefix(sym, "M:")
	open := strings.IndexByte(s, '(')
	if open < 0 {
		return "", s, "", ""
	}
	head := s[:open]
	dot := strings.LastIndexByte(head, '.')
	if dot < 0 {
		return "", head, "", ""
	}
	close := strings.IndexByte(s[open:], ')')
	if close < 0 {
		return head[:dot], head[dot+1:], "", ""
	}
	return head[:dot], head[dot+1:], s[open : open+close+1], s[open+close+1:]
}

// splitField splits F:owner.name:desc.
func splitField(sym string) (owner, name, desc string) {
	s := strings.TrimPrefix(sym, "F:")
	colon := strings.LastIndexByte(s, ':')
	if colon < 0 {
		return "", s, ""
	}
	head := s[:colon]
	dot := strings.LastIndexByte(head, '.')
	if dot < 0 {
		return "", head, s[colon+1:]
	}
	return head[:dot], head[dot+1:], s[colon+1:]
}

// descParams splits a parameter descriptor "(...)" into one descriptor per parameter.
func descParams(params string) []string {
	s := strings.TrimSuffix(strings.TrimPrefix(params, "("), ")")
	var out []string
	for i := 0; i < len(s); {
		j := i
		for j < len(s) && s[j] == '[' {
			j++
		}
		if j < len(s) && s[j] == 'L' {
			k := strings.IndexByte(s[j:], ';')
			if k < 0 {
				return out
			}
			j += k
		}
		out = append(out, s[i:j+1])
		i = j + 1
	}
	return out
}
