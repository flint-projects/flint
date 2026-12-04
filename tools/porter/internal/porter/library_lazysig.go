package porter

import (
	"regexp"
	"strings"

	"flint/tools/porter/internal/ir"
)

// lazyImportRe is a type spelled through druntime's `imported!"module".Name`: the module is imported where a
// template using it is instantiated, never at module level.
var lazyImportRe = regexp.MustCompile(`imported!"[A-Za-z0-9_.]*"\.[A-Za-z_][A-Za-z0-9_]*`)

// withoutLazyImports is text without its lazily imported spellings, for the names a module imports (CL66).
func withoutLazyImports(text string) string {
	if !strings.Contains(text, `imported!"`) {
		return text
	}
	return lazyImportRe.ReplaceAllString(text, "")
}

// eagerSpelling is a type with each lazily imported spelling as its bare name, as a module importing the name
// writes it (the oracle's replays import the types they sample).
func eagerSpelling(s string) string {
	if !strings.Contains(s, `imported!"`) {
		return s
	}
	return lazyImportRe.ReplaceAllStringFunc(s, func(x string) string { return x[strings.LastIndex(x, ".")+1:] })
}

// lazySignatures is CL66 (V8, module order): a throwable class's non-virtual member (static or private) whose
// signature names a compiled class outside the throwable family is a ()-template spelling that class as
// `imported!"module".Name`, so the throwable's module doesn't import it. Only a caller instantiating the member
// reads the module. Without it, NumberFormatException's package-private `forCharSequence(CharSequence, ...)` and the
// private serialization hooks of ClassNotFoundException and ExceptionInInitializerError
// (`readObject(ObjectInputStream)`, `writeObject(ObjectOutputStream)`) put about 500 core modules into the closure
// of a compiled throwable (cutover-2 item 8), where every other java.lang and java.io throwable needs only its family.
func (l *library) lazySignatures() int {
	byD := map[string]*libType{}
	for _, lt := range l.types {
		byD[lt.d] = lt
	}
	n := 0
	eachType(l.final, func(_ *ir.Unit, t *ir.Node) {
		lt := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
		if lt == nil || t.DKind != "class" || !l.throwable(lt) {
			return
		}
		lazy := map[string]string{} // imported name -> its lazy spelling
		for _, imp := range t.Imports {
			name, symbol, _ := strings.Cut(strings.TrimPrefix(imp, "!"), "=")
			if strings.HasPrefix(name, "#") || !strings.Contains(symbol, ".") {
				continue
			}
			other := byD[symbol]
			if other == nil || other == lt || l.throwable(other) {
				continue
			}
			lazy[name] = `imported!"` + headPart(symbol) + `".` + lastPart(symbol)
		}
		if len(lazy) == 0 {
			return
		}
		for _, m := range t.Members {
			if m.K != "Method" || m.Role != "method" || m.Body == nil || hasWord(m.DMods, "override") ||
				hasWord(m.DMods, "abstract") ||
				!(hasWord(m.DMods, "static") || hasWord(m.Mods, "static") || hasWord(m.DMods, "private")) {
				continue
			}
			changed := false
			respell := func(s string) string {
				out := lazySpelling(s, lazy)
				if out != s {
					changed = true
				}
				return out
			}
			m.DType = respell(m.DType)
			for _, p := range m.Params {
				p.DType = respell(p.DType)
			}
			if !changed {
				continue
			}
			if len(m.TypeParams) == 0 && !ir.IsLazy(m) {
				if m.Facts == nil {
					m.Facts = map[string]string{}
				}
				m.Facts[ir.O4Name] = ir.O4Lazy // a ()-template: its signature is analysed where it's called
			}
			l.analysis.note("CL66", m.Element)
			n++
		}
	})
	return n
}

// lazySpelling replaces each whole word of s that lazy names (not a member after a dot, nor already lazy) by its
// lazy spelling.
func lazySpelling(s string, lazy map[string]string) string {
	if s == "" {
		return s
	}
	var b strings.Builder
	last := 0
	for _, loc := range libWordRe.FindAllStringIndex(s, -1) {
		w := s[loc[0]:loc[1]]
		to, ok := lazy[w]
		if !ok || loc[0] > 0 && (s[loc[0]-1] == '.' || s[loc[0]-1] == '"') {
			continue
		}
		b.WriteString(s[last:loc[0]])
		b.WriteString(to)
		last = loc[1]
	}
	if last == 0 {
		return s
	}
	b.WriteString(s[last:])
	return b.String()
}

// lazyFloatStrings is CL73 (C13b): a throwable class's constructor or non-virtual member whose body converts a float
// or double to a String (the runtime's javaString(F), which names flint:serde through imported!) is a ()-template,
// so only a caller that uses it instantiates the conversion. Ordinary members would instantiate it in the throwable's
// own module, and DUB compiles a package whole: java-throwables would still need flint:serde to build and link
// (AssertionError(float) and AssertionError(double)). It returns the members made lazy.
func (l *library) lazyFloatStrings() int {
	n := 0
	eachType(l.final, func(_ *ir.Unit, t *ir.Node) {
		lt := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
		if lt == nil || t.DKind != "class" || !l.throwable(lt) {
			return
		}
		for _, m := range t.Members {
			if m.K != "Method" || m.Body == nil || len(m.TypeParams) > 0 || ir.IsLazy(m) {
				continue
			}
			virtual := m.Role == "method" && !hasWord(m.DMods, "static") && !hasWord(m.Mods, "static") &&
				!hasWord(m.DMods, "private") && !hasWord(m.DMods, "final") && !hasWord(t.DMods, "final")
			if virtual || hasWord(m.DMods, "override") {
				continue
			}
			floats := false
			ir.Visit(m.Body, func(x *ir.Node) bool {
				if x.K == "DCall" && (x.Callee == ir.LibraryFloatingString ||
					strings.HasPrefix(x.Text, ir.LibraryFloatingString+"(")) {
					floats = true
				}
				return !floats
			})
			if !floats {
				continue
			}
			if m.Facts == nil {
				m.Facts = map[string]string{}
			}
			m.Facts[ir.O4Name] = ir.O4Lazy
			l.analysis.note("CL73", m.Element)
			n++
		}
	})
	return n
}
