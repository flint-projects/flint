// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"path/filepath"
	"strings"

	"flint/tools/porter/internal/buildinit"
	"flint/tools/porter/internal/ir"
)

// Build-time class initialization meets the whole-library compile here (graalvm-design.md section 10): the snapshot
// forms are spelled as the compiled tree declares its types and fields. LibraryInitNames runs the compile's
// universe and declaration rounds (no lowering, nothing written) and reads the names off the settled stage-L
// declarations: a type's D spelling where a module of the tree names it, a field's D name (R19) and D type, a
// top-level type's leaf module. A refused type, and a generic one (its D template's instance isn't settled for a
// snapshot), spell "", so the emitter refuses the static that needs it.

// LibraryInitNames is the names table of a whole-library compile of opts.JTree.
func LibraryInitNames(root, cache string, opts LibraryOptions) (*buildinit.NamesFile, error) {
	if opts.Prefix == "" {
		opts.Prefix = "flint.jdk"
	}
	if opts.Project == "" {
		opts.Project = "openjdk"
	}
	if opts.Rounds == 0 {
		opts.Rounds = 12
	}
	if opts.Log == nil {
		opts.Log = func(string) {}
	}
	l := &library{root: root, u: NewUniverse(root, cache), opts: opts, types: map[string]*libType{},
		facts: map[string]*ir.BaseFacts{}, stubs: map[*ir.Node]string{}}
	if err := l.load(); err != nil {
		return nil, err
	}
	if err := l.loadCutOver(); err != nil { // C7: buildinit names the modules as the compile does
		return nil, err
	}
	l.index()
	if err := l.declare(); err != nil {
		return nil, err
	}
	return l.initNames(), nil
}

// initNames reads the table off the final declarations.
func (l *library) initNames() *buildinit.NamesFile {
	n := &buildinit.NamesFile{Schema: "flint.init-names/1", Types: map[string]string{},
		Fields: map[string][2]string{}, Modules: map[string]string{}, Owners: map[string]string{}}
	for _, id := range l.order {
		lt := l.types[id]
		sym := "T:" + lt.binary
		top := lt.top()
		decl := l.declaredNode(l.final, id)
		if lt.outer == nil {
			n.Modules[sym] = lt.module
		}
		generic := false
		for t := lt; t != nil; t = t.outer {
			if len(t.node.TypeParams) > 0 {
				generic = true
			}
			if t.hoisted {
				break
			}
		}
		if decl == nil || lt.refused != "" {
			n.Types[sym] = ""
			continue
		}
		n.Types[sym] = strings.TrimPrefix(lt.d, top.module+".")
		if generic {
			// B45 for a generic class's statics: Java's one static is the getter's one holder slot in every D
			// instance; the class has no value spelling (an instance needs type arguments)
			n.Owners[sym] = n.Types[sym]
			n.Types[sym] = ""
		}
		for _, m := range decl.Members {
			if m.K == "Field" && m.DName != "" && m.DType != "" {
				n.Fields[m.Sym] = [2]string{m.DName, m.DType}
			}
		}
	}
	// local and anonymous classes aren't declared by the compile (B6/R13): nothing spells them yet
	for _, u := range l.base.Corpus.Units {
		for _, d := range u.Decls {
			ir.Walk(d, "", func(_ string, x *ir.Node) bool {
				if x.K == "Type" && (x.Nesting == "local" || x.Nesting == "anonymous") {
					n.Types[x.Sym] = ""
				}
				return true
			})
		}
	}
	return n
}

// LibraryNamesFor is buildinit's hook for `flint-porter init-plan --library`: the names of the tree compiled from
// the same jtree corpus.
func LibraryNamesFor(root string) func(jtree string) (buildinit.Names, error) {
	return func(jtree string) (buildinit.Names, error) {
		cache := filepath.Join(os.Getenv("HOME"), ".flint", "cache", "api") // LibraryMain's default
		n, err := LibraryInitNames(root, cache, LibraryOptions{JTree: jtree})
		if err != nil {
			return nil, err
		}
		return n, nil
	}
}
