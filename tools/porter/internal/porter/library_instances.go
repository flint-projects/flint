// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"regexp"
	"sort"
	"strings"

	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/tables"
)

// The whole-library compile's view of instantiated template types (G9, graalvm-design.md §8: V2, V5 and V6 on
// instances). D checks a template class's overrides, interface implementations and covariant returns once per
// instance, with its arguments substituted; the rules here walk the same instances: a D spelling such as
// `PrimitiveIterator!(int, IntConsumer)` resolves to its library type, whose bases are read with the arguments
// substituted, transitively.

// validating reports whether G9's refusing rules run (compile-library --validate on, the default).
func (l *library) validating() bool { return !l.opts.NoValidate }

// libTypeNamed is the first declared library type of a D name (outer qualification and template arguments dropped).
func (l *library) libTypeNamed(spelling string) *libType {
	name, _ := templateArgsOf(normType(spelling))
	name = lastPart(name)
	if l.byDName == nil {
		l.byDName = map[string]*libType{}
		for _, id := range l.order {
			lt := l.types[id]
			if lt.refused != "" || lt.lang != "" {
				continue
			}
			if _, ok := l.byDName[lt.dname]; !ok {
				l.byDName[lt.dname] = lt
			}
		}
	}
	return l.byDName[name]
}

// instanceSubst is the substitution of a library type's template parameters by a spelling's arguments.
func instanceSubst(n *ir.Node, spelling string) map[string]string {
	_, args := templateArgsOf(normType(spelling))
	out := map[string]string{}
	for i, tp := range n.TypeParams {
		if i < len(args) {
			out[dNameOf(tp)] = args[i]
		}
	}
	return out
}

// supertypes are every proper D supertype of an instantiated spelling, normalized, with the template arguments
// substituted through the whole chain (nil when the spelling names no library type).
func (l *library) supertypes(spelling string) map[string]bool {
	out := map[string]bool{}
	var walk func(s string, depth int)
	walk = func(s string, depth int) {
		if depth > 24 {
			return
		}
		lt := l.libTypeNamed(s)
		if lt == nil {
			return
		}
		n := l.calls.nodes[lt.id]
		if n == nil {
			return
		}
		sub := instanceSubst(n, s)
		for _, b := range n.Bases {
			bs := normType(substitute(b, sub))
			if out[bs] {
				continue
			}
			out[bs] = true
			walk(bs, depth+1)
		}
	}
	walk(spelling, 0)
	return out
}

// isInterfaceSpelling reports whether a spelling names a library interface.
func (l *library) isInterfaceSpelling(spelling string) bool {
	lt := l.libTypeNamed(spelling)
	if lt == nil {
		return false
	}
	n := l.calls.nodes[lt.id]
	return n != nil && n.DKind == "interface"
}

// sameSpelling compares two D type spellings without module or outer-type qualification, `X!(a)` as `X!a`.
func sameSpelling(a, b string) bool {
	return canonicalSpelling(a) == canonicalSpelling(b)
}

var oneArgRe = regexp.MustCompile(`!\((\w+)\)`)

// canonicalSpelling is a D type spelling as sameSpelling compares it.
func canonicalSpelling(t string) string {
	t = unqualified(normType(t))
	for {
		next := oneArgRe.ReplaceAllString(t, "!$1")
		if next == t {
			return strings.ReplaceAll(t, " ", "")
		}
		t = next
	}
}

// unqualified drops a nested type's outer qualification from every name of a spelling ("Collections.X!E" -> "X!E").
func unqualified(t string) string {
	var b strings.Builder
	words := libWordRe.FindAllStringIndex(t, -1)
	last := 0
	for i, w := range words {
		if i+1 < len(words) && w[1] < len(t) && t[w[1]] == '.' && words[i+1][0] == w[1]+1 {
			b.WriteString(t[last:w[0]])
			last = w[1] + 1
			continue
		}
	}
	b.WriteString(t[last:])
	return b.String()
}

// dPrimitive reports whether a D type is one of D's basic types (never a class, so never covariant to Object).
func dPrimitive(t string) bool {
	switch t {
	case "bool", "byte", "ubyte", "short", "ushort", "int", "uint", "long", "ulong", "char", "wchar", "dchar",
		"float", "double", "real", "void", "size_t", "ptrdiff_t":
		return true
	}
	return false
}

// splitDefaults is CL26 (V6/V2 on the mixin's instance): a class that declares a function of one of an interface's
// default methods itself (Java's override of the default) can't also mix the interface's Defaults in. D keeps both
// as separate virtual functions with one signature, and dispatch through the interface reaches the mixin's copy, not
// the class's (a D probe: `C c = h; c.w(1)` runs the mixed-in body); a subclass that re-lists the interface with a
// covariant override is then rejected ("interface function is not implemented"). The class takes the interface's
// other default methods as its own members instead, with the interface's type parameters substituted by the class's
// arguments, which is the text the mixin would have produced. It reports whether the mixin was split.
func (l *library) splitDefaults(t *ir.Node, mixin string, iface *ir.Node) bool {
	if !l.validating() {
		return false
	}
	base, ok := mixinBase(mixin)
	if !ok {
		base = strings.TrimSuffix(mixin, ".Defaults")
	}
	if i := strings.Index(base, ".Defaults"); i >= 0 {
		base = base[:i]
	}
	sub := substFor(iface, base, nil)
	key := func(m *ir.Node, s map[string]string) string {
		var ps []string
		for _, p := range paramTypes(m) {
			ps = append(ps, normType(substitute(p, s)))
		}
		return dNameOf(m) + "(" + strings.Join(ps, ",") + ")"
	}
	own := map[string]bool{}
	for _, m := range t.Members {
		if m.K == "Method" && m.Role == "method" && !hasWord(m.Mods, "static") && !hasWord(m.DMods, "static") {
			own[key(m, nil)] = true
		}
	}
	conflict := false
	for _, m := range iface.Members {
		if m.K == "Method" && hasWord(m.Mods, "default") && m.Body != nil && own[key(m, sub)] {
			conflict = true
		}
	}
	// V7: a generic Defaults aliases the interface's type parameters (`alias T = R3_0;`) in the mixing class's
	// scope, where they shadow the class's own parameter of that name unless the argument is that parameter
	// (ServiceLoader.ProviderSpliterator<T> implements Spliterator<Provider<T>>)
	classParams := map[string]bool{}
	for _, tp := range t.TypeParams {
		classParams[dNameOf(tp)] = true
	}
	for _, tp := range iface.TypeParams {
		if name := dNameOf(tp); classParams[name] && normType(sub[name]) != name {
			conflict = true
		}
	}
	if !conflict {
		return false
	}
	for _, m := range iface.Members {
		if m.K != "Method" || !hasWord(m.Mods, "default") || m.Body == nil || own[key(m, sub)] {
			continue
		}
		c := ir.CopyNode(m)
		c.Element = m.Element + "@" + strings.TrimPrefix(t.Sym, "T:")
		c.Mods = removeWord(c.Mods, "default")
		c.By = "compile-library"
		if len(sub) > 0 {
			ir.Walk(c, "", func(_ string, n *ir.Node) bool {
				if n.DType != "" {
					n.DType = substitute(n.DType, sub)
				}
				return true
			})
		}
		t.Members = append(t.Members, c)
		l.census.synthesized++
		l.analysis.note("CL26", c.Element)
	}
	l.analysis.note("CL26m", t.Element+": "+mixin)
	return true
}

// uninferable is the first template parameter of a member template that none of its parameter types names: D can't
// infer it from a call's arguments ("" when every one is named).
func uninferable(m *ir.Node) string {
	if m == nil || m.K != "Method" || len(m.TypeParams) == 0 {
		return ""
	}
	named := map[string]bool{}
	for _, p := range m.Params {
		for _, w := range libWordRe.FindAllString(deducible(p.DType), -1) {
			named[w] = true
		}
	}
	for _, tp := range m.TypeParams {
		if !named[dNameOf(tp)] {
			return dNameOf(tp)
		}
	}
	return ""
}

// deducible is the part of a D parameter type D's template argument deduction sees: a template instance spelled
// through its module (`flint.jdk.java.util.list.List!T`, CL18's qualified spelling) is an identifier chain, which DMD
// doesn't deduce through ("template is not callable", "undefined identifier T"), so it is left out.
func deducible(t string) string {
	for _, use := range templateUses(t) {
		name, _, _ := strings.Cut(use, "!")
		if i := strings.LastIndex(name, "."); i > 0 && name[0] >= 'a' && name[0] <= 'z' {
			t = strings.Replace(t, use, "", 1)
		}
	}
	return t
}

// inferenceRefusal is CL27 (V3, D's template argument deduction): a call prints no explicit template arguments, so a
// body that calls a member template one of whose parameters no argument determines (Java's `<U, T extends U>
// CompletableFuture<U> uniCopyStage(CompletableFuture<T>)`, inferred by javac from the target type) can't compile; the
// lowering stubs it before any D is written ("" when the body has no such call).
func (l *library) inferenceRefusal(body *ir.Node) string {
	if !l.validating() {
		return ""
	}
	why := ""
	ir.Walk(body, "", func(_ string, n *ir.Node) bool {
		if why != "" {
			return false
		}
		if n.K != "Call" && n.K != "DCall" || !strings.HasPrefix(n.Sym, "M:") || n.Text != "" {
			return true
		}
		owner, _, _ := splitSym(n.Sym)
		_, _, target := l.calls.member(libCanonical(owner), n.Sym)
		if p := uninferable(target); p != "" {
			why = "CL27: D can't infer template parameter " + p + " of " + dNameOf(target) +
				" (no parameter names it; javac inferred it from the target type)"
			l.analysis.note("CL27", target.Element+": the callee") // D reports the failed deduction at it
		}
		return true
	})
	return why
}

