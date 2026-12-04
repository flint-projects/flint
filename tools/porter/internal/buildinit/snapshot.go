// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import (
	"fmt"
	"strconv"
	"strings"
)

// SnapshotSchema is snapshot.json's schema id.
const SnapshotSchema = "flint.snapshot/1"

// Snapshot is snapshot.json (flint.snapshot/1): the canonical static state of every build class, as tier 2 (or,
// without Temurin, tier 1) evaluated it. Values are text in the oracle's body.Value convention:
//   - null, true, false;
//   - byte, short, int, long and char in decimal;
//   - f:<int bits> and d:<long bits> for float and double (NaN payloads and -0.0 survive);
//   - s:<UTF-16 units in hex, space-separated> for a String (lone surrogates survive);
//   - @<id> for an object or array of the class's graph;
//   - e:<F: symbol> for an enum constant, r:<F: symbol> for the object another class's static holds.
//
// Ids number a class's objects and arrays in depth-first pre-order from its static fields in source order; an
// object's fields are listed from its top superclass down, each class's sorted by name.
type Snapshot struct {
	Schema  string       `json:"schema"`
	Java    string       `json:"java,omitempty"`
	Corpus  string       `json:"corpus,omitempty"`
	Classes []*ClassSnap `json:"classes"`
}

// The class statuses of a snapshot.
const (
	SnapOK       = "ok"       // initialized; its values are below
	SnapError    = "error"    // the initializer threw (S9): S4, the guard rethrows at run time
	SnapEnv      = "envdep"   // the perturbation run gave other bytes: S4
	SnapOrder    = "order"    // S8: another first trigger in its cycle gave other bytes: S4
	SnapDisagree = "disagree" // tier 1 and tier 2 disagree: S4, and a simulator bug to fix
	SnapMissing  = "missing"  // Temurin had no such class, or never reported it
)

// ClassSnap is one class's snapshot.
type ClassSnap struct {
	Class   string      `json:"class"`
	Status  string      `json:"status"`
	Reason  string      `json:"reason,omitempty"`
	Fields  []SnapField `json:"fields,omitempty"`
	Objects []*SnapObj  `json:"objects,omitempty"`
}

// SnapField is one static field's value.
type SnapField struct {
	Field   string `json:"field"`
	Value   string `json:"value,omitempty"`
	Refused string `json:"refused,omitempty"` // why its value is not snapshot-able (the walk stopped)
}

// SnapObj is one object or array of a class's graph.
type SnapObj struct {
	ID     int         `json:"id"`
	Class  string      `json:"class,omitempty"`  // an object's T:
	Array  string      `json:"array,omitempty"`  // an array's descriptor ([I, [Ljava/lang/Object;)
	Fields [][2]string `json:"fields,omitempty"` // an object's [F: symbol, value], in the canonical order
	Values []string    `json:"values,omitempty"` // an array's elements
	Refs   int         `json:"refs,omitempty"`   // how many references the graph holds to it (when more than one)
}

// Class finds a class's snapshot.
func (s *Snapshot) Class(sym string) *ClassSnap {
	for _, c := range s.Classes {
		if c.Class == sym {
			return c
		}
	}
	return nil
}

// Field finds a field's value.
func (c *ClassSnap) Field(sym string) *SnapField {
	for i := range c.Fields {
		if c.Fields[i].Field == sym {
			return &c.Fields[i]
		}
	}
	return nil
}

// Object finds an object by id.
func (c *ClassSnap) Object(id int) *SnapObj {
	if id >= 1 && id <= len(c.Objects) && c.Objects[id-1].ID == id {
		return c.Objects[id-1]
	}
	for _, o := range c.Objects {
		if o.ID == id {
			return o
		}
	}
	return nil
}

// Canonical is the class snapshot's comparison text: the values and the graph, without status or reasons.
func (c *ClassSnap) Canonical() string {
	var b strings.Builder
	for _, f := range c.Fields {
		fmt.Fprintf(&b, "%s=%s%s\n", f.Field, f.Value, refusedSuffix(f.Refused))
	}
	for _, o := range c.Objects {
		fmt.Fprintf(&b, "@%d %s%s", o.ID, o.Class, o.Array)
		for _, f := range o.Fields {
			fmt.Fprintf(&b, " %s=%s", f[0], f[1])
		}
		if o.Array != "" {
			fmt.Fprintf(&b, " [%s]", strings.Join(o.Values, ","))
		}
		b.WriteByte('\n')
	}
	return b.String()
}

func refusedSuffix(r string) string {
	if r == "" {
		return ""
	}
	return " !" + r
}

// RefID is the object id a value names (0 when it names none).
func RefID(v string) int {
	if !strings.HasPrefix(v, "@") {
		return 0
	}
	n, err := strconv.Atoi(v[1:])
	if err != nil {
		return 0
	}
	return n
}

// countRefs fills each object's Refs: the references the graph holds to it, from the static fields and from other
// objects (a value of the graph reached twice is shared: one D object, or for an array, not snapshot-able).
func (c *ClassSnap) countRefs() {
	counts := map[int]int{}
	for _, f := range c.Fields {
		if id := RefID(f.Value); id > 0 {
			counts[id]++
		}
	}
	for _, o := range c.Objects {
		for _, f := range o.Fields {
			if id := RefID(f[1]); id > 0 {
				counts[id]++
			}
		}
		for _, v := range o.Values {
			if id := RefID(v); id > 0 {
				counts[id]++
			}
		}
	}
	for _, o := range c.Objects {
		o.Refs = 0
		if counts[o.ID] > 1 {
			o.Refs = counts[o.ID]
		}
	}
}
