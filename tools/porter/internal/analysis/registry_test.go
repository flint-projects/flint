package analysis

import (
	"testing"

	"flint/tools/porter/internal/ir"
)

// TestRegistryKnowsEveryIRPass keeps flint-porter's registry (this one) a superset of ir's: O4 was registered in
// ir's registry only after the G0-G2 and O4 landings crossed, and `flint-porter ir --golden` stopped on the o4 case
// with "unknown pass O4".
func TestRegistryKnowsEveryIRPass(t *testing.T) {
	names := []string{}
	for _, p := range append(ir.DefaultPasses(), ir.O4Pass) {
		names = append(names, p.Name)
	}
	if _, err := Registry().Plan(ir.Options{Passes: names, Initial: []string{"jtree"}}); err != nil {
		t.Fatalf("flint-porter's registry cannot plan ir's passes: %v", err)
	}
}
