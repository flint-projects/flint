// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"reflect"
	"testing"
)

// cloneOwnFields are the exported Universe fields a clone does not share: each run sets its own.
var cloneOwnFields = map[string]bool{"Predict": true, "Batch": true, "Project": true, "Sources": true, "Bodies": true,
	"Pulled": true}

// TestCloneSharesEveryLoadedField: a clone carries every field NewUniverse loads, so the porter gate's shared
// universe derives what a fresh one does. B2's plan defaults were once dropped here, which lost the JDK getters'
// `const pure nothrow @nogc` in 70 regenerated regions.
func TestCloneSharesEveryLoadedField(t *testing.T) {
	u := &Universe{}
	v := reflect.ValueOf(u).Elem()
	for i := 0; i < v.NumField(); i++ {
		f := v.Field(i)
		if !f.CanSet() {
			continue
		}
		switch f.Kind() {
		case reflect.String:
			f.SetString("x")
		case reflect.Bool:
			f.SetBool(true)
		case reflect.Map:
			f.Set(reflect.MakeMap(f.Type()))
		case reflect.Slice:
			f.Set(reflect.MakeSlice(f.Type(), 1, 1))
		case reflect.Pointer:
			f.Set(reflect.New(f.Type().Elem()))
		default:
			t.Fatalf("Universe.%s: a %s field this test can't fill; teach it", v.Type().Field(i).Name, f.Kind())
		}
	}
	c := reflect.ValueOf(u.Clone()).Elem()
	for i := 0; i < v.NumField(); i++ {
		name := v.Type().Field(i).Name
		if !v.Field(i).CanSet() || cloneOwnFields[name] {
			continue
		}
		a, b := v.Field(i), c.Field(i)
		same := false
		switch a.Kind() {
		case reflect.Map, reflect.Slice, reflect.Pointer:
			same = a.Pointer() == b.Pointer()
		default:
			same = a.Interface() == b.Interface()
		}
		if !same {
			t.Errorf("Universe.Clone doesn't share %s: add it to Clone, or to cloneOwnFields if each run sets its own", name)
		}
	}
}

// TestACloneKeepsTheJDKGetterDefaults: the openjdk plan's defaults reach a cloned universe.
func TestACloneKeepsTheJDKGetterDefaults(t *testing.T) {
	u := &Universe{Types: map[string]*TypeEntry{"java.p.T": {Project: "openjdk", Tag: "21.0.13"}},
		Defaults: map[string]*PlanDefaults{"openjdk-21.0.13": {Accessors: map[string][]string{
			"getter": {"const", "pure", "nothrow", "@nogc"}}}}}
	if got := u.Clone().planDefaults("java.p.T")["getter"]; len(got) != 4 {
		t.Errorf("clone's getter defaults: %v", got)
	}
}
