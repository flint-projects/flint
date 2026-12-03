// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"regexp"
	"strings"

	"flint/tools/porter/internal/py"
)

// Overrides take the D base's own signature. The hand-written JDK bases spell some Java types their own way:
// flint.java.io's streams take Java's byte[] as `scope ubyte[]` (their rows cite R26: "Java byte arrays use D ubyte
// slices"), and a `scope` parameter must stay `scope` in an override under DIP1000. A generated override that kept
// the porter's own `byte[]` would be a new overload, not an override (PipedInputStream.read(byte[],int,int)). So
// when a base in the chain, or an implemented interface, declares the member with the same parameter types up to
// byte signedness and parameter storage classes, the override takes the base's types exactly.

// DSig is one D member signature from a description line: its result type and its parameters' texts (type with
// storage classes, then the name).
type DSig struct {
	Returns string
	Params  []string
}

// describedSignatures reads every member signature of a description (`Name.member#N public @safe int(scope ubyte[]
// buffer) @safe virtual`), by member name. Private members are skipped.
func describedSignatures(text string) map[string][]DSig {
	out := map[string][]DSig{}
	for _, line := range py.SplitLines(text, false) {
		head, rest, ok := strings.Cut(line, " ")
		if !ok || strings.HasPrefix(rest, "private") || !strings.Contains(head, "#") || !strings.Contains(head, ".") {
			continue
		}
		member := head[strings.LastIndex(head, ".")+1 : strings.Index(head, "#")]
		if member == "__ctor" || member == "" {
			continue
		}
		open, close := paramsSpan(rest)
		if open < 0 {
			continue
		}
		before := strings.TrimSpace(rest[:open])
		returns := before[strings.LastIndex(before, " ")+1:]
		out[member] = append(out[member], DSig{Returns: returns, Params: DParameters(rest[open+1 : close])})
	}
	return out
}

// paramsSpan finds the parameter list of a description's function type: the parenthesized group after which only
// attribute words follow.
func paramsSpan(rest string) (int, int) {
	for close := strings.LastIndex(rest, ")"); close > 0; close = strings.LastIndex(rest[:close], ")") {
		tail := strings.TrimSpace(rest[close+1:])
		attrsOnly := true
		for _, w := range strings.Fields(tail) {
			if strings.ContainsAny(w, "()[]!") {
				attrsOnly = false
			}
		}
		if !attrsOnly {
			continue
		}
		depth := 0
		for i := close; i >= 0; i-- {
			switch rest[i] {
			case ')':
				depth++
			case '(':
				depth--
				if depth == 0 {
					if i > 0 && rest[i-1] != ' ' {
						return i, close
					}
					return -1, -1
				}
			}
		}
	}
	return -1, -1
}

var storageClasses = map[string]bool{"scope": true, "return": true, "in": true}

// canonicalType is a D type for the comparison: storage classes dropped and ubyte spelled byte.
func canonicalType(t string) string {
	words := strings.Fields(t)
	for len(words) > 1 && storageClasses[words[0]] {
		words = words[1:]
	}
	t = strings.Join(words, " ")
	t = constRe.ReplaceAllString(strings.TrimPrefix(t, "const "), "$1") // Java has no const: const(ubyte)[] is byte[]
	return strings.ReplaceAll(t, "ubyte", "byte")
}

var constRe = regexp.MustCompile(`const\(([^()]*)\)`)

// splitParameter is a D parameter's (type with storage classes, name).
func splitParameter(p string) (string, string) {
	p = strings.TrimSpace(p)
	if eq := strings.Index(p, "="); eq >= 0 {
		p = strings.TrimSpace(p[:eq]) // a default value: not part of the type
	}
	i := strings.LastIndex(p, " ")
	if i < 0 {
		return p, ""
	}
	return p[:i], p[i+1:]
}

// baseSignature is the override's signature in the base's own types: (result, parameters, true) when one of the
// base's overloads differs from the derived (returns, params) only in byte signedness or parameter storage classes.
func baseSignature(base []DSig, returns string, params []string) (string, []string, bool) {
	for _, b := range base {
		if len(b.Params) != len(params) ||
			(canonicalType(b.Returns) != canonicalType(returns) && !narrowedObject(returns, b.Returns)) {
			continue
		}
		out := make([]string, len(params))
		same, differs := true, b.Returns != returns
		for i, p := range params {
			ours, name := splitParameter(p)
			theirs, _ := splitParameter(b.Params[i])
			if canonicalType(ours) != canonicalType(theirs) {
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

// narrowedObject reports whether a base narrows a Java Object result (R23's Any) to one of its own class types: E2's
// Collator.clone() returns Collator, so RuleBasedCollator's clone(), Object in Java, overrides it only with that
// result (D's covariant return) (P4).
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

var anyWordRe = regexp.MustCompile(`\bAny\b`)

// elementSignature is R27's override of a generic base's element type: Java declares Object where the D base
// declares its type parameter (Java's Collection<E>.contains(Object) is the hand port's Collection!T.contains(T)), so
// the override takes the type parameter where its header would spell R23's Any (`bool contains(E o)`, `E[]
// toArray()`). base is elementBaseMethods' overloads of the member, param the type's one type parameter. ok is false
// unless one base overload matches with at least one Any replaced.
func elementSignature(base []DSig, param, returns string, params []string) (string, []string, bool) {
	match := func(ours, theirs string) (string, bool, bool) {
		o, t := canonicalType(ours), canonicalType(theirs)
		switch {
		case o == t || objectForParams(o, []string{param}) == t:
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
			ours, name := splitParameter(p)
			theirs, _ := splitParameter(b.Params[i])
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

// elementRules moves a header's rules from R23 to R27 once elementSignature replaced every Any in it.
func elementRules(rules Rules, returns string, params []string) {
	if !anyWordRe.MatchString(returns + " " + strings.Join(params, ", ")) {
		delete(rules, "R23")
	}
	rules["R27"] = true
}
