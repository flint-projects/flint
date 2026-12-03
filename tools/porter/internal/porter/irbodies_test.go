// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"flint/tools/porter/internal/ir"
)

// TestLoweredBodiesGolden prints the bodies B4's passes lowered in each IR golden case that has a bodies.expected
// (tools/porter/testdata/ir/cases/<case>/): every lowered method's D statements under its `// port:translated`
// line and attributes, and every pending member with its first refusal. The case's last dump is the input, so the
// IR goldens and the printed D are checked together. FLINT_IR_UPDATE=1 rewrites the expected files for review.
func TestLoweredBodiesGolden(t *testing.T) {
	cases, err := filepath.Glob("../../testdata/ir/cases/*/bodies.expected")
	if err != nil || len(cases) == 0 {
		t.Fatalf("no lowered-body goldens: %v", err)
	}
	for _, want := range cases {
		dir := filepath.Dir(want)
		dumps, err := filepath.Glob(filepath.Join(dir, "ir", "*"))
		if err != nil || len(dumps) == 0 {
			t.Fatalf("%s: no dumps", dir)
		}
		c, err := ir.ReadDir(dumps[len(dumps)-1])
		if err != nil {
			t.Fatal(err)
		}
		got := LoweredBodies(c, &Printer{Root: "../../../.."})
		if os.Getenv("FLINT_IR_UPDATE") != "" {
			if err := os.WriteFile(want, []byte(got), 0o644); err != nil {
				t.Fatal(err)
			}
			continue
		}
		expected, _ := os.ReadFile(want)
		if got != string(expected) {
			t.Errorf("%s differs (FLINT_IR_UPDATE=1 rewrites it):\n%s", want, got)
		}
	}
}

// LoweredBodies prints a lowered corpus's bodies for review: per type, its imports, each lowered method's body
// with its rule line and attributes, and each pending member with its refusal.
func LoweredBodies(c *ir.Corpus, p *Printer) string {
	var b strings.Builder
	var typeDecl func(t *ir.Node)
	typeDecl = func(t *ir.Node) {
		b.WriteString("type " + t.Element + "\n")
		for _, imp := range t.Imports {
			b.WriteString("  import " + imp + "\n")
		}
		for _, m := range t.Members {
			switch m.K {
			case "Type":
				typeDecl(m)
			case "Refused":
				b.WriteString("  pending " + m.Element + ": " + m.Form + " [" + m.Why + "]")
				if m.Rule != "" {
					b.WriteString(" " + m.Rule)
				}
				b.WriteString("\n")
			case "Method":
				if m.Body == nil || m.Body.K != "Block" || m.Origin == "mandated" {
					continue
				}
				head := "  " + m.Element
				if len(m.Attrs) > 0 {
					head += " " + strings.Join(m.Attrs, " ")
				}
				if len(m.Rules) > 0 {
					head += " (row: " + strings.Join(m.Rules, " ") + ")"
				}
				b.WriteString(head + "\n")
				b.WriteString(strings.TrimRight("    "+Translated_+m.Element+": "+strings.Join(BodyRules(m.Body), " "), " ") + "\n")
				lines, err := p.BodyLines(m)
				if err != nil {
					b.WriteString("    error: " + err.Error() + "\n")
					continue
				}
				for _, l := range lines {
					if l == "" {
						b.WriteString("\n")
					} else {
						b.WriteString("    " + l + "\n")
					}
				}
			}
		}
	}
	for _, u := range c.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				typeDecl(d)
			}
		}
	}
	return b.String()
}
