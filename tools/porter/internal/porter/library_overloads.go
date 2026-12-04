package porter

import (
	"strings"

	"flint/tools/porter/internal/ir"
)

// visibilityRank orders D's visibility words as DMD's mostVisibleOverload does: private, package, protected, public
// (a class member without a word is public).
func visibilityRank(m *ir.Node) int {
	switch {
	case hasWord(m.DMods, "private"):
		return 0
	case hasWord(m.DMods, "package"):
		return 1
	case hasWord(m.DMods, "protected"):
		return 2
	}
	return 3
}

// visibleHeads is CL64 and CL65 (V3). A call through the type's name, `C.f(args)`, resolves among C's overload set
// from its most visible member: when the set's first declaration isn't that member, DMD and LDC skip the head and
// resolve among the rest (oracle-coverage-3: `StringConcatHelper.prepend(2L, buf, false)` reached the char overload,
// with false converted to '\0', because the boolean overload is the set's private head). CL64 prints the set with a
// most visible member first, swapping it with the head; CL65 counts the calls through a type's name that targeted a
// displaced head, which D would have resolved among the other members. It runs after the passes that widen or
// narrow a member's visibility, on the declarations the printer writes.
func (l *library) visibleHeads() (sets, sites int) {
	heads := map[string]bool{}
	eachType(l.final, func(_ *ir.Unit, t *ir.Node) {
		first := map[string]int{}
		best := map[string]int{}
		var order []string
		for i, m := range t.Members {
			if m.K != "Method" || m.Role != "method" {
				continue
			}
			name := dNameOf(m)
			if _, ok := first[name]; !ok {
				first[name], best[name] = i, i
				order = append(order, name)
				continue
			}
			if visibilityRank(m) > visibilityRank(t.Members[best[name]]) {
				best[name] = i
			}
		}
		for _, name := range order {
			h, b := first[name], best[name]
			if h == b {
				continue
			}
			head := t.Members[h]
			if head.Sym != "" {
				heads[head.Sym] = true
			}
			t.Members[h], t.Members[b] = t.Members[b], t.Members[h]
			l.analysis.note("CL64", head.Element)
			sets++
		}
	})
	if len(heads) == 0 {
		return sets, 0
	}
	eachType(l.final, func(_ *ir.Unit, t *ir.Node) {
		for _, m := range t.Members {
			if m.K != "Method" || m.Body == nil {
				continue
			}
			ir.Visit(m.Body, func(n *ir.Node) bool {
				if n.K == "DCall" && n.Recv == nil && n.Text == "" && heads[n.Sym] && strings.Contains(n.Callee, ".") {
					l.analysis.note("CL65", m.Element)
					sites++
				}
				return true
			})
		}
	})
	return sets, sites
}
