// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

// Rule IDs of the body forms. docs/spring/api-mapping.md ("Body forms") states each rule, and api/compiler/rules.json
// lists each with its title, passes, tables and goldens (TestBodyRulesAreInTheRuleTable); a translated body lists the
// rules it used in its region comment, so a rule change finds every body citing it.
const (
	B1  = "B1"
	B2  = "B2"
	B3  = "B3"
	B4  = "B4"
	B5  = "B5"
	B6  = "B6"
	B7  = "B7"
	B8  = "B8"
	B9  = "B9"
	B10 = "B10"
	B11 = "B11"
	B12 = "B12"
	B13 = "B13"
	B14 = "B14"
	B15 = "B15"
	B16 = "B16"
	B17 = "B17"
	B18 = "B18"
	B19 = "B19"
	B20 = "B20"
	B22 = "B22"
	B23 = "B23"
	B24 = "B24"
	B25 = "B25"
	B26 = "B26"
	B27 = "B27"
	B28 = "B28"
	B29 = "B29"
	B30 = "B30"
	B31 = "B31"
	B32 = "B32"
	B21 = "B21"
	B33 = "B33"
	B34 = "B34"
	// B35: only the FIR body passes apply it (ADR-037 Phase B, B4: tools/porter/internal/ir/convert.go); this
	// translator refuses the forms.
	B35 = "B35"
	// B36-B42 are B6's statement forms (ADR-037 Phase B: tools/porter/internal/ir desugar.go, statements.go,
	// order.go; titles in api/compiler/rules.json). Only the FIR body passes apply them; this translator refuses the forms.
	B36 = "B36"
	B37 = "B37"
	B38 = "B38"
	B39 = "B39"
	B40 = "B40"
	B41 = "B41"
	B42 = "B42"
	// B43-B44 are B7's generic forms (ADR-037 Phase B: tools/porter/internal/ir control.go, calls.go,
	// declfacts.go; titles in api/compiler/rules.json). Only the FIR body passes apply them; this translator refuses
	// the forms.
	B43 = "B43"
	B44 = "B44"
	// B45 is the IR's static initializer (ADR-037 Phase B, transitive emission: internal/ir constants.go); the
	// translator leaves such a field pending.
	B45 = "B45"
	// B46 is coordinator decision 4's volatile field access (tools/porter/internal/ir members.go, calls.go): FIR
	// only; this translator refuses the bodies.
	B46 = "B46"
	// B47 is the IR's VarHandle and Unsafe accessors on flint:conc storage (internal/ir handles.go). B46 is
	// coordinator/ir-bodies-land's volatile reads and writes. The translator refuses both: their engine binding rows
	// ("on") wait for the IR's calls pass.
	B47 = "B47"
	// B48-B57 are the Java forms J1-J4 (ADR-037 Phase B: tools/porter/internal/ir calls.go, functional.go,
	// forms.go, foreach.go; titles in api/compiler/rules.json; J2ObjC's algorithms, re-implemented). Only the FIR
	// body passes apply them; this translator refuses the forms.
	B48 = "B48"
	B49 = "B49"
	B50 = "B50"
	B51 = "B51"
	B52 = "B52"
	B53 = "B53"
	B54 = "B54"
	B55 = "B55"
	B56 = "B56"
	B57 = "B57"
)