// checkJavaObject is CL28 (V1/V3 inside R11's mixin): `mixin JavaObject` calls `this.equals(other)` with an Object,
// so a class mixes it in only when it, or a base of its D chain, declares equals(Object). A class that declares
// hashCode() and only an equals of its own type (java.net.HostPortrange#equals(HostPortrange)) keeps D's Object
// equality: its equals is an overload, not Object's.
func (l *library) checkJavaObject() {
	if !l.validating() {
		return
	}
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		if t.DKind != "class" || !hasWord(t.Mixins, "JavaObject") {
			return
		}
		isObjectEquals := func(name string, ps []string) bool {
			return name == "equals" && len(ps) == 1 && (normType(ps[0]) == "Object" || normType(ps[0]) == "Any")
		}
		// R11's opCmp calls `this.compareTo(that)` with the class itself: some compareTo the class's lookup finds
		// must take it (LocalDateTime's compareTo(ChronoLocalDateTime!(ChronoLocalDate)) doesn't: D's instances
		// are unrelated classes)
		var compares [][]string
		for k := range l.ownFunctions(t) { // its own and its mixins' defaults
			if strings.HasPrefix(k, "compareTo(") {
				compares = append(compares, splitTop(strings.TrimSuffix(strings.TrimPrefix(k, "compareTo("), ")")))
			}
		}
		if len(compares) == 0 {
			for _, f := range l.baseFunctions(t)["compareTo"] {
				compares = append(compares, f.params)
			}
		}
		if len(compares) > 0 {
			self := dNameOf(t)
			if len(t.TypeParams) > 0 {
				var ps []string
				for _, tp := range t.TypeParams {
					ps = append(ps, dNameOf(tp))
				}
				self += "!(" + strings.Join(ps, ", ") + ")"
			}
			takes := false
			for _, ps := range compares {
				if len(ps) == 1 && (sameSpelling(ps[0], self) || normType(ps[0]) == "Object" || l.covariant(self, ps[0])) {
					takes = true
				}
			}
			if !takes {
				t.Mixins = removeWord(t.Mixins, "JavaObject")
				l.analysis.note("CL28", t.Element)
				return
			}
		}
		for _, m := range t.Members {
			if m.K == "Method" && m.Role == "method" && isObjectEquals(dNameOf(m), paramTypes(m)) {
				return
			}
		}
		for _, f := range l.baseFunctions(t)["equals"] {
			if isObjectEquals("equals", f.params) {
				return
			}
		}
		t.Mixins = removeWord(t.Mixins, "JavaObject")
		l.analysis.note("CL28", t.Element)
	})
}

// templateUses are the template instances a D spelling names, nested ones included: "Map!(K, List!V)" -> Map!(K,
// List!V) and List!V.
func templateUses(s string) []string {
	var out []string
	for i := 0; i < len(s); i++ {
		if s[i] != '!' || i == 0 {
			continue
		}
		j := i
		for j > 0 && (s[j-1] == '_' || s[j-1] == '.' || s[j-1] >= 'a' && s[j-1] <= 'z' || s[j-1] >= 'A' && s[j-1] <= 'Z' ||
			s[j-1] >= '0' && s[j-1] <= '9') {
			j--
		}
		if j == i {
			continue
		}
		end := i + 1
		if end < len(s) && s[end] == '(' {
			depth := 0
			for k := end; k < len(s); k++ {
				if s[k] == '(' {
					depth++
				} else if s[k] == ')' {
					depth--
					if depth == 0 {
						end = k + 1
						break
					}
				}
			}
		} else {
			for end < len(s) && (s[end] == '_' || s[end] >= 'a' && s[end] <= 'z' || s[end] >= 'A' && s[end] <= 'Z' ||
				s[end] >= '0' && s[end] <= '9') {
				end++
			}
		}
		out = append(out, s[j:end])
	}
	return out
}

// instances are the instances of every library template the declared tree names (its declarations, bodies and base
// lists), plus each template's Object instance (the build's probe), closed over their base lists with the
// arguments substituted: the instances D compiles. By library type, keyed by the normalized argument list.
func (l *library) instances() map[*libType]map[string][]string {
	out := map[*libType]map[string][]string{}
	var add func(spelling string, depth int)
	add = func(spelling string, depth int) {
		if depth > 16 {
			return
		}
		lt := l.libTypeNamed(spelling)
		if lt == nil {
			return
		}
		n := l.calls.nodes[lt.id]
		if n == nil || len(n.TypeParams) == 0 {
			return
		}
		_, args := templateArgsOf(normType(spelling))
		if len(args) != len(n.TypeParams) {
			return
		}
		key := strings.Join(args, ",")
		if out[lt] == nil {
			out[lt] = map[string][]string{}
		}
		if _, seen := out[lt][key]; seen {
			return
		}
		out[lt][key] = args
		sub := instanceSubst(n, spelling)
		for _, b := range n.Bases {
			bs := normType(substitute(b, sub))
			for _, use := range templateUses(bs) {
				add(use, depth+1)
			}
		}
	}
	scan := func(s string) {
		for _, use := range templateUses(s) {
			add(use, 0)
		}
	}
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		if len(t.TypeParams) > 0 {
			objs := make([]string, len(t.TypeParams))
			for i := range objs {
				objs[i] = "Object"
			}
			add(dNameOf(t)+"!("+strings.Join(objs, ", ")+")", 0)
		}
		for _, b := range t.Bases {
			scan(b)
		}
		for _, m := range t.Members {
			ir.Walk(m, "", func(_ string, n *ir.Node) bool {
				if n.DType != "" {
					scan(n.DType)
				}
				return true
			})
		}
	})
	return out
}

// synthesized reports whether a member is the analysis's own (a CL15 stub, CL15a declaration or CL21 forwarder).
func synthesized(m *ir.Node) bool {
	return m.By == "compile-library" && strings.Contains(m.Element, "@")
}

// checkInstanceCollisions is CL29 (V7 on instances): two functions of a class template that differ generically can
// have one signature in an instance D compiles (Java's Sink<Integer>.accept(Integer) beside accept(int), with R5's
// int as the type argument), where D reports "ambiguous virtual function" or "multiple overrides". A synthesized
// declaration (CL15a's abstract one, CL15's stub, CL21's forwarder) that collides with another function in some
// instance is declared only where it doesn't: `static if` over the instance's arguments.
func (l *library) checkInstanceCollisions() {
	if !l.validating() {
		return
	}
	insts := l.instances()
	for lt, byArgs := range insts {
		t := l.calls.nodes[lt.id]
		if t == nil || t.DKind != "class" {
			continue
		}
		var conds map[*ir.Node][]string
		for _, key := range sortedKeysOf(byArgs) {
			args := byArgs[key]
			sub := map[string]string{}
			for i, tp := range t.TypeParams {
				sub[dNameOf(tp)] = args[i]
			}
			seen := map[string]*ir.Node{}
			for _, m := range t.Members {
				if m.K != "Method" || m.Role != "method" || hasWord(m.Mods, "static") || len(m.TypeParams) > 0 {
					continue
				}
				var ps []string
				for _, p := range paramTypes(m) {
					ps = append(ps, normType(substitute(p, sub)))
				}
				k := dNameOf(m) + "(" + strings.Join(ps, ",") + ")"
				other := seen[k]
				if other == nil {
					seen[k] = m
					continue
				}
				// the synthesized one yields; between two of the analysis's, the later one
				victim, keep := m, other
				if synthesized(other) && !synthesized(m) {
					victim, keep = other, m
				}
				if !synthesized(victim) {
					l.analysis.note("CL29?", t.Element+": "+k)
					continue
				}
				if conds == nil {
					conds = map[*ir.Node][]string{}
				}
				cond := instanceCondition(t, victim, keep)
				conds[victim] = append(conds[victim], cond)
				if hasWord(victim.DMods, "override") && !hasWord(keep.DMods, "override") {
					// the forwarder overrode the base's function: where it is left out, the class's own one does
					if keep.Facts == nil {
						keep.Facts = map[string]string{}
					}
					if c := keep.Facts[overrideIfFact]; c != "" && c != cond {
						cond = c + " || " + cond
					}
					keep.Facts[overrideIfFact] = cond
				}
				seen[k] = keep
			}
		}
		for m, cs := range conds {
			uniq := map[string]bool{}
			var list []string
			for _, c := range cs {
				if !uniq[c] {
					uniq[c] = true
					list = append(list, c)
				}
			}
			if m.Facts == nil {
				m.Facts = map[string]string{}
			}
			m.Facts[staticIfFact] = "!(" + strings.Join(list, " || ") + ")"
			l.analysis.note("CL29", m.Element)
		}
	}
}

// staticIfFact is the fact key under which a member carries the D condition it is declared under (CL29).
const staticIfFact = "compile-library.staticIf"

// instanceCondition is the D condition under which two functions of a template have one signature: each parameter
// type of one is the other's (`is(T == int) && is(T_ARR == E[])`).
func instanceCondition(t, a, b *ir.Node) string {
	pa, pb := paramTypes(a), paramTypes(b)
	var cs []string
	for i := range pa {
		if i >= len(pb) || normType(pa[i]) == normType(pb[i]) {
			continue
		}
		cs = append(cs, "is("+pa[i]+" == "+pb[i]+")")
	}
	if len(cs) == 0 {
		return "true"
	}
	return strings.Join(cs, " && ")
}

// overrideIfFact is the fact key under which a member carries the D condition under which it overrides (CL29: the
// instances where a forwarder it collides with is left out).
const overrideIfFact = "compile-library.overrideIf"

// instanceConditional prints a member under its CL29 conditions: `static if (c) { member }`, or the member twice, with
// `override` where it overrides only in some instances.
func (p *Printer) instanceConditional(m, owner *ir.Node, indent int, scope *locals, text string) string {
	if m.Facts == nil {
		return text
	}
	block := func(t string) string { return "{\n" + Indented("    "+t, "    ") + "\n}" }
	if cond := m.Facts[overrideIfFact]; cond != "" && !hasWord(m.DMods, "override") {
		c := *m
		c.Facts = nil
		c.DMods = insertOverride(append([]string(nil), m.DMods...))
		over, _ := p.member(&c, owner, indent, scope)
		text = "static if (" + cond + ")\n" + block(over) + "\nelse\n" + block(text)
	}
	if cond := m.Facts[staticIfFact]; cond != "" {
		text = "static if (" + cond + ")\n" + block(text)
	}
	return text
}

