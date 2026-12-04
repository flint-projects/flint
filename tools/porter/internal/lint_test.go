// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

// Package internal holds the porter's packages; this test keeps their rule tables in api/compiler (ADR-037 Phase B,
// docs/spring/phase2/compiler-ir.md section 3, "The rule against new Go tables").
package internal

import (
	"go/ast"
	"go/parser"
	"go/token"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"testing"
)

// tablePackages are the pass packages whose package-level string tables the lint reads.
var tablePackages = []string{"analysis", "body", "ir", "jtree", "porter", "tables"}

// languageTables are the package-level string tables that stay Go: the rules of Java and D themselves, or the
// porter's own mechanics, not policy a rule table describes. Each entry is "<package>/<file>:<name>" with its reason.
var languageTables = map[string]string{
	// The porter's own mechanics: the gate's result cache keys a test run on the system libraries it can load.
	"porter/gate_cache.go:systemLibraries": "the porter gate's result-cache key (system C runtime libraries a D test links), not a translation rule",
	// Java's language and the tree-sitter grammar the body translator reads.
	"body/constant.go:constantKinds": "JLS 15.29: the syntax a constant expression may use (tree-sitter node kinds)",
	"body/expr.go:compound":          "Java's compound assignment operators and their binary operator (JLS 15.26.2)",
	"body/translate.go:hoistable":    "the statement kinds B22's check may precede (tree-sitter node kinds)",
	"body/types.go:rank":             "JLS 5.1.2's primitive widening order",
	"jtree/jtree.go:classKinds":      "the javac tree's class-declaration kinds",
	"jtree/jtree.go:primitive":       "Java's primitive type keywords",
	"ir/types.go:primSig":            "the JVM's primitive descriptor letters (JVMS 4.3.2)",
	"ir/arrays.go:ArraysPass":        "the arrays pass's declaration (its inputs and outputs)",
	"ir/desugar.go:DesugarPass":      "the desugar pass's declaration (its inputs and outputs)",
	"ir/decl.go:SelectPass":          "the select pass's declaration (its inputs and outputs)",
	"ir/decl.go:PlacePass":           "the place pass's declaration (its inputs and outputs)",
	"ir/decl.go:TypesPass":           "the types pass's declaration (its inputs and outputs)",
	"ir/decl.go:MembersPass":         "the members pass's declaration (its inputs and outputs)",
	"ir/decl.go:ConstantsPass":       "the constants pass's declaration (its inputs and outputs)",
	"ir/nulls.go:NullsPass":          "the nulls pass's declaration (its inputs and outputs)",
	"ir/order.go:OrderPass":          "the order pass's declaration (its inputs and outputs)",
	"ir/lower.go:jprims":             "the JVM's primitive descriptor letters and their Java keywords (JVMS 4.3.2)",
	"ir/lower.go:boxes":              "JLS 5.1.7's boxing conversions, by descriptor",
	"ir/convert.go:ConvertPass":      "the convert pass's declaration (its inputs and outputs)",
	"ir/initfold.go:InitFoldPass":    "the initfold pass's declaration (its inputs and outputs)",
	"ir/operators.go:OperatorsPass":  "the operators pass's declaration (its inputs and outputs)",
	"ir/calls.go:CallsPass":          "the calls pass's declaration (its inputs and outputs)",
	"ir/control.go:ControlPass":      "the control pass's declaration (its inputs and outputs)",
	"ir/pending.go:PendingPass":      "the pending pass's declaration (its inputs and outputs)",
	"ir/attrs.go:AttrsPass":          "the attrs pass's declaration (its inputs and outputs)",
	"ir/world.go:WorldPass":          "the world pass's declaration (its inputs and outputs)",
	"ir/facts.go:analysisFactKeys":   "flint.fir/1: the Node.Facts keys the analysis passes write, which lowering inherits (I12)",
	"analysis/pass.go:HierarchyPass": "the hierarchy pass's declaration (its inputs and outputs)",
	"analysis/pass.go:PTAPass":       "the pta pass's declaration (its inputs and outputs)",
	"analysis/pass.go:CensusPass":    "the census pass's declaration (its inputs and outputs)",
	"ir/world.go:descPrims":          "the JVM's primitive and void descriptor letters (JVMS 4.3.2)",
	// The whole-library compile (ADR-038): D's own names and its analysis rules' census titles.
	"ir/decl.go:dAlias":                           "druntime's type aliases a Java identifier may spell (D itself)",
	"ir/convert.go:boxNames":                      "JLS 5.1.8: each boxed class's unboxing accessor (Java itself)",
	"porter/library_oracle.go:controlTypes":       "the JDK classes that control processes, threads or the JVM: never run by the oracle",
	"porter/library.go:boxedClass":                "Java's boxed classes (JLS 5.1.7)",
	"porter/library_write.go:runtimeModules":      "the body passes' helper modules the compiled tree carries its own of (CL29)",
	"porter/library_analysis.go:druntimeVirtuals": "druntime Object's virtual functions (D itself)",
	"porter/library_analysis.go:analysisTitles":   "the compile-library analysis rules' census titles (CL1-CL25), documentation of the Go rules beside them",
	// The FIR's own grammar (compiler-ir.md section 1); testdata/ir/schema/kinds.json is its language-neutral copy.
	"ir/canon.go:lineArrays":    "flint.fir/1's canonical layout: arrays written one element per line",
	"ir/kinds.go:commonFields":  "flint.fir/1: the fields every node kind allows",
	"ir/kinds.go:kindRows":      "flint.fir/1: the node kinds (kept equal to testdata/ir/schema/kinds.json by a test)",
	"ir/load_body.go:stmtKinds": "flint.jtree/1's statement kinds",
	"ir/load.go:javaKinds":      "flint.jtree/1's declaration kinds and their FIR javaKind",
	"ir/load.go:LoadPass":       "the load pass's declaration (its inputs and outputs)",
	"ir/verify.go:references":   "flint.fir/1: the kinds that reference a symbol, by symbol prefix",
	"ir/verify.go:scopeOwners":  "flint.fir/1: the kinds that own a local scope",
	"ir/verify.go:sigFields":    "flint.fir/1: the fields that hold a type signature",
	// D's language.
	"porter/basesig.go:storageClasses":        "D parameter storage classes a description drops",
	"porter/beans.go:fileLine":                "R8's D caller-location parameters, D's __FILE__ and __LINE__",
	"porter/gate_skeletons.go:attributeWords": "D's function attributes",
	"porter/gate_splice.go:keywords":          "D's aggregate keywords",
	"porter/gate_splice.go:pairs":             "D's bracket pairs",
	"porter/hand.go:dAttributeWords":          "D's declaration attributes and storage classes",
	"porter/irderive.go:dSpelling":            "how DMD's stringof spells size_t and ptrdiff_t on 64-bit",
	"porter/skeleton.go:classKinds":           "the plan kinds that are D classes (tools/port_plan.py KINDS)",
	// The porter's own mechanics.
	"porter/gate.go:Compilers":            "the two pinned D compilers every check runs on",
	"porter/newpackages.go:budgetValueRe": "regular expressions over the size-budget files, by field",
	"tables/tables.go:Files":              "the table loader's index: each api/compiler file and its schema",
	// The configuration-properties shape (tools/port-spring configprops, @ConfigurationProperties beans): its own
	// Java-to-D type spellings for property values, applied only by that gate shape. A candidate for type-map.json
	// when the shape becomes a pass.
	"porter/gate_configprops.go:cpBoxed":       "configuration properties: boxed property values",
	"porter/gate_configprops.go:cpLists":       "configuration properties: collection property values",
	"porter/gate_configprops.go:cpScalars":     "configuration properties: scalar property values",
	"porter/gate_configprops.go:cpText":        "configuration properties: values bound from text",
	"porter/gate_configprops.go:cpUnsupported": "configuration properties: value types the shape refuses",
}

