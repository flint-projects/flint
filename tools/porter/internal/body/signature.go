// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import "strings"

// TypeOfSignature is the oracle's type of a FIR type: a JVM signature (JVMS 4.7.9.1) with FIR's additions. The
// oracle samples from javac's types this way (compiler-ir.md 5.1, B9) instead of resolving source text: a primitive
// keyword, String, a reference type by its dotted type id (a nested type's `$` becomes `.`, as the oracle's type ids
// spell it), or an array. Type arguments are erased. A type variable, a captured wildcard, an intersection, a union
// or the null type is a reference of Unknown type, which the oracle neither samples nor compares beyond null.
func TypeOfSignature(sig string) JType {
	t, rest := typeOfSignature(sig)
	if rest != "" {
		return JType{Kind: Ref, Name: Unknown}
	}
	return t
}

var primitiveSignatures = map[byte]JType{'Z': TBoolean, 'B': TByte, 'S': TShort, 'C': TChar, 'I': TInt, 'J': TLong,
	'F': TFloat, 'D': TDouble, 'V': TVoid}

func typeOfSignature(sig string) (JType, string) {
	unknown := JType{Kind: Ref, Name: Unknown}
	if sig == "" {
		return unknown, ""
	}
	if t, ok := primitiveSignatures[sig[0]]; ok {
		return t, sig[1:]
	}
	switch sig[0] {
	case '[':
		elem, rest := typeOfSignature(sig[1:])
		return JType{Kind: Array, Elem: &elem}, rest
	case 'L':
		var name strings.Builder
		depth := 0
		for i := 1; i < len(sig); i++ {
			switch c := sig[i]; {
			case c == '<':
				depth++
			case c == '>':
				depth--
			case depth > 0:
			case c == ';':
				id := strings.NewReplacer("/", ".", "$", ".").Replace(name.String())
				if id == "java.lang.String" {
					return TString, sig[i+1:]
				}
				return JType{Kind: Ref, Name: id}, sig[i+1:]
			case c == '.': // an inner class of a parameterized outer: Outer<T>.Inner
				name.WriteByte('$')
			default:
				name.WriteByte(c)
			}
		}
		return unknown, ""
	case 'T':
		if end := strings.IndexByte(sig, ';'); end >= 0 {
			return unknown, sig[end+1:]
		}
	}
	return unknown, ""
}

// SignatureSimpleName is how an element id spells a FIR parameter type: the erased simple name, with `[]` per array
// dimension (java.lang.String -> String, [Ljava/util/Map$Entry; -> Entry[]).
func SignatureSimpleName(sig string) string {
	t := TypeOfSignature(sig)
	dims := ""
	for t.Kind == Array {
		dims += "[]"
		t = *t.Elem
	}
	switch t.Kind {
	case Prim:
		return t.Name + dims
	case Str:
		return "String" + dims
	}
	return t.Name[strings.LastIndexByte(t.Name, '.')+1:] + dims
}