// abstractInBase reports whether the nearest base class that declares a function of t's D chain declares it
// abstract (a Java abstract method, or CL15a's declaration): `super.f()` can't call it (V3: "call to unimplemented
// abstract function"), so CL21 doesn't forward to it.
func (l *library) abstractInBase(t *ir.Node, key string) bool {
	cur, subst := t, map[string]string{}
	for depth := 0; depth < 32; depth++ {
		if cur.DKind != "class" || len(cur.Bases) == 0 {
			return false
		}
		sup := l.typeOfSig(cur.Super)
		if sup == nil {
			return false
		}
		n := l.calls.nodes[sup.id]
		if n == nil || n.DKind != "class" {
			return false
		}
		subst = substFor(n, cur.Bases[0], subst)
		for _, m := range n.Members {
			if m.K != "Method" || m.Role != "method" || hasWord(m.Mods, "static") {
				continue
			}
			var ps []string
			for _, p := range paramTypes(m) {
				ps = append(ps, substitute(p, subst))
			}
			if dNameOf(m)+"("+normType(strings.Join(ps, ","))+")" == key {
				return hasWord(m.DMods, "abstract") || hasWord(m.Mods, "abstract") || m.Body == nil
			}
		}
		// a default its mixins bring is concrete
		for _, mixin := range n.Mixins {
			base, ok := mixinBase(mixin)
			if !ok {
				continue
			}
			if blt := l.libTypeOfBase(n, base); blt != nil {
				if bn := l.calls.nodes[blt.id]; bn != nil {
					sub := substFor(bn, base, subst)
					for _, m := range bn.Members {
						if m.K == "Method" && hasWord(m.Mods, "default") && m.Body != nil {
							var ps []string
							for _, p := range paramTypes(m) {
								ps = append(ps, substitute(p, sub))
							}
							if dNameOf(m)+"("+normType(strings.Join(ps, ","))+")" == key {
								// D hides a mixin's overloads behind the class's own functions of the name, so
								// `super.f(...)` doesn't reach this default then (V3)
								for _, own := range n.Members {
									if own.K == "Method" && own.Role == "method" && dNameOf(own) == dNameOf(m) {
										return true
									}
								}
								return false
							}
						}
					}
				}
			}
		}
		cur = n
	}
	return false
}

// subclassOf reports whether a library type's D class chain reaches another.
func (l *library) subclassOf(lt, base *libType) bool {
	for cur, depth := lt, 0; cur != nil && depth < 32; depth++ {
		if cur == base {
			return true
		}
		n := l.calls.nodes[cur.id]
		if n == nil || n.DKind != "class" {
			return false
		}
		cur = l.typeOfSig(n.Super)
	}
	return false
}

// widenProtected is CL30 (V9): Java's protected is also package access, D's is the module's and its subclasses'. A
// protected member that a body of another module reaches from a type that isn't a subclass (java.security's
// AlgorithmParameterGenerator calling its Spi's engineInit) is public in D, as CL3 makes package access public.
func (l *library) widenProtected() {
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		self := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
		if self == nil {
			return
		}
		for _, m := range t.Members {
			if m.K != "Method" && m.K != "Field" || m.Body == nil && m.Init == nil {
				continue
			}
			// a default method's body is mixed into classes of other modules (R3): what it names must be visible
			// from any module, Java's nest access to its outer type's private members included
			mixed := t.DKind == "interface" && hasWord(m.Mods, "default")
			ir.Walk(m, "", func(_ string, n *ir.Node) bool {
				if n.Sym == "" || n == m || !(strings.HasPrefix(n.Sym, "M:") || strings.HasPrefix(n.Sym, "F:")) {
					return true
				}
				olt := l.types[libCanonical(memberOwner(n.Sym))]
				if olt == nil || olt.top() == self.top() && !mixed || olt == self {
					return true
				}
				if mixed {
					if on := l.calls.nodes[olt.id]; on != nil {
						for _, x := range on.Members {
							if x.Sym == n.Sym && (x.K == "Method" || x.K == "Field") && (hasWord(x.DMods, "private") ||
								hasWord(x.DMods, "protected") || hasWord(x.DMods, "package")) {
								x.DMods = removeWord(removeWord(removeWord(x.DMods, "private"), "protected"), "package")
								l.analysis.note("CL30", x.Element)
							}
						}
					}
					return true
				}
				on := l.calls.nodes[olt.id]
				if on == nil {
					return true
				}
				for _, x := range on.Members {
					if x.Sym != n.Sym || (x.K != "Method" && x.K != "Field") {
						continue
					}
					if x.K == "Field" && hasWord(x.DMods, "private") {
						// R24's private storage behind its accessor, which another module's body reads or writes
						// directly (Java's package access): its D storage is reachable too
						x.DMods = removeWord(x.DMods, "private")
						l.analysis.note("CL30", x.Element)
						continue
					}
					if !hasWord(x.DMods, "protected") {
						continue
					}
					sub := false
					for c := self; c != nil && !sub; c = c.outer {
						sub = l.subclassOf(c, olt)
					}
					if !sub {
						x.DMods = removeWord(x.DMods, "protected")
						l.analysis.note("CL30", x.Element)
					}
				}
				return true
			})
		}
	})
}

// widenedRefusal is CL31 (V11): a call whose callee's D result CL2c changed from Java's type (to the base's, since
// D's covariance couldn't hold Java's) yields the wider D type, so a body that uses its value where javac typed the
// narrower one (`return super.with_(adjuster);` in HijrahDate) doesn't convert; the body is stubbed. A call whose
// value is discarded is fine.
func (l *library) widenedRefusal(body *ir.Node) string {
	if !l.validating() {
		return ""
	}
	if len(l.widened) == 0 {
		return ""
	}
	why := ""
	var walk func(n *ir.Node, discarded bool)
	walk = func(n *ir.Node, discarded bool) {
		if n == nil || why != "" {
			return
		}
		if (n.K == "Call" || n.K == "DCall") && l.widened[n.Sym] && !discarded {
			_, callee, _ := splitSym(n.Sym)
			if callee == "" {
				callee = n.Callee
			}
			why = "CL31: " + callee + "'s D result is wider than Java's (CL2c), so its value doesn't convert here"
			return
		}
		for _, c := range n.Children() {
			walk(c.Node, n.K == "ExprStmt")
		}
	}
	walk(body, false)
	return why
}

// handImportRe is a selective import line: its module and its names.
var handImportRe = regexp.MustCompile(`(?m)^\s*import\s+([\w.]+)\s*:\s*([^;]+);`)

// handTypesIn is CL32 (V11): the first type an engine module's function declaration names that the module imports
// from a hand-written library module the compiled tree also declares (flint.java.security.securerandom's
// SecureRandom where the tree compiles flint.jdk.java.security.securerandom's), "" when none. Such a binding returns or
// takes another class than the compiled callers' and is unusable until the engine moves to the compiled type.
func (l *library) handTypesIn(source, function string) string {
	if !l.validating() {
		return ""
	}
	if source == "" || function == "" {
		return ""
	}
	imports := map[string]string{}
	for _, m := range handImportRe.FindAllStringSubmatch(source, -1) {
		for _, name := range strings.Split(m[2], ",") {
			name = strings.TrimSpace(name)
			if i := strings.Index(name, "="); i >= 0 {
				name = strings.TrimSpace(name[:i])
			}
			imports[name] = m[1]
		}
	}
	for _, line := range strings.Split(source, "\n") {
		trimmed := strings.TrimSpace(line)
		i := strings.Index(trimmed, " "+function+"(")
		if i < 0 || strings.HasPrefix(trimmed, "//") || strings.HasPrefix(trimmed, "*") ||
			strings.HasSuffix(trimmed, ";") && !strings.Contains(trimmed, ")") {
			continue
		}
		decl := trimmed
		if j := strings.Index(decl[i:], ")"); j >= 0 {
			decl = decl[:i+j+1]
		}
		for _, w := range libWordRe.FindAllString(decl, -1) {
			mod, ok := imports[w]
			if !ok || !(strings.HasPrefix(mod, "flint.java.") || strings.HasPrefix(mod, "flint.javax.")) {
				continue
			}
			compiled := l.opts.Prefix + strings.TrimPrefix(mod, "flint")
			for _, id := range l.order {
				if lt := l.types[id]; lt.module == compiled && lt.refused == "" && lt.lang == "" {
					return mod + "." + w
				}
			}
		}
		return ""
	}
	return ""
}

// dVirtual is D's own dispatch rule on a declaration as the analysis left it (CL3 makes a package-private method
// public, so virtual): an instance function that isn't private or final, of a class that isn't final. Its attributes
// stay undeclared, since every override inherits them (V4: a stub or a throwing override can't be pure nothrow).
func dVirtual(t, m *ir.Node) bool {
	return t.DKind != "struct" && m.Role == "method" && !hasWord(m.Mods, "static") && !hasWord(m.DMods, "static") &&
		!hasWord(m.DMods, "private") && !hasWord(m.DMods, "final") && !hasWord(t.DMods, "final") &&
		len(m.TypeParams) == 0
}

// lazyStatic reports whether a field symbol is a B45 lazy static (read through its nothrow getter).
func (l *library) lazyStatic(sym string) bool {
	if !strings.HasPrefix(sym, "F:") {
		return false
	}
	if l.lazy == nil {
		l.lazy = map[string]bool{}
		eachType(l.final, func(u *ir.Unit, t *ir.Node) {
			for _, m := range t.Members {
				if m.K == "Field" && m.Storage == ir.StorageLazy {
					l.lazy[m.Sym] = true
				}
			}
		})
	}
	return l.lazy[sym]
}

// forwardable reports whether CL21's `return super.f(...)` converts to the interface function's result: the base
// implementation's D result (in the class's spelling) is the same or covariant.
func (l *library) forwardable(t *ir.Node, s dsig) bool {
	if normType(s.ret) == "void" {
		return true
	}
	for _, f := range l.baseFunctions(t)[s.name] {
		if f.node != nil && sameParams(f.params, s.params) && f.ret != "" {
			return l.covariant(f.ret, s.ret)
		}
	}
	return true
}

// checkForwarders re-checks CL21's forwarders once CL2c has settled every return type (CL21r): a base function whose
// result CL2c widened no longer converts to the forwarder's, so the forwarder becomes a stub.
func (l *library) checkForwarders() {
	if !l.validating() {
		return
	}
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		if t.DKind != "class" {
			return
		}
		for _, m := range t.Members {
			if m.K != "Method" || !synthesized(m) || m.Body == nil || m.Body.Kind != "lines" {
				continue
			}
			s := dsig{name: dNameOf(m), ret: m.DType, params: paramTypes(m)}
			if l.forwardable(t, s) {
				continue
			}
			m.Body = stubBody("CL21r: the base's " + s.name + " returns a wider type than " + m.DType)
			addImportEntry(t, "compilerStub="+l.stubHelper()+".compilerStub")
			l.analysis.note("CL21r", m.Element)
		}
	})
}

