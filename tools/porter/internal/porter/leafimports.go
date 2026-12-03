// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"path/filepath"
	"regexp"
	"strings"
	"sync"
)

// Leaf imports (docs/spring/phase2/jdk-port.md rule 1): framework code imports the leaf that declares a type, never
// the package module that re-exports it, because importing a package module links all its leaves (flint.java.util's
// aggregate costs hundreds of template instances). Mapping rows keep the package path (R1); only the import that
// generated code writes moves to the declaring leaf, and only when the leaf sits in the same source root as the
// package module, so no new DUB dependency is needed.

var reexportRe = regexp.MustCompile(`(?m)^public\s+import\s+([\w.]+)\s*:\s*([^;]+);`)

// LeafResolver maps a package module's re-exported names to their leaf modules.
type LeafResolver struct {
	once  sync.Once
	repo  *Repo
	leafs map[string]string // "package.Name" -> leaf module
}

// leafResolver is the one the porter's symbol table consults; nil leaves symbols as rows name them.
var leafResolver *LeafResolver

// UseLeafImports makes every symbol the porter records import from its declaring leaf.
func (r *Repo) UseLeafImports() { leafResolver = &LeafResolver{repo: r} }

func (l *LeafResolver) load() {
	l.leafs = map[string]string{}
	index := l.repo.ModuleIndex(l.repo.ImportRoots())
	for module, places := range index {
		for _, place := range places {
			if filepath.Base(place.Path) != "package.d" {
				continue
			}
			for _, m := range reexportRe.FindAllStringSubmatch(l.repo.Text(place.Path), -1) {
				leaf := m[1]
				same := false
				for _, lp := range index[leaf] {
					if lp.Root == place.Root {
						same = true
					}
				}
				if !same {
					continue
				}
				for _, name := range strings.Split(m[2], ",") {
					name = strings.TrimSpace(name)
					if name != "" && !strings.Contains(name, "=") {
						l.leafs[module+"."+name] = leaf
					}
				}
			}
			break
		}
	}
}

// Resolve is the symbol to import for a fully qualified D symbol.
func (l *LeafResolver) Resolve(symbol string) string {
	l.once.Do(l.load)
	if leaf, ok := l.leafs[symbol]; ok {
		return leaf + "." + lastPart(symbol)
	}
	return symbol
}
