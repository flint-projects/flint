// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"fmt"
	"strings"
)

// FIR types are JVM generic signatures (JVMS 4.7.9.1): I, J, Z, Ljava/lang/String;, Ljava/util/List<TE;>;, [I, TT;
// and the type arguments *, +X and -X. FIR adds N (the null type), &A&B (an intersection), |A|B (a union, of a
// multi-catch parameter) and !*, !+X, !-X (a captured wildcard, as an expression's type).

var primSig = map[string]string{"boolean": "Z", "byte": "B", "short": "S", "char": "C", "int": "I", "long": "J",
	"float": "F", "double": "D", "void": "V"}

// Prim is the primitive type a signature names ("" when it names none): I -> int.
func Prim(sig string) string {
	for k, v := range primSig {
		if v == sig && k != "void" {
			return k
		}
	}
	return ""
}

// typeText converts flint.jtree/1's type notation (java.util.List<java.lang.String>, int[], ? extends T, A&B, A|B,
// capture extends B) to FIR signatures. binary maps a corpus type's canonical name to its binary name
// (sample.Sample.Inner -> sample.Sample$Inner); a name it lacks is taken as its own binary name, so a nested type
// outside the corpus is spelled wrong until jtree records binary names (B1). It reports each class it names.
type typeText struct {
	binary func(canonical string) string
	seen   func(binaryName string)
}

// sig converts one type.
func (tt typeText) sig(t string) (string, error) {
	p := &typeParser{s: strings.TrimSpace(t), tt: tt}
	out, err := p.typ()
	if err != nil {
		return "", fmt.Errorf("type %q: %w", t, err)
	}
	if p.i != len(p.s) {
		return "", fmt.Errorf("type %q: trailing text at %d", t, p.i)
	}
	return out, nil
}

type typeParser struct {
	s  string
	i  int
	tt typeText
}

func (p *typeParser) peek(prefix string) bool { return strings.HasPrefix(p.s[p.i:], prefix) }

func (p *typeParser) eat(prefix string) bool {
	if p.peek(prefix) {
		p.i += len(prefix)
		return true
	}
	return false
}

// typ is a whole type: an intersection or union of array types.
func (p *typeParser) typ() (string, error) {
	first, err := p.array()
	if err != nil {
		return "", err
	}
	for _, sep := range []string{"&", "|"} {
		if !p.peek(sep) {
			continue
		}
		out := sep + first
		for p.eat(sep) {
			next, err := p.array()
			if err != nil {
				return "", err
			}
			out += sep + next
		}
		return out, nil
	}
	return first, nil
}

func (p *typeParser) array() (string, error) {
	base, err := p.base()
	if err != nil {
		return "", err
	}
	for p.eat("[]") {
		base = "[" + base
	}
	return base, nil
}

func (p *typeParser) ident() string {
	start := p.i
	for p.i < len(p.s) {
		c := p.s[p.i]
		if c == '.' || c == '<' || c == '>' || c == ',' || c == '[' || c == '&' || c == '|' || c == ' ' {
			break
		}
		p.i++
	}
	return p.s[start:p.i]
}

func (p *typeParser) base() (string, error) {
	switch {
	case p.eat("? extends "):
		t, err := p.array()
		return "+" + t, err
	case p.eat("? super "):
		t, err := p.array()
		return "-" + t, err
	case p.eat("?"):
		return "*", nil
	case p.eat("capture extends "):
		t, err := p.array()
		return "!+" + t, err
	case p.eat("capture super "):
		t, err := p.array()
		return "!-" + t, err
	case p.eat("capture"):
		return "!*", nil
	case p.eat("<error>"):
		return "", fmt.Errorf("an erroneous type")
	case p.eat("<nulltype>"):
		return "N", nil
	}
	// A dotted name, perhaps with type arguments and member types of a parameterized type.
	name := p.ident()
	if name == "" {
		return "", fmt.Errorf("no type at %d", p.i)
	}
	if s, ok := primSig[name]; ok && !p.peek(".") {
		return s, nil
	}
	if name == "null" {
		return "N", nil
	}
	for p.peek(".") && !p.peek(".<") {
		p.i++
		name += "." + p.ident()
	}
	if !strings.Contains(name, ".") && !p.peek("<") {
		return "T" + name + ";", nil // a type variable
	}
	bin := p.tt.binary(name)
	if p.tt.seen != nil {
		p.tt.seen(bin)
	}
	out := "L" + strings.ReplaceAll(bin, ".", "/")
	args, err := p.typeArgs()
	if err != nil {
		return "", err
	}
	out += args
	// java.util.Map<K,V>.Entry<K,V>: a member type of a parameterized type.
	for args != "" && p.eat(".") {
		member := p.ident()
		bin += "$" + member
		if p.tt.seen != nil {
			p.tt.seen(bin)
		}
		args, err = p.typeArgs()
		if err != nil {
			return "", err
		}
		out += "." + member + args
	}
	return out + ";", nil
}

func (p *typeParser) typeArgs() (string, error) {
	if !p.eat("<") {
		return "", nil
	}
	out := "<"
	for {
		a, err := p.typ()
		if err != nil {
			return "", err
		}
		out += a
		if p.eat(">") {
			return out + ">", nil
		}
		if !p.eat(",") {
			return "", fmt.Errorf("expected , or > at %d", p.i)
		}
	}
}

// Classes are the binary names of the classes a signature names, in order (member types of parameterized types
// included: Ljava/util/Map<TK;TV;>.Entry<TK;TV;>; names java.util.Map and java.util.Map$Entry).
func Classes(sig string) []string {
	var out []string
	var outer []string // the enclosing class of each open '<'
	cur := ""
	for i := 0; i < len(sig); i++ {
		switch sig[i] {
		case 'L':
			j := i + 1
			for j < len(sig) && sig[j] != ';' && sig[j] != '<' && sig[j] != '.' {
				j++
			}
			cur = strings.ReplaceAll(sig[i+1:j], "/", ".")
			out = append(out, cur)
			i = j - 1
		case 'T':
			for i < len(sig) && sig[i] != ';' {
				i++
			}
		case '<':
			outer = append(outer, cur)
		case '>':
			cur = outer[len(outer)-1]
			outer = outer[:len(outer)-1]
		case '.':
			j := i + 1
			for j < len(sig) && sig[j] != ';' && sig[j] != '<' && sig[j] != '.' {
				j++
			}
			cur += "$" + sig[i+1:j]
			out = append(out, cur)
			i = j - 1
		}
	}
	return out
}

// Erase is the JVM descriptor of a signature (type arguments dropped; a type variable erases through bounds, which
// maps its name to its first bound's signature, and to java.lang.Object when bounds lacks it).
func Erase(sig string, bounds map[string]string) string {
	var b strings.Builder
	depth := 0
	for i := 0; i < len(sig); i++ {
		c := sig[i]
		switch {
		case c == '<':
			depth++
		case c == '>':
			depth--
		case depth > 0:
		case c == '.':
			b.WriteByte('$') // a member type of a parameterized type
		case c == 'T' && (i == 0 || sig[i-1] == '[' || sig[i-1] == ';' || sig[i-1] == '('):
			j := strings.IndexByte(sig[i:], ';')
			name := sig[i+1 : i+j]
			if bound, ok := bounds[name]; ok {
				b.WriteString(Erase(bound, nil))
			} else {
				b.WriteString("Ljava/lang/Object;")
			}
			i += j
		default:
			b.WriteByte(c)
		}
	}
	return b.String()
}