// implementAbstracts is CL33 (V6): a concrete Java class must stay concrete in D, so every function its D base chain
// leaves abstract (a Java abstract method, CL15a's declaration of an interface function) is implemented: by the
// class, its mixins or a nearer base, else by a stub here (a pending member of the class would have implemented it).
func (l *library) implementAbstracts() {
	if !l.validating() {
		return
	}
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		if t.DKind != "class" || hasWord(t.DMods, "abstract") || t.JavaKind != "class" || hasWord(t.Mods, "abstract") {
			return
		}
		have := l.ownFunctions(t)
		type decl struct {
			node     *ir.Node
			subst    map[string]string
			abstract bool
		}
		nearest := map[string]decl{}
		var keys []string
		cur, subst := t, map[string]string{}
		for depth := 0; depth < 32; depth++ {
			if cur.DKind != "class" || len(cur.Bases) == 0 {
				break
			}
			sup := l.typeOfSig(cur.Super)
			if sup == nil {
				break
			}
			n := l.calls.nodes[sup.id]
			if n == nil || n.DKind != "class" {
				break
			}
			subst = substFor(n, cur.Bases[0], subst)
			level := map[string]bool{}
			for k := range l.ownFunctions(n) {
				level[k] = true // its own functions and its mixins' defaults, in its own spelling
			}
			for _, m := range n.Members {
				if m.K != "Method" || m.Role != "method" || hasWord(m.Mods, "static") || len(m.TypeParams) > 0 {
					continue
				}
				var ps []string
				for _, p := range paramTypes(m) {
					ps = append(ps, normType(substitute(p, subst)))
				}
				k := dNameOf(m) + "(" + normType(strings.Join(ps, ",")) + ")"
				if _, seen := nearest[k]; seen {
					continue
				}
				abstract := hasWord(m.DMods, "abstract") || hasWord(m.Mods, "abstract") ||
					m.Body == nil && n.JavaKind == "class"
				nearest[k] = decl{m, subst, abstract}
				keys = append(keys, k)
			}
			for k := range level {
				if _, seen := nearest[k]; !seen {
					nearest[k] = decl{nil, subst, false}
				}
			}
			cur = n
		}
		for _, k := range keys {
			d := nearest[k]
			if !d.abstract || have[k] {
				continue
			}
			have[k] = true
			m := &ir.Node{K: "Method", Role: "method", Name: dNameOf(d.node), DName: dNameOf(d.node),
				DType: substitute(d.node.DType, d.subst), Element: d.node.Element + "@" + strings.TrimPrefix(t.Sym, "T:"),
				Implicit: true, By: "compile-library", DMods: []string{"override"}}
			for i, p := range d.node.Params {
				name := fmt.Sprintf("p%d", i)
				m.Params = append(m.Params, &ir.Node{K: "Param", Name: name, DName: name,
					DType: substitute(p.DType, d.subst), Implicit: true})
				l.importWords(t, substitute(p.DType, d.subst))
			}
			l.importWords(t, m.DType)
			m.Body = stubBody("CL33: " + d.node.Element + " is abstract in the D base chain and " + t.Element +
				" doesn't implement it (its member is pending)")
			addImportEntry(t, "compilerStub="+l.stubHelper()+".compilerStub")
			t.Members = append(t.Members, m)
			l.census.synthesized++
			l.analysis.note("CL33", m.Element)
		}
	})
}

// qualifyCopied is CL25 for CL26's copies: a default method copied into a class names the interface's members the
// way its mixin did, an instance call through `this` (a parameter may share the method's name: Spliterator's
// hasCharacteristics(int characteristics) calls characteristics()), a static through the interface.
func (l *library) qualifyCopied(t, m *ir.Node) string {
	if !l.validating() {
		return ""
	}
	if !strings.Contains(m.Element, "@") || m.By != "compile-library" {
		return ""
	}
	iface, _, _ := strings.Cut(m.Element, "#")
	in := l.calls.nodes[iface]
	if in == nil || in.DKind != "interface" {
		return ""
	}
	why := ""
	// a generic interface is spelled through the instance the class implements (V5: the bare template has no members)
	ispell := dNameOf(in)
	if len(in.TypeParams) > 0 {
		for _, b := range t.Bases {
			if name, _ := templateArgsOf(b); lastPart(name) == dNameOf(in) {
				ispell = b
			}
		}
	}
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		switch {
		case n.K == "DCall" && n.Recv == nil && strings.HasPrefix(n.Sym, "M:") && n.Callee != "" &&
			!strings.Contains(n.Callee, "."):
			owner, _, _ := splitSym(n.Sym)
			_, _, x := l.calls.member(libCanonical(owner), n.Sym)
			if x == nil {
				return true
			}
			if hasWord(x.Mods, "private") && libCanonical(owner) == iface {
				// D checks a mixin's access from the interface's module; the copy is the class's own code
				why = "CL26p: the default method calls " + iface + "'s private " + dNameOf(x)
			}
			if hasWord(x.Mods, "static") {
				if olt := l.types[libCanonical(owner)]; olt != nil && olt.id != iface {
					spelled, imp := l.calls.spelled(olt)
					n.Callee = spelled + "." + n.Callee
					addForcedImport(t, imp)
				} else {
					n.Callee = ispell + "." + n.Callee
				}
			} else {
				n.Recv = &ir.Node{K: "This", T: "L" + strings.ReplaceAll(strings.TrimPrefix(t.Sym, "T:"), ".", "/") + ";",
					Implicit: true}
			}
			l.analysis.note("CL25", m.Element)
		case n.K == "GetStatic" && memberOwner(n.Sym) == strings.TrimPrefix(in.Sym, "T:"):
			name := n.DName
			if name == "" {
				name = lastPart(n.Callee)
			}
			n.Callee = ispell + "." + name
			l.analysis.note("CL25", m.Element)
		}
		return true
	})
	return why
}

// bodyRefusal is the G9 body rules the lowering doesn't apply itself, checked on the lowered body before its
// attributes are inferred ("" when it passes):
//
//	CL34 (V3)  a this(...) call whose arguments' static types are the calling constructor's own parameters: Java's
//	           upcast picked another constructor, but the lowering drops the upcast, so D resolves to the caller
//	           ("cyclic constructor call", JarEntry(JarEntry) calling this((ZipEntry) je));
//	CL35 (V11) R23's Any is a struct: a value of Any isn't compared with `is` (AnyIsNull is the form), isn't cast to
//	           a class, and an Any[] isn't initialized or returned from another array type.
func (l *library) bodyRefusal(t, m *ir.Node) string {
	if !l.validating() {
		return ""
	}
	self := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
	anyLocal := map[string]bool{}
	for _, p := range m.Params {
		if normType(p.DType) == "Any" {
			anyLocal[p.Local] = true
		}
	}
	isAnyValue := func(n *ir.Node) bool {
		for n != nil && n.K == "Conv" && n.Implicit {
			n = n.X
		}
		return n != nil && n.K == "Local" && anyLocal[n.Local]
	}
	_, _, own := splitSym(m.Sym)
	ownParams := own
	if i := strings.Index(ownParams, ")"); i >= 0 {
		ownParams = ownParams[:i+1]
	}
	why := ""
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if why != "" {
			return false
		}
		if (n.K == "Call" || n.K == "DCall" || n.K == "CtorCall" || n.K == "New") && why == "" {
			func() {
				if !strings.HasPrefix(n.Sym, "M:") || n.Text != "" {
					return
				}
				_, _, target := l.calls.member(libCanonical(memberOwner(n.Sym)), n.Sym)
				if target == nil || target.K != "Method" {
					return
				}
				var ps []*ir.Node
				for _, p := range target.Params {
					if !(p.Implicit && (p.Local == "F" || p.Local == "N")) {
						ps = append(ps, p)
					}
				}
				if amb := l.ambiguousCall(n, target); amb != "" {
					why = amb
					return
				}
				for i, a := range n.Args {
					if i >= len(ps) || len(target.TypeParams) > 0 {
						break
					}
					x := a
					for x.K == "Conv" && x.Implicit {
						x = x.X
					}
					if bad := l.instanceMismatch(l.javaToD(x.T), ps[i].DType); bad != "" && !strings.Contains(ps[i].DType, "!(T") {
						why = "CL37: argument " + bad + " (D's template instances are unrelated classes)"
					}
					if normType(ps[i].DType) == "Any" && (x.K == "Call" || x.K == "DCall") && strings.HasPrefix(x.Sym, "M:") {
						// a type parameter's value of a wildcard instance (Iterator<?>'s next()) is D's Object, no Any
						owner := libCanonical(memberOwner(x.Sym))
						if _, on, xt := l.calls.member(owner, x.Sym); on != nil && xt != nil {
							for _, tp := range on.TypeParams {
								if normType(xt.DType) == dNameOf(tp) {
									why = "CL35: passes a type parameter's value (" + dNameOf(tp) + " of " + owner +
										") where R23's Any is expected"
								}
							}
						}
					}
				}
			}()
		}
		if n.DType != "" && why == "" {
			scope := self
			if t.DKind == "interface" && hasWord(m.Mods, "default") {
				scope = nil // a default body is printed in the Defaults mixin: the bare name is no instance there
			}
			if raw := l.rawTemplate(scope, n.DType); raw != "" {
				why = "CL36: " + raw + " names a template without arguments (a Java raw type)"
				return false
			}
		}
		if n.K == "This" && n.Depth > 0 && self != nil && self.hoisted && !localDepth(m.Body, n) {
			why = "CL43: names its outer instance, but R13 declares " + self.dname + " at module level"
			return false
		}
		switch n.K {
		case "Var", "Hoist":
			if n.Init != nil && strings.Contains(n.DType, "!") {
				x := n.Init
				for x.K == "Conv" && x.Implicit {
					x = x.X
				}
				if bad := l.instanceMismatch(l.javaToD(x.T), n.DType); bad != "" {
					why = "CL37: initializes " + bad + " (D's template instances are unrelated classes)"
					return false
				}
			}
			if normType(n.DType) == "Any" && n.Local != "" {
				anyLocal[n.Local] = true
			}
			if normType(n.DType) == "Any[]" && n.Init != nil && n.Init.T != "" && n.Init.T != "[Ljava/lang/Object;" &&
				n.Init.T != "N" {
				why = "CL35: an Any[] (R23) initialized from " + n.Init.T
			}
		case "Assign":
			if n.Rhs != nil && n.Rhs.T == "Ljava/lang/String;" && n.Lhs != nil && n.Lhs.T != "Ljava/lang/String;" &&
				strings.HasPrefix(n.Lhs.T, "L") {
				why = "CL35: R14's string assigned to a " + n.Lhs.T + " (a string is no class in D)"
			}
		case "Is":
			if isAnyValue(n.L) || isAnyValue(n.R) {
				why = "CL35: `is` on R23's Any (a struct)"
			}
		case "Cast", "DynCast":
			if isAnyValue(n.X) {
				why = "CL35: a cast of R23's Any (a struct) to a class"
			}
		case "Return":
			if n.X != nil && n.X.T == "Ljava/lang/String;" && normType(m.DType) != "string" &&
				strings.HasPrefix(m.Returns, "L") && m.Returns != "Ljava/lang/String;" {
				why = "CL35: R14's string returned as a " + m.Returns + " (a string is no class in D)"
				return false
			}
			if n.X != nil && why == "" && strings.Contains(m.DType, "!") {
				if bad := l.instanceMismatch(l.javaToD(n.X.T), m.DType); bad != "" {
					why = "CL37: returns " + bad + " (D's template instances are unrelated classes)"
					return false
				}
			}
			if n.X != nil && normType(m.DType) == "Any[]" && n.X.T != "" && n.X.T != "[Ljava/lang/Object;" && n.X.T != "N" {
				why = "CL35: an Any[] (R23) returned from " + n.X.T
			}
		case "New", "DNew":
			spelled := n.DType
			if n.K == "DNew" {
				spelled = n.Callee
			}
			if spelled != "" && !strings.Contains(spelled, "!") {
				inside := func(lt *libType) bool {
					for c := self; c != nil; c = c.outer {
						if c == lt {
							return true
						}
					}
					return false
				}
				if lt := l.libTypeNamed(spelled); lt != nil && lastPart(spelled) == lt.dname && !inside(lt) {
					if tn := l.calls.nodes[lt.id]; tn != nil && len(tn.TypeParams) > 0 {
						why = "CL36: `new " + spelled + "` names a template without arguments (Java's raw type)"
					}
				}
			}
		case "CtorCall":
			if n.Kind != "this" || m.Role != "ctor" || n.Sym == m.Sym || ownParams == "" {
				return true
			}
			var args []string
			for _, a := range n.Args {
				x := a
				for x.K == "Conv" && x.Implicit {
					x = x.X
				}
				args = append(args, ir.Erase(x.T, nil))
			}
			if "("+strings.Join(args, "")+")" == ownParams {
				why = "CL34: this(...) with the constructor's own parameter types resolves to itself in D " +
					"(Java's upcast picked " + n.Sym + ")"
			}
		}
		return true
	})
	return why
}

