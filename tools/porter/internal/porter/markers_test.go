// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// addJava adds one more Java type to a skeleton fixture and reads it.
func (f *skeletonFixture) addJava(t *testing.T, id, kind, planKind, source string, extends []string,
	members ...Member) *Item {
	t.Helper()
	pkg := headPart(id)
	f.u.Types[id] = &TypeEntry{"example", "1", manifestType(id, kind, pkg, extends, members...)}
	f.u.BySimple[lastPart(id)] = append(f.u.BySimple[lastPart(id)], id)
	f.u.Plans[id] = kindPlan(planKind)
	path := filepath.Join(t.TempDir(), lastPart(id)+".java")
	if err := os.WriteFile(path, []byte(source), 0o644); err != nil {
		t.Fatal(err)
	}
	f.u.Sources[id] = path
	item, err := (&Porter{U: f.u, Helper: NewHelper(helperPath(t))}).Read("example", "1", id, kind)
	if err != nil {
		t.Fatal(err)
	}
	return item
}

const tokenJava = `package org.springframework.example;

import java.io.Serializable;

public class Token implements Serializable, Cloneable, Marker {

    @java.io.Serial
    private static final long serialVersionUID = 1L;

    public String getName() { return null; }

    @Override
    public Object clone() throws CloneNotSupportedException { return super.clone(); }
}
`

const keyJava = `package org.springframework.example;

public interface Key extends java.io.Serializable {

    String getAlgorithm();
}
`

func TestSerializableAndCloneableLeaveTheBaseList(t *testing.T) {
	f := newSkeletonFixture(t)
	for _, id := range []string{"java.io.Serializable", "java.lang.Cloneable"} {
		f.u.Types[id] = &TypeEntry{"jdk", "1", manifestType(id, "interface", headPart(id), nil)}
	}
	item := f.addJava(t, "org.springframework.example.Token", "class", "class", tokenJava, nil)
	d, err := Derive(item, f.u, Facts{}, nil, false)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(d.Text, "class Token : Marker\n{") {
		t.Error(d.Text)
	}
	// clone() keeps its Java declaration and an open body: a lane writes Java's semantics
	contains(t, d.Text, "Any clone()\n    {\n        // port:body org.springframework.example.Token#clone()")
	if got := d.Rows["org.springframework.example.Token"]; got.Status != "ported" {
		t.Error("the type keeps its classification", got)
	}
	key := f.addJava(t, "org.springframework.example.Key", "interface", "interface", keyJava, nil)
	d, err = Derive(key, f.u, Facts{}, nil, false)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(d.Text, "interface Key\n{") {
		t.Error(d.Text)
	}
	if got := JavaInterfaces(key.Class, key.Scope); len(got) != 0 {
		t.Error(got)
	}
}

func TestContendedAndValueBasedHaveNoEffect(t *testing.T) {
	for _, name := range []string{"jdk.internal.vm.annotation.Contended", "jdk.internal.ValueBased"} {
		if err := CheckAnnotations([]Annotation{{Name: name}}, "type"); err != nil {
			t.Error(err)
		}
	}
}

const updatesJava = `package org.springframework.example;

public abstract class Updates {

    public abstract void update(byte input);

    public abstract void update(byte[] input);

    public abstract void update(byte input[], int offset, int length);

    public abstract void update(String... parts);

    public Updates(java.util.List<String>[] lists) { }
}
`

func TestElementIDsKeepArrayDimensions(t *testing.T) {
	f := newSkeletonFixture(t)
	item := f.addJava(t, "org.springframework.example.Updates", "class", "abstract class", updatesJava, nil)
	var got []string
	for _, m := range item.Class.Methods {
		got = append(got, Signature(m))
	}
	want := []string{"update(byte)", "update(byte[])", "update(byte[],int,int)", "update(String...)"}
	if strings.Join(got, " ") != strings.Join(want, " ") {
		t.Error(got)
	}
	if s := ctorSignature(item.Class.Constructors[0]); s != "<init>(java.util.List[])" { // qualified as written, as the manifest spells it
		t.Error(s)
	}
	d, err := Derive(item, f.u, Facts{}, nil, false)
	if err != nil {
		t.Fatal(err)
	}
	// the C-style declarator is an array parameter in D too
	contains(t, d.Text, "abstract void update(byte[] input, int offset, int length);")
	for _, el := range []string{"update(byte)", "update(byte[])", "update(byte[],int,int)"} {
		if _, ok := d.Rows["org.springframework.example.Updates#"+el]; !ok {
			t.Error("no row for", el, d.RowKeys)
		}
	}
}

const specialJava = `package org.springframework.example;

public class Special extends Counter {

    public Special() { super("special"); }

    @Override
    public int increment() { return 0; }
}
`

func TestStripPendingDropsAnOverrideOfAStrippedBaseMember(t *testing.T) {
	f := newSkeletonFixture(t)
	counter := f.u.Types["org.springframework.example.Counter"].T
	counter.Members = append(counter.Members, Member{Kind: "method", Name: "increment", Signature: sp("increment()"),
		Visibility: sp("public")})
	item := f.addJava(t, "org.springframework.example.Special", "class", "class", specialJava, []string{"Counter"})
	element := "org.springframework.example.Special#increment()"
	filled := map[string][]string{element: {"return 0;"}}
	// the D base declares increment: an override
	d, err := Derive(item, f.u, Facts{Members: map[string]bool{"increment": true}}, filled, true)
	if err != nil {
		t.Fatal(err)
	}
	if _, ok := d.Pending[element]; ok {
		t.Error(d.Pending)
	}
	contains(t, d.Text, "override int increment()")
	// --strip-pending stripped the base's increment (its body isn't written): Special's override goes too
	d, err = Derive(item, f.u, Facts{Members: map[string]bool{"getCount": true}}, filled, true)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(d.Pending[element], "which the D base chain does not declare") {
		t.Error(d.Pending)
	}
	lacks(t, d.Text, "override int increment()")
}
