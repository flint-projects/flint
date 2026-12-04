// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import (
	"go/ast"
	"go/parser"
	"go/token"
	"strconv"
	"testing"

	"flint/tools/porter/internal/tables"
)

// TestBodyRulesAreInTheRuleTable: every body rule ID the translator cites is a row of api/compiler/rules.json.
func TestBodyRulesAreInTheRuleTable(t *testing.T) {
	file, err := parser.ParseFile(token.NewFileSet(), "rules.go", nil, 0)
	if err != nil {
		t.Fatal(err)
	}
	count := 0
	for _, decl := range file.Decls {
		gen, ok := decl.(*ast.GenDecl)
		if !ok || gen.Tok != token.CONST {
			continue
		}
		for _, spec := range gen.Specs {
			for _, v := range spec.(*ast.ValueSpec).Values {
				id, _ := strconv.Unquote(v.(*ast.BasicLit).Value)
				if r := tables.RuleOf(id); r == nil || r.Kind != "body" {
					t.Errorf("%s is not a body rule of api/compiler/rules.json", id)
				}
				count++
			}
		}
	}
	if count != 54 { // B1-B45, B48 and B50-B57 (B46 and B47 are on other branches, B49 is reserved)
		t.Errorf("rules.go declares %d body rules", count)
	}
}