// memberOwner is the declaring type of a member symbol: M:owner.name(desc)ret or F:owner.name:desc.
func memberOwner(sym string) string {
	if strings.HasPrefix(sym, "M:") {
		owner, _, _ := splitSym(sym)
		return owner
	}
	s := strings.TrimPrefix(sym, "F:")
	if i := strings.IndexByte(s, ':'); i >= 0 {
		s = s[:i]
	}
	if i := strings.LastIndexByte(s, '.'); i >= 0 {
		return s[:i]
	}
	return ""
}

// javaToD is a Java generic signature's D spelling as the declaration passes spell type arguments (R5's boxes as
// their primitives, R14's string, a wildcard as Object), or "" when it names something this doesn't spell.
func (l *library) javaToD(sig string) string {
	sig = strings.TrimPrefix(sig, "!") // javac's captured wildcards: !*, !+X, !-X
	switch {
	case sig == "Ljava/lang/Object;" || sig == "*":
		return "Object"
	case sig == "Ljava/lang/String;":
		return "string"
	case strings.HasPrefix(sig, "+"):
		return l.javaToD(sig[1:])
	case strings.HasPrefix(sig, "-"):
		return "Object"
	case strings.HasPrefix(sig, "T") && strings.HasSuffix(sig, ";"):
		return sig[1 : len(sig)-1]
	}
	if prim, ok := map[string]string{"Ljava/lang/Integer;": "int", "Ljava/lang/Long;": "long",
		"Ljava/lang/Double;": "double", "Ljava/lang/Boolean;": "bool"}[sig]; ok {
		return prim
	}
	if !strings.HasPrefix(sig, "L") || !strings.HasSuffix(sig, ";") {
		return ""
	}
	body := sig[1 : len(sig)-1]
	name, args := body, ""
	if i := strings.IndexByte(body, '<'); i >= 0 {
		name, args = body[:i], body[i+1:strings.LastIndexByte(body, '>')]
	}
	lt := l.types[libCanonical(strings.ReplaceAll(name, "/", "."))]
	if lt == nil || lt.refused != "" || lt.lang != "" {
		return ""
	}
	if args == "" {
		return lt.dname
	}
	var out []string
	for _, a := range splitJavaArgs(args) {
		d := l.javaToD(a)
		if d == "" {
			return ""
		}
		out = append(out, d)
	}
	return lt.dname + "!(" + strings.Join(out, ", ") + ")"
}

// splitJavaArgs splits a generic signature's type arguments ("Ljava/util/List<TE;>;TK;*").
func splitJavaArgs(s string) []string {
	var out []string
	for i := 0; i < len(s); {
		j := i
		for j < len(s) && (s[j] == '+' || s[j] == '-' || s[j] == '[' || s[j] == '!') {
			j++
		}
		switch {
		case j < len(s) && s[j] == '*':
			j++
		case j < len(s) && (s[j] == 'L' || s[j] == 'T'):
			depth := 0
			for ; j < len(s); j++ {
				if s[j] == '<' {
					depth++
				} else if s[j] == '>' {
					depth--
				} else if s[j] == ';' && depth == 0 {
					j++
					break
				}
			}
		default:
			j++
		}
		out = append(out, s[i:j])
		i = j
	}
	return out
}

// instanceMismatch is CL37 (V11 on instances): a value whose D type is an instance of a template (or derives from
// one) where another instance of the same template is expected doesn't convert, since D's instances are unrelated
// classes (Java's wildcard `CountedCompleter<?>` is CountedCompleter!Object; a LongCumulateTask is a
// CountedCompleter!Void). It reports the two spellings, or "" when they convert or aren't known.
func (l *library) instanceMismatch(have, want string) string {
	if have == "" || want == "" || !strings.Contains(want, "!") {
		return ""
	}
	if !strings.Contains(have, "!") {
		if lt := l.libTypeNamed(have); lt != nil {
			if n := l.calls.nodes[lt.id]; n != nil && len(n.TypeParams) > 0 {
				return "" // a raw use: its D spelling isn't known here
			}
		}
	}
	if sameSpelling(have, want) {
		return ""
	}
	wname, _ := templateArgsOf(normType(want))
	related := false
	for _, s := range append([]string{have}, sortedKeys(l.supertypes(have))...) {
		if sameSpelling(s, want) {
			return ""
		}
		if name, _ := templateArgsOf(s); lastPart(name) == lastPart(wname) {
			related = true
		}
	}
	if !related {
		return ""
	}
	return have + " is no " + want
}

// instanceStatics is CL38 (V5): a constant of a generic type is spelled through an instance of it (`Spliterator.SIZED`
// names the bare template, which has no members); inside the template, or a type nested in it, the bare name is the
// current instance and stays.
func (l *library) instanceStatics(t, m *ir.Node) {
	if !l.validating() {
		return
	}
	self := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
	ir.Walk(m, "", func(_ string, n *ir.Node) bool {
		if n.K != "GetStatic" || !strings.HasPrefix(n.Sym, "F:") {
			return true
		}
		olt := l.types[libCanonical(memberOwner(n.Sym))]
		if olt == nil {
			return true
		}
		on := l.calls.nodes[olt.id]
		if on == nil || len(on.TypeParams) == 0 {
			return true
		}
		if n.C != "" && (isPrimSig(n.T) || n.T == "Ljava/lang/String;") {
			// a constant variable: javac inlines its value (JLS 13.1), and so does D, without naming the template
			// (an instance named in a body can close a template cycle DMD can't order)
			*n = ir.Node{K: "Lit", T: n.T, C: n.C, Implicit: n.Implicit, P: n.P, Rules: n.Rules, By: n.By}
			l.analysis.note("CL38", m.Element)
			return true
		}
		if n.Callee == "" || strings.Contains(n.Callee, "!") {
			return true
		}
		for c := self; c != nil; c = c.outer {
			if c == olt {
				return true
			}
			if c.hoisted {
				break // R13: a hoisted member type is module-level, outside its outer template
			}
		}
		prefix, name := "", n.Callee
		if i := strings.LastIndex(n.Callee, "."); i >= 0 {
			prefix, name = n.Callee[:i], n.Callee[i+1:]
		}
		if lastPart(prefix) != olt.dname {
			return true
		}
		constant := false
		for _, f := range on.Members {
			if f.K == "Field" && f.Sym == n.Sym && (f.Storage == ir.StorageConstant || f.C != "") {
				constant = true
			}
		}
		if !constant {
			return true
		}
		objs := make([]string, len(on.TypeParams))
		for i := range objs {
			objs[i] = "Object"
		}
		n.Callee = prefix + "!(" + strings.Join(objs, ", ") + ")." + name
		l.analysis.note("CL38", m.Element)
		return true
	})
}

// importAs gives t the imports a spelling taken from another declaration needs: each name the other declaration's
// type imports is bound to the same symbol (Cipher's Provider is java.security.Provider), the rest by importWords.
func (l *library) importAs(t, from *ir.Node, spelling string) {
	bound := map[string]bool{}
	for _, imp := range t.Imports {
		name, _, _ := strings.Cut(strings.TrimPrefix(imp, "!"), "=")
		bound[name] = true
	}
	for _, w := range libWordRe.FindAllString(spelling, -1) {
		if bound[w] {
			continue
		}
		for c := from; c != nil; c = nil {
			for _, imp := range c.Imports {
				name, _, _ := strings.Cut(strings.TrimPrefix(imp, "!"), "=")
				if name == w {
					addForcedImport(t, strings.TrimPrefix(imp, "!"))
					bound[w] = true
				}
			}
		}
	}
	l.importWords(t, spelling)
}

