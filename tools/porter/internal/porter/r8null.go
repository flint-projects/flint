// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"strings"

	"flint/tools/porter/internal/py"
)

// R8's null-cause overload (docs/spring/api-mapping.md, R8: "An explicit null cause initializes the cause, as in
// Java"). Java declares separate `(…, String)` and `(…, String, Throwable)` constructors; D's R8 family adds
// `string file, size_t line` to both, so `new X(msg, null)` would match the cause form and the file form alike. The
// family therefore declares a third constructor taking `typeof(null)` in the cause's place, which forwards to the
// cause form, as Java's overload resolution picks it.

// r8NullText is the overload for a derived `(…, Throwable cause)` constructor text, or "" when the text is not an
// R8 constructor ending in a Throwable before `file, line`.
func r8NullText(text string) string {
	var head string
	for _, line := range strings.Split(text, "\n") {
		if t := py.Strip(line); !strings.HasPrefix(t, "///") && strings.Contains(t, "this(") {
			head = t
			break
		}
	}
	open := strings.Index(head, "this(")
	closing := strings.LastIndex(head, ")")
	if open < 0 || closing < open || !strings.HasSuffix(head, ") pure nothrow") {
		return ""
	}
	params := DParameters(head[open+len("this(") : strings.LastIndex(head[:len(head)-len(" pure nothrow")], ")")])
	n := len(params)
	if n < 4 || params[n-2] != "string file = __FILE__" || params[n-1] != "size_t line = __LINE__" {
		return ""
	}
	cause := py.Fields(params[n-3])
	if len(cause) != 2 || cause[0] != "Throwable" {
		return ""
	}
	prefix := head[:open]
	var names []string
	for _, p := range params[:n-3] {
		f := py.Fields(p)
		if len(f) < 2 || strings.Contains(p, "=") {
			return ""
		}
		names = append(names, f[len(f)-1])
	}
	declared := append(append([]string(nil), params[:n-3]...), "typeof(null)", "string file = __FILE__",
		"size_t line = __LINE__")
	args := append(append([]string(nil), names...), "cast(Throwable) null", "file", "line")
	return "/// Selects the cause overload for a `null` literal, as Java's overload resolution does.\n" +
		prefix + "this(" + strings.Join(declared, ", ") + ") pure nothrow\n{\n    this(" + strings.Join(args, ", ") +
		");\n}"
}

// r8NullOverloads are the typeof(null) overloads a throwable R8 family's derived constructors need: one for each
// `(…, Throwable)` constructor whose `(…)` sibling is also declared. derived maps each declared constructor to its
// text.
func r8NullOverloads(ctors []*Callable, derived map[*Callable]string) map[*Callable]string {
	signatures := map[string]bool{}
	for _, c := range ctors {
		if _, ok := derived[c]; ok {
			signatures[ctorSignature(c)] = true
		}
	}
	out := map[*Callable]string{}
	for _, c := range ctors {
		text, ok := derived[c]
		n := len(c.Parameters)
		if !ok || n == 0 || EraseType(c.Parameters[n-1].TypeText()) != "Throwable" {
			continue
		}
		sibling := &Callable{Parameters: c.Parameters[:n-1]}
		if !signatures[ctorSignature(sibling)] {
			continue
		}
		if overload := r8NullText(text); overload != "" {
			out[c] = overload
		}
	}
	return out
}
