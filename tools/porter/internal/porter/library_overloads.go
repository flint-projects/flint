package porter

import (
	"sort"
	"strings"

	"flint/tools/porter/internal/ir"
)

// D's visibility kinds in DMD's order (dmd.dsymbol.Visibility.Kind), which mostVisibleOverload compares.
const (
	visPrivate = iota + 1
	visPackage
	visProtected
	visPublic
)

// visibilityKind is a member's D visibility (a class member without a word is public).
func visibilityKind(m *ir.Node) int {
	switch {
	case hasWord(m.DMods, "private"):
		return visPrivate
	case hasWord(m.DMods, "package"):
		return visPackage
	case hasWord(m.DMods, "protected"):
		return visProtected
	}
	return visPublic
}

// seenFrom is DMD's visibilitySeenFromModule: package is public in a module of the declaring module's package (or
// one below it) and private elsewhere.
func seenFrom(m *ir.Node, declaring, caller string) int {
	k := visibilityKind(m)
	if k != visPackage {
		return k
	}
	if pkg := headPart(declaring); strings.HasPrefix(caller, pkg+".") {
		return visPublic
	}
	return visPrivate
}

// overloadSlot orders a set as CL64 prints it: public, package, protected, private. For any caller, every member
// before the first most visible one as that caller sees it is one the caller can't reach.
func overloadSlot(m *ir.Node) int {
	switch visibilityKind(m) {
	case visPublic:
		return 0
	case visPackage:
		return 1
	case visProtected:
		return 2
	}
	return 3
}

// visibleHeads is CL64 and CL65 (V3). A call through the type's name, `C.f(args)`, resolves among C's overload set
// from the member DMD's mostVisibleOverload returns: the first one more visible, as the caller's module sees it, than
// every member before it (package counting as public inside the package). Each member declared before that one is
// skipped, on DMD and LDC alike, so oracle-coverage-3's `StringConcatHelper.prepend(2L, buf, false)` ran the char
// overload, with false converted to '\0', because the boolean overload is the set's private head. CL64 prints each
// mixed-visibility set public, package, protected, private (stably, in the slots the set had), so the members a
// caller skips are ones it can't reach. CL65 counts the calls through a type's name that targeted a member DMD
// skipped in the declared order: those D resolved among the rest, to another overload or an error. It runs after
// the passes that widen or narrow a member's visibility, on the declarations the printer writes.
func (l *library) visibleHeads() (sets, sites int) {
	type place struct {
		set    []*ir.Node // the overload set, in declaration order
		index  int
		module string
	}
	at := map[string]place{}
	type group struct {
		t     *ir.Node
		slots []int
	}
	var groups []group
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		byName := map[string][]int{}
		var order []string
		for i, m := range t.Members {
			if m.K != "Method" || m.Role != "method" {
				continue
			}
			name := dNameOf(m)
			if byName[name] == nil {
				order = append(order, name)
			}
			byName[name] = append(byName[name], i)
		}
		for _, name := range order {
			slots := byName[name]
			if len(slots) < 2 {
				continue
			}
			set := make([]*ir.Node, len(slots))
			mixed := false
			for k, i := range slots {
				set[k] = t.Members[i]
				mixed = mixed || visibilityKind(set[k]) != visibilityKind(set[0])
				if set[k].Sym != "" {
					at[set[k].Sym] = place{set: set, index: k, module: u.DModule}
				}
			}
			if mixed {
				groups = append(groups, group{t: t, slots: slots})
			}
		}
	})
	// CL65 on the declared order
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		for _, m := range t.Members {
			if m.K != "Method" || m.Body == nil {
				continue
			}
			ir.Visit(m.Body, func(n *ir.Node) bool {
				if n.K != "DCall" || n.Recv != nil || n.Text != "" || !strings.Contains(n.Callee, ".") {
					return true
				}
				if p, ok := at[n.Sym]; ok && skippedFrom(p.set, p.module, u.DModule) > p.index {
					l.analysis.note("CL65", m.Element+" -> "+p.set[p.index].Element)
					sites++
				}
				return true
			})
		}
	})
	for _, g := range groups {
		set := make([]*ir.Node, len(g.slots))
		for k, i := range g.slots {
			set[k] = g.t.Members[i]
		}
		sorted := append([]*ir.Node(nil), set...)
		sort.SliceStable(sorted, func(i, j int) bool { return overloadSlot(sorted[i]) < overloadSlot(sorted[j]) })
		moved := false
		for k, i := range g.slots {
			moved = moved || g.t.Members[i] != sorted[k]
			g.t.Members[i] = sorted[k]
		}
		if moved {
			l.analysis.note("CL64", set[0].Element)
			sets++
		}
	}
	return sets, sites
}

// skippedFrom is the index of the member DMD's mostVisibleOverload returns for a call through the type's name from
// the caller module: overload resolution starts there, skipping every member before it.
func skippedFrom(set []*ir.Node, declaring, caller string) int {
	most := 0
	for k := 1; k < len(set); k++ {
		if seenFrom(set[most], declaring, caller) < seenFrom(set[k], declaring, caller) {
			most = k
		}
	}
	return most
}