// defaultsImports are the import declarations a Defaults body's text needs (CL14i's import half): the names the
// interface imports that the text uses, its own name left out ("" when none).
func defaultsImports(t *ir.Node, text string, indent string) string {
	named := codeIdentifiers(text)
	var lines []string
	seen := map[string]bool{}
	for _, imp := range t.Imports {
		name, symbol, _ := strings.Cut(strings.TrimPrefix(imp, "!"), "=")
		if strings.HasPrefix(name, "#") || !named[name] || name == dNameOf(t) || seen[name] || !strings.Contains(symbol, ".") {
			continue
		}
		seen[name] = true
		line := indent + "import " + headPart(symbol) + " : " + name + ";"
		if lastPart(symbol) != name {
			line = indent + "import " + headPart(symbol) + " : " + name + " = " + lastPart(symbol) + ";"
		}
		lines = append(lines, line)
	}
	sort.Strings(lines)
	return strings.Join(lines, "\n")
}

// withBodyImports is CL14i inside a default method (V1): a Defaults body is evaluated in the class that mixes it in,
// so the names its body uses (UnsupportedOperationException in Iterator's remove, StreamSupport in Collection's
// stream) are imported inside the function body. A module-level import changes the order DMD analyses the modules in
// (ForkJoinTask!Void and CompletableFuture's AsyncRun: "cannot infer abstract attribute due to circular
// dependencies"), and an import in the mixin template is processed while the mixing class is analysed
// (ConcurrentHashMap's EntrySetView: "has forward references"); a function's imports wait for its body.
func withBodyImports(t, m *ir.Node, text string) string {
	open := strings.Index(text, "\n{\n")
	if open < 0 {
		return text
	}
	rest := text[open+3:]
	indent := rest[:len(rest)-len(strings.TrimLeft(rest, " "))]
	imports := defaultsImports(t, rest, indent)
	// the names a local class's own Defaults mixin spells in its signatures (CL45: Enumeration's asIterator
	// iterator mixes Iterator's Defaults, whose forEachRemaining names Consumer)
	if m != nil && m.Facts[bodyImportsFact] != "" {
		var extra []string
		for _, entry := range strings.Split(m.Facts[bodyImportsFact], ",") {
			name, symbol, _ := strings.Cut(entry, "=")
			line := indent + "import " + headPart(symbol) + " : " + name + ";"
			if !strings.Contains(imports, line) {
				extra = append(extra, line)
			}
		}
		sort.Strings(extra)
		if len(extra) > 0 {
			if imports != "" {
				imports += "\n"
			}
			imports += strings.Join(extra, "\n")
		}
	}
	if imports == "" {
		return text
	}
	return text[:open+3] + imports + "\n" + rest
}

// bodyImportsFact is the fact key under which a default method carries the NAME=symbol imports its body needs
// beyond the names its text spells (CL45).
const bodyImportsFact = "compile-library.bodyImports"

// instanceSpelling is how a Defaults body names its interface (V5): a generic interface through the instance its
// type parameters (the mixin's aliases) make, since the mixing class's scope sees the bare template.
func instanceSpelling(t *ir.Node) string {
	if len(t.TypeParams) == 0 {
		return dNameOf(t)
	}
	var ps []string
	for _, tp := range t.TypeParams {
		ps = append(ps, dNameOf(tp))
	}
	return dNameOf(t) + "!(" + strings.Join(ps, ", ") + ")"
}

// isPrimSig reports a JVM primitive descriptor.
func isPrimSig(t string) bool { return len(t) == 1 && strings.Contains("ZBCSIJFD", t) }

// boundViolated reports whether a probe's arguments break a type parameter's Java bound: a parameter bounded by a
// library type (other than Object) that the probe instantiates with Object.
func (l *library) boundViolated(t *ir.Node, args []string) bool {
	if !l.validating() {
		return false
	}
	for i, tp := range t.TypeParams {
		if i >= len(args) || args[i] != "Object" {
			continue
		}
		for _, b := range tp.Bounds {
			if b == "" || b == "Ljava/lang/Object;" {
				continue
			}
			if l.typeOfSig(b) != nil {
				return true
			}
		}
	}
	return false
}

// typeParamBounds are the D spellings of the Java bounds of a type's (and a method's) type parameters, by name.
func (l *library) typeParamBounds(nodes ...*ir.Node) map[string]string {
	out := map[string]string{}
	for _, n := range nodes {
		if n == nil {
			continue
		}
		for _, tp := range n.TypeParams {
			for _, b := range tp.Bounds {
				if d := l.javaToD(b); d != "" && d != "Object" {
					out[dNameOf(tp)] = d
					break
				}
			}
		}
	}
	return out
}

// throwableAmbiguity is CL40 (V3, CL6 generalized): R8 gives a Throwable's constructor `string file = __FILE__,
// size_t line = __LINE__`, so one taking (String) answers a call with two strings as (reason, file), exactly as
// another taking (String, String) does: D reports "matches multiple overloads exactly"
// (InvalidClassException(String) beside (String, String)). The constructor whose Java parameters and a string make
// another's Java parameters takes no file and line; its super(...) passes __FILE__ and __LINE__.
func (l *library) throwableAmbiguity() {
	if !l.validating() {
		return
	}
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		var ctors []*ir.Node
		for _, m := range t.Members {
			if m.K == "Method" && m.Role == "ctor" && m.Origin != "mandated" {
				ctors = append(ctors, m)
			}
		}
		javaParams := func(m *ir.Node) []string {
			var out []string
			for _, p := range m.Params {
				if !(p.Implicit && (p.Local == "F" || p.Local == "N")) {
					out = append(out, normType(p.DType))
				}
			}
			return out
		}
		hasFileLine := func(m *ir.Node) bool {
			for _, p := range m.Params {
				if p.Implicit && p.Local == "F" {
					return true
				}
			}
			return false
		}
		for _, a := range ctors {
			if !hasFileLine(a) || len(javaParams(a)) == 0 {
				// C3: the no-argument constructor keeps its file and line, printed as R8's template and protected
				// (line, file) constructor, which no (String) constructor makes ambiguous
				continue
			}
			widened := append(javaParams(a), "string")
			for _, b := range ctors {
				if a != b && strings.Join(javaParams(b), ",") == strings.Join(widened, ",") {
					var kept []*ir.Node
					for _, p := range a.Params {
						if !(p.Implicit && (p.Local == "F" || p.Local == "N")) {
							kept = append(kept, p)
						}
					}
					a.Params = kept
					l.analysis.note("CL40", a.Element)
					break
				}
			}
		}
	})
}

// helperShadowed reports whether a lowered body calls a body helper (B20's division, B31's checkIndex, ...) whose D
// name the class itself declares, so D's lookup finds the class's member instead (V7, CL41).
func (l *library) helperShadowed(t, m *ir.Node) string {
	if !l.validating() {
		return ""
	}
	own := map[string]bool{}
	for _, x := range t.Members {
		if x.K == "Method" {
			own[dNameOf(x)] = true
		}
	}
	// CL95: an inherited function of the name hides the body's import too (HeapByteBuffer's checkIndex(i) is
	// Buffer's)
	seen := map[*libType]bool{}
	for b := l.typeOfSig(t.Super); b != nil && !seen[b]; b = l.superOf(b) {
		seen[b] = true
		if n := l.declaredNode(l.final, b.id); n != nil {
			for _, x := range n.Members {
				if x.K == "Method" && x.Role == "method" {
					own[dNameOf(x)] = true
				}
			}
		}
	}
	why := ""
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if why != "" {
			return false
		}
		name := ""
		switch {
		case n.K == "CheckedIndex":
			name = tables.HelperOf("checkIndex").Function
		case n.K == "DCall" && n.Text == "" && n.Recv == nil && !strings.Contains(n.Callee, "."):
			for _, h := range tables.T().Helpers.Helpers {
				if h.Function == n.Callee {
					name = h.Function
				}
			}
		}
		if name != "" && own[name] {
			why = "CL41: the body helper " + name + " is shadowed by the class's own " + name
		}
		return true
	})
	return why
}

// valueParams are a template's type parameters that some instance D compiles binds to a value type (R5's primitive
// for a boxed argument, R23's Any, a Nullable): there, `x is null` and `return null` over the parameter don't compile.
func (l *library) valueParams(lt *libType) map[string]bool {
	if l.valueArgs == nil {
		l.valueArgs = map[*libType]map[string]bool{}
		for it, byArgs := range l.instances() {
			n := l.calls.nodes[it.id]
			if n == nil {
				continue
			}
			for _, args := range byArgs {
				for i, a := range args {
					a = normType(a)
					if i < len(n.TypeParams) && (dPrimitive(a) || a == "Any" || strings.HasPrefix(a, "Nullable")) {
						if l.valueArgs[it] == nil {
							l.valueArgs[it] = map[string]bool{}
						}
						l.valueArgs[it][dNameOf(n.TypeParams[i])] = true
					}
				}
			}
		}
	}
	return l.valueArgs[lt]
}

// valueRefusal is CL42 (V11 on instances): a body of a template that compares a value of a type parameter with null,
// or returns null for it, where an instance binds the parameter to a value type (ConcurrentHashMap's `get(key) !=
// null` with V = bool, CountedCompleter's `return null` for T = int).
func (l *library) valueRefusal(t, m *ir.Node) string {
	if !l.validating() {
		return ""
	}
	lt := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
	if lt == nil || len(t.TypeParams) == 0 {
		return ""
	}
	vp := l.valueParams(lt)
	if len(vp) == 0 {
		return ""
	}
	locals := map[string]string{}
	for _, p := range m.Params {
		locals[p.Local] = normType(p.DType)
	}
	paramOf := func(n *ir.Node) string {
		for n != nil && n.K == "Conv" && n.Implicit {
			n = n.X
		}
		if n == nil {
			return ""
		}
		switch n.K {
		case "Local":
			return locals[n.Local]
		case "Call", "DCall":
			if n.Recv != nil && n.Recv.K != "This" || !strings.HasPrefix(n.Sym, "M:") ||
				libCanonical(memberOwner(n.Sym)) != lt.id {
				return ""
			}
			if _, _, x := l.calls.member(lt.id, n.Sym); x != nil {
				return normType(x.DType)
			}
		}
		return ""
	}
	why := ""
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if why != "" {
			return false
		}
		switch n.K {
		case "Var", "Hoist":
			if n.Local != "" {
				locals[n.Local] = normType(n.DType)
			}
		case "Is":
			for _, side := range []*ir.Node{n.L, n.R} {
				if p := paramOf(side); vp[p] {
					why = "CL42: compares a " + p + " with null, and an instance binds " + p + " to a value type"
				}
			}
		case "Return":
			if n.X != nil && n.X.K == "Lit" && n.X.T == "N" && vp[normType(m.DType)] {
				why = "CL42: returns null for " + m.DType + ", which an instance binds to a value type"
			}
		}
		return true
	})
	return why
}