// stringTable reports whether an initializer is a table of strings: a composite literal holding two or more string
// literals, or strings.Fields / strings.Split over a literal.
func stringTable(n ast.Node) bool {
	found := false
	ast.Inspect(n, func(n ast.Node) bool {
		switch x := n.(type) {
		case *ast.CompositeLit:
			count := 0
			ast.Inspect(x, func(n ast.Node) bool {
				if lit, ok := n.(*ast.BasicLit); ok && lit.Kind == token.STRING {
					count++
				}
				return true
			})
			if count >= 2 {
				found = true
			}
		case *ast.CallExpr:
			if sel, ok := x.Fun.(*ast.SelectorExpr); ok {
				if pkg, ok := sel.X.(*ast.Ident); ok && pkg.Name == "strings" &&
					(sel.Sel.Name == "Fields" || sel.Sel.Name == "Split") {
					for _, a := range x.Args {
						if lit, ok := a.(*ast.BasicLit); ok && lit.Kind == token.STRING {
							found = true
						}
					}
				}
			}
		}
		return !found
	})
	return found
}

// TestNoNewGoTables fails on a package-level string table in a pass package unless languageTables lists it.
func TestNoNewGoTables(t *testing.T) {
	var found []string
	for _, pkg := range tablePackages {
		paths, err := filepath.Glob(filepath.Join(pkg, "*.go"))
		if err != nil {
			t.Fatal(err)
		}
		for _, path := range paths {
			if strings.HasSuffix(path, "_test.go") {
				continue
			}
			file, err := parser.ParseFile(token.NewFileSet(), path, nil, 0)
			if err != nil {
				t.Fatal(err)
			}
			for _, decl := range file.Decls {
				gen, ok := decl.(*ast.GenDecl)
				if !ok || gen.Tok != token.VAR {
					continue
				}
				for _, spec := range gen.Specs {
					vs := spec.(*ast.ValueSpec)
					for i, name := range vs.Names {
						if i < len(vs.Values) && stringTable(vs.Values[i]) {
							found = append(found, pkg+"/"+filepath.Base(path)+":"+name.Name)
						}
					}
				}
			}
		}
	}
	sort.Strings(found)
	seen := map[string]bool{}
	for _, f := range found {
		seen[f] = true
		if _, ok := languageTables[f]; !ok {
			t.Errorf("%s is a package-level table of strings: move it to api/compiler (compiler-ir.md section 3), "+
				"or list it in languageTables when it is a rule of Java or D itself", f)
		}
	}
	for entry := range languageTables {
		if !seen[entry] {
			t.Errorf("languageTables lists %s, which is no longer a package-level string table: remove the entry", entry)
		}
	}
	if _, err := os.Stat("tables"); err != nil {
		t.Errorf("the tables package is missing: %v", err)
	}
}