// localClasses applies the type rules to the local and anonymous classes a lowered body declares (B49, B50's lambda
// classes), which the declaration analysis never saw (they exist only once the body is lowered):
//
//	CL44 (V13) D infers no attribute for a local class's member functions, so an explicit constructor (a lambda's
//	           captures) would be @system and a @safe body can't call it: each function says @safe;
//	CL45 (V6)  a local class implements every interface function: an interface's defaults through its Defaults
//	           mixin (R3), Object's equals and hashCode, which Java inherits and D's interfaces redeclare, with
//	           Object's identity semantics, and any other one with a stub.
func (l *library) localClasses(t, m *ir.Node) string {
	if !l.validating() || m.Body == nil {
		return ""
	}
	why := ""
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if why != "" {
			return false
		}
		var d *ir.Node
		switch {
		case n.K == "LocalClass":
			d = n.Decl
		case n.K == "New" && n.Decl != nil:
			d = n.Decl
		}
		if d == nil || d.K != "Type" {
			return true
		}
		for _, x := range d.Members {
			if x.K == "Method" && x.Origin != "implicit" && !hasWord(x.Attrs, "@safe") && !hasWord(x.Attrs, "@trusted") &&
				!hasWord(x.Attrs, "@system") {
				x.Attrs = append(x.Attrs, "@safe")
				l.analysis.note("CL44", m.Element)
			}
		}
		if _, adapted := d.Facts[ir.AdapterFact]; adapted {
			// CL56: the class extends its interface's adapter, which mixes the Defaults in and forwards the root
			// class's equals, hashCode and toString; its other interfaces have neither (a second one is refused, R3)
			// and Java has the class implement their abstract methods, so nothing is mixed in or stubbed again
			l.analysis.note("CL56", m.Element+": "+d.Facts[ir.AdapterFact])
			l.overrideAdapterDefaults(d, d.Facts[ir.AdapterFact])
			return true
		}
		if d.DKind == "class" || d.DKind == "" {
			why = l.implementLocal(t, m, d)
		}
		return true
	})
	return why
}

// implementLocal is CL45 on one local class d declared in a body of t.
func (l *library) implementLocal(t, m, decl *ir.Node) string {
	// B50's lambda classes carry only their D base list: their Java interfaces are read back from it
	shadow := *decl
	d := &shadow
	if len(d.Interfaces) == 0 && d.Super == "" {
		for _, b := range d.Bases {
			if lt := l.libTypeNamed(b); lt != nil && lt.binary != "" {
				d.Interfaces = append(d.Interfaces, "L"+strings.ReplaceAll(lt.binary, ".", "/")+";")
			}
		}
	}
	var want []dsig
	l.interfaceFunctions(d, map[string]string{}, map[string]bool{}, &want, map[string]bool{})
	if len(want) == 0 {
		return ""
	}
	if t.DKind == "interface" && hasWord(m.Mods, "default") {
		l.mixinSignatureImports(m, d)
	}
	// CL47 (V6): two interface functions with one parameter list and results no single D function returns (R5's
	// int for Iterator<Integer>'s next() beside PrimitiveIterator.OfInt's Nullable!int next()): no D class implements
	// both, so the body declaring the class is stubbed
	rets := map[string]string{}
	for _, s := range want {
		k := s.name + "(" + normType(strings.Join(s.params, ",")) + ")"
		if r, ok := rets[k]; ok && !l.covariant(r, s.ret) && !l.covariant(s.ret, r) {
			return "CL47: the local class must implement " + s.name + " returning both " + r + " and " + s.ret
		}
		rets[k] = s.ret
	}
	have := l.ownFunctions(d)
	key := func(s dsig) string { return s.name + "(" + normType(strings.Join(s.params, ",")) + ")" }
	// R3: the interfaces whose defaults the class lacks mix their Defaults in
	for _, b := range d.Bases {
		lt := l.libTypeOfBase(d, b)
		if lt == nil {
			continue
		}
		in := l.calls.nodes[lt.id]
		if in == nil || in.DKind != "interface" || !hasDefaults(in) || in == t || t.DKind == "interface" {
			// a lambda inside the interface's own default method (DoubleUnaryOperator#compose) can't mix the
			// interface's Defaults in: the mixin would contain itself ("recursive mixin instantiation"); and a
			// local class inside any interface's default body is printed in that interface's mixin, where the
			// names another Defaults' signatures use (Iterator's Consumer) aren't imported: its defaults are
			// stubbed below
			continue
		}
		mixin := b + ".Defaults"
		if name, args := templateArgsOf(b); len(args) > 0 {
			mixin = name + "!(" + strings.Join(args, ", ") + ").Defaults!(" + strings.Join(args, ", ") + ")"
		}
		conflict := false
		sub := substFor(in, b, nil)
		for _, x := range in.Members {
			if x.K == "Method" && hasWord(x.Mods, "default") && x.Body != nil {
				var ps []string
				for _, p := range paramTypes(x) {
					ps = append(ps, substitute(p, sub))
				}
				if have[dNameOf(x)+"("+normType(strings.Join(ps, ","))+")"] {
					conflict = true // CL26's case: the class overrides a default; the others are stubbed below
				}
			}
		}
		if conflict || hasWord(decl.Mixins, mixin) {
			continue
		}
		decl.Mixins = append(decl.Mixins, mixin)
		for _, x := range in.Members { // the defaults' signatures are spelled in the mixing module
			if x.K == "Method" && hasWord(x.Mods, "default") && x.Body != nil {
				l.importAs(t, in, substitute(x.DType, sub))
				for _, p := range paramTypes(x) {
					l.importAs(t, in, substitute(p, sub))
				}
			}
		}
		for k := range l.ownFunctions(&ir.Node{K: "Type", Mixins: []string{mixin}, Bases: d.Bases, Super: d.Super,
			Interfaces: d.Interfaces}) {
			have[k] = true
		}
		l.analysis.note("CL45", m.Element+": "+mixin)
	}
	for _, s := range want {
		k := key(s)
		if have[k] {
			continue
		}
		have[k] = true
		x := &ir.Node{K: "Method", Role: "method", Name: s.name, DName: s.name, DType: s.ret, Implicit: true,
			By: "compile-library", Element: s.element + "@" + m.Element, Attrs: []string{"@safe"}}
		for i, p := range s.params {
			name := fmt.Sprintf("p%d", i)
			x.Params = append(x.Params, &ir.Node{K: "Param", Name: name, DName: name, DType: p, Implicit: true})
			l.importAs(t, l.calls.nodes[s.from], p)
		}
		l.importAs(t, l.calls.nodes[s.from], s.ret)
		switch {
		case s.name == "equals" && len(s.params) == 1 && normType(s.params[0]) == "Object":
			x.Body = &ir.Node{K: "Block", Kind: "lines", Names: []string{"return this is p0;"}, Implicit: true}
		case s.name == "hashCode" && len(s.params) == 0 && normType(s.ret) == "int":
			x.Body = &ir.Node{K: "Block", Kind: "lines", Names: []string{"return cast(int) toHash();"}, Implicit: true}
		default:
			x.Body = stubBody("CL45: " + s.element + " is not implemented by the local class in " + m.Element)
			addImportEntry(t, "compilerStub="+l.stubHelper()+".compilerStub")
		}
		decl.Members = append(decl.Members, x)
		l.analysis.note("CL45", x.Element)
	}
	return ""
}

// rawTemplate is a spelling's first use of a generic library template without arguments where the bare name isn't
// the current instance: qualified (`Subject.SecureSet`), or outside the template ("" when none). CL36.
func (l *library) rawTemplate(self *libType, spelling string) string {
	idx := libWordRe.FindAllStringIndex(spelling, -1)
	for i, ix := range idx {
		w := spelling[ix[0]:ix[1]]
		if ix[1] < len(spelling) && (spelling[ix[1]] == '!' || spelling[ix[1]] == '.') {
			continue
		}
		qualified := ix[0] > 0 && spelling[ix[0]-1] == '.'
		lt := l.libTypeNamed(w)
		if lt == nil || lt.dname != w {
			continue
		}
		n := l.calls.nodes[lt.id]
		if n == nil || len(n.TypeParams) == 0 {
			continue
		}
		inside := false
		for c := self; c != nil && !qualified; c = c.outer {
			if c == lt {
				inside = true
			}
			if c.hoisted {
				break
			}
		}
		_ = i
		if !inside {
			return w
		}
	}
	return ""
}

// localDepth reports whether a This node sits inside a local or anonymous class of the body, where its depth counts
// the local classes (CL43 judges only the member's own outer instance).
func localDepth(body, this *ir.Node) bool {
	found := false
	var walk func(n *ir.Node, local bool)
	walk = func(n *ir.Node, local bool) {
		if n == nil || found {
			return
		}
		if n == this {
			found = local
			return
		}
		inner := local || n.K == "LocalClass" || (n.K == "New" && n.Decl != nil)
		for _, c := range n.Children() {
			walk(c.Node, inner)
		}
	}
	walk(body, false)
	return found
}

// withoutDefaultsBodies is a module's text without the bodies of its R3 `mixin template Defaults` functions, for the
// module-level import list (CL14i): those bodies import what they name themselves (withBodyImports), and a module
// import only they need adds an edge to DMD's analysis order (DoubleStream's mapMulti lambda importing SpinedBuffer
// and WhileOps closed the ForkJoinTask!Void cycle again for RecursiveAction).
func withoutDefaultsBodies(text string) string {
	lines := strings.Split(text, "\n")
	var out []string
	inDefaults, depth, bodyDepth := false, 0, -1
	for _, line := range lines {
		t := strings.TrimSpace(line)
		if !inDefaults && strings.HasPrefix(t, "mixin template Defaults(") {
			inDefaults, depth = true, 0
			out = append(out, line)
			continue
		}
		if !inDefaults {
			out = append(out, line)
			continue
		}
		opens, closes := strings.Count(line, "{"), strings.Count(line, "}")
		if t == "{" && depth == 1 && bodyDepth < 0 {
			bodyDepth = depth // a function body of the template begins
		}
		if bodyDepth < 0 || depth < bodyDepth || t == "{" && depth == bodyDepth {
			out = append(out, line)
		}
		depth += opens - closes
		if bodyDepth >= 0 && depth <= bodyDepth {
			bodyDepth = -1
		}
		if depth <= 0 && closes > 0 {
			inDefaults = false
		}
	}
	return strings.Join(out, "\n")
}

// ambiguousCall is CL46 (V3): a one-argument call whose argument converts to the parameters of two overloads of
// the name the receiver's type offers, with neither an exact match: Java picks the most specific, D reports "matches
// multiple overloads after implicit conversions" (SpliteratorOfInt's forEachRemaining with a NodeBuilderOfInt, which
// is an IntConsumer and a Consumer!int). "" when the call resolves.
func (l *library) ambiguousCall(n, target *ir.Node) string {
	if n.Recv == nil || len(n.Args) != 1 || target.Role != "method" {
		return ""
	}
	recv := l.javaToD(n.Recv.T)
	arg := n.Args[0]
	for arg.K == "Conv" && arg.Implicit {
		arg = arg.X
	}
	have := l.javaToD(arg.T)
	if recv == "" || have == "" {
		return ""
	}
	name := dNameOf(target)
	params := map[string]bool{}
	for _, s := range append([]string{recv}, sortedKeys(l.supertypes(recv))...) {
		lt := l.libTypeNamed(s)
		if lt == nil {
			continue
		}
		on := l.calls.nodes[lt.id]
		if on == nil {
			continue
		}
		sub := instanceSubst(on, s)
		for _, m := range on.Members {
			if m.K == "Method" && m.Role == "method" && dNameOf(m) == name && len(m.TypeParams) == 0 {
				if ps := paramTypes(m); len(ps) == 1 {
					params[canonicalSpelling(substitute(ps[0], sub))] = true
				}
			}
		}
	}
	supers := l.supertypes(have)
	var accepts []string
	for p := range params {
		if p == canonicalSpelling(have) {
			return "" // an exact match wins
		}
		for s := range supers {
			if canonicalSpelling(s) == p {
				accepts = append(accepts, p)
				break
			}
		}
	}
	if len(accepts) < 2 {
		return ""
	}
	sort.Strings(accepts)
	return "CL46: " + have + " converts to " + strings.Join(accepts, " and ") + ", " + name + "'s overloads (D finds the call ambiguous)"
}

// bodyRegions are the line ranges [open, close] of the function bodies in a printed module region: a `{` line opening
// a function (its previous line is no aggregate head, mixin template, static if/else or attribute block) inside the
// module or an aggregate scope, to its matching `}` line.
func bodyRegions(lines []string) [][2]int {
	var out [][2]int
	type frame struct{ body bool }
	var stack []frame
	prev := ""
	for i, line := range lines {
		t := strings.TrimSpace(line)
		inBody := false
		for _, f := range stack {
			if f.body {
				inBody = true
				break
			}
		}
		if t == "{" {
			isScope := scopeHead(prev)
			if !inBody && !isScope {
				stack = append(stack, frame{body: true})
				out = append(out, [2]int{i, -1})
			} else {
				stack = append(stack, frame{body: inBody})
			}
		} else if t == "}" {
			if len(stack) > 0 {
				top := stack[len(stack)-1]
				stack = stack[:len(stack)-1]
				if top.body {
					still := false
					for _, f := range stack {
						still = still || f.body
					}
					if !still {
						out[len(out)-1][1] = i
					}
				}
			}
		} else {
			opens, closes := strings.Count(stripStrings(line), "{"), strings.Count(stripStrings(line), "}")
			for k := 0; k < opens-closes; k++ {
				stack = append(stack, frame{body: inBody})
			}
			for k := 0; k < closes-opens && len(stack) > 0; k++ {
				stack = stack[:len(stack)-1]
			}
		}
		if t != "" && !strings.HasPrefix(t, "//") {
			prev = t
		}
	}
	return out
}

var bodyImportRe = regexp.MustCompile(`(?m)^\s*import [\w.]+ : (\w+)`)

var scopeHeadRe = regexp.MustCompile(`^(?:(?:public|private|protected|package|static|final|abstract|override|export|deprecated\([^)]*\))\s+)*(?:class|interface|struct|union|enum|mixin template|template)\b|^(?:static if|else|version|debug)\b|^@\w+:$|:$`)

// scopeHead reports whether a line opens a scope of declarations rather than a function body.
func scopeHead(line string) bool { return scopeHeadRe.MatchString(line) }

// stripStrings blanks string and character literals so their braces don't count.
func stripStrings(line string) string {
	var b strings.Builder
	quote := byte(0)
	for i := 0; i < len(line); i++ {
		c := line[i]
		switch {
		case quote != 0:
			if c == '\\' {
				i++
			} else if c == quote {
				quote = 0
			}
			b.WriteByte(' ')
		case c == '"' || c == '\'' || c == '`':
			quote = c
			b.WriteByte(' ')
		case c == '/' && i+1 < len(line) && line[i+1] == '/':
			return b.String()
		default:
			b.WriteByte(c)
		}
	}
	return b.String()
}

// localizeImports is CL48 (V8, module order): an import a module needs only inside function bodies is declared in
// those bodies, not at module level. A module-level import is processed with the module's semantics, so every one
// adds an edge to the order DMD analyses an import cycle in; through those edges a class deriving from a template
// instance (CompletableFuture's AsyncRun : ForkJoinTask!Void) was analysed while that instance's own module was
// still importing ("does not override any function" against ForkJoinTask!(Void)'s unresolved V), and which root
// module a build component starts from decided whether it happened. A body's imports wait for the body. It returns
// the module-level names and the region with the body imports inserted.
func localizeImports(region string, imports map[string]string, keep map[string]bool) (map[string]bool, string) {
	lines := strings.Split(region, "\n")
	bodies := bodyRegions(lines)
	inBody := make([]bool, len(lines))
	for _, b := range bodies {
		if b[1] < 0 {
			continue
		}
		for i := b[0] + 1; i < b[1]; i++ {
			inBody[i] = true
		}
	}
	var decl strings.Builder
	for i, line := range lines {
		if !inBody[i] {
			decl.WriteString(line + "\n")
		}
	}
	moduleNames := codeIdentifiers(withoutLazyImports(decl.String()))
	for name := range keep {
		moduleNames[name] = true
	}
	insert := map[int][]string{}
	for _, b := range bodies {
		if b[1] < 0 {
			continue
		}
		bodyText := strings.Join(lines[b[0]+1:b[1]], "\n")
		used := codeIdentifiers(bodyText)
		already := map[string]bool{} // a Defaults body imports its own names (withBodyImports)
		for _, m := range bodyImportRe.FindAllStringSubmatch(bodyText, -1) {
			already[m[1]] = true
		}
		var add []string
		for name, symbol := range imports {
			if used[name] && !moduleNames[name] && !already[name] {
				add = append(add, "import "+headPart(symbol)+" : "+name+";")
			}
		}
		if len(add) == 0 {
			continue
		}
		sort.Strings(add)
		indent := lines[b[0]][:len(lines[b[0]])-len(strings.TrimLeft(lines[b[0]], " "))] + "    "
		for i := range add {
			add[i] = indent + add[i]
		}
		insert[b[0]] = add
	}
	if len(insert) == 0 {
		return moduleNames, region
	}
	var out []string
	for i, line := range lines {
		out = append(out, line)
		out = append(out, insert[i]...)
	}
	return moduleNames, strings.Join(out, "\n")
}

// mixinSignatureImports records on a default method the imports that its body's local classes' Defaults mixins need
// for their signatures (the names the mixed interface's default methods spell), since that body is printed in its
// interface's mixin and evaluated in other modules (CL45, through withBodyImports).
func (l *library) mixinSignatureImports(m, d *ir.Node) {
	have := map[string]bool{}
	var entries []string
	if m.Facts != nil && m.Facts[bodyImportsFact] != "" {
		entries = strings.Split(m.Facts[bodyImportsFact], ",")
		for _, e := range entries {
			have[e] = true
		}
	}
	for _, mixin := range d.Mixins {
		base, ok := mixinBase(mixin)
		if !ok {
			continue
		}
		lt := l.libTypeOfBase(d, base)
		if lt == nil {
			lt = l.libTypeNamed(base)
		}
		if lt == nil {
			continue
		}
		in := l.calls.nodes[lt.id]
		if in == nil {
			continue
		}
		words := map[string]bool{}
		for _, x := range in.Members {
			if x.K == "Method" && hasWord(x.Mods, "default") && x.Body != nil {
				for _, w := range libWordRe.FindAllString(x.DType, -1) {
					words[w] = true
				}
				for _, p := range paramTypes(x) {
					for _, w := range libWordRe.FindAllString(p, -1) {
						words[w] = true
					}
				}
			}
		}
		for _, imp := range in.Imports {
			name, symbol, _ := strings.Cut(strings.TrimPrefix(imp, "!"), "=")
			e := name + "=" + symbol
			if words[name] && !strings.HasPrefix(name, "#") && strings.Contains(symbol, ".") && !have[e] {
				have[e] = true
				entries = append(entries, e)
			}
		}
	}
	if len(entries) == 0 {
		return
	}
	sort.Strings(entries)
	if m.Facts == nil {
		m.Facts = map[string]string{}
	}
	m.Facts[bodyImportsFact] = strings.Join(entries, ",")
	l.analysis.note("CL45", m.Element+": imports for "+d.DName)
}

// noteRefusal records, as a finding on the member, a G9 rule the lowering itself applied: CL32's unusable engine
// binding, and CL49, the IR's library-mode conversions (an array, null or a string where R23's Any or a class is
// expected, ir/calls.go), so the surprises metric finds the member's prediction.
func (l *library) noteRefusal(m *ir.Node, why string) {
	switch {
	case !l.validating():
	case strings.Contains(why, "(CL32)"):
		l.analysis.note("CL32", m.Element)
	case strings.Contains(why, "R23's Any in argument") || strings.Contains(why, "R14's string to"):
		l.analysis.note("CL49", m.Element)
	}
}
