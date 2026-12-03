// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import (
	"encoding/json"
	"strings"
	"testing"
)

// fakeTypes answers as javac's tree would for the bodies below (B34).
type fakeTypes struct{}

func (fakeTypes) Call(n *Node) *TypedCall {
	if n.Field("name") != nil && n.Field("name").Text() == "hashCode" {
		return &TypedCall{Owner: "java.lang.Object", Name: "hashCode", Dispatch: "super"}
	}
	return nil
}

func (fakeTypes) Node(n *Node) *TypedNode {
	if n.K == "identifier" && n.Text() == "MAX_RADIX" {
		return &TypedNode{Kind: "ident", Type: "int", SymKind: "field", SymOwner: "java.lang.Character",
			SymStatic: true}
	}
	return nil
}

// typedEnv knows Character.MAX_RADIX, which javac finds through a static import.
type typedEnv struct{ fakeEnv }

func (typedEnv) StaticField(typeID, name string) (*Var, error) {
	if typeID == "java.lang.Character" && name == "MAX_RADIX" {
		return &Var{D: "Character.MAX_RADIX", Type: TInt, Final: true, Static: true}, nil
	}
	return nil, Refuse("unknown static field", "%s.%s", typeID, name)
}

func parseAST(t *testing.T, text string) *Node {
	t.Helper()
	var n Node
	if err := json.Unmarshal([]byte(text), &n); err != nil {
		t.Fatal(err)
	}
	return &n
}

// `return super.hashCode() + MAX_RADIX;` in tree-sitter's form
const superAndStatic = `{"k":"block","c":[{"k":"{"},{"k":"return_statement","c":[{"k":"return"},
{"k":"binary_expression","c":[{"k":"method_invocation","f":"left","c":[{"k":"super","f":"object","x":"super"},{"k":"."},
{"k":"identifier","f":"name","x":"hashCode"},{"k":"argument_list","f":"arguments","c":[{"k":"("},{"k":")"}]}]},
{"k":"+","f":"operator"},{"k":"identifier","f":"right","x":"MAX_RADIX"}]},{"k":";"}]},{"k":"}"}]}`

func TestTypedSuperCallAndStaticImport(t *testing.T) {
	body := parseAST(t, superAndStatic)
	m := Member{Returns: TInt, This: "p.Sample"}
	if _, err := Translate(typedEnv{}, body, m); err == nil || !strings.HasPrefix(err.Error(), "call on super") {
		t.Fatalf("without javac's tree: %v", err)
	}
	m.Types = fakeTypes{}
	res, err := Translate(typedEnv{}, body, m)
	if err != nil {
		t.Fatal(err)
	}
	if got := strings.Join(res.Lines, "\n"); got != "return super.hashCode() + Character.MAX_RADIX;" {
		t.Fatalf("lines %q", got)
	}
	if !strings.Contains(strings.Join(res.Rules, " "), "B34") || !res.Receiver {
		t.Fatalf("rules %v, receiver %v", res.Rules, res.Receiver)
	}
}

// javac's overload among several the translator can't separate: an argument passed by reference widening.
func TestTypedChoice(t *testing.T) {
	sub := JType{Kind: Ref, Name: "p.Sub"}
	base := JType{Kind: Ref, Name: "p.Base"}
	other := JType{Kind: Ref, Name: "p.Other"}
	a := &Callee{D: "take", Params: []JType{base}, Element: "p.X#take(Base)"}
	b := &Callee{D: "take", Params: []JType{other}, Element: "p.X#take(Other)"}
	n := parseAST(t, `{"k":"method_invocation","c":[{"k":"identifier","f":"name","x":"take"}]}`)
	tr := &translator{member: Member{Types: choiceTypes{}}, rules: map[string]bool{}}
	c := tr.choose(n, "take", []*Callee{a, b}, []expr{{t: sub, text: "s"}})
	if c.Element != a.Element || !c.Typed || !c.Params[0].Is(sub) || !tr.rules[B34] {
		t.Fatalf("chose %+v", c)
	}
	if text := tr.coerce(expr{t: sub, text: "s"}, c.Params[0], "argument"); text != "s" {
		t.Fatalf("argument %q", text)
	}
	// without javac's tree the call stays refused
	defer func() {
		if r, ok := recover().(*Refusal); !ok || r.Form != "unresolved call" {
			t.Fatalf("refusal %v", r)
		}
	}()
	(&translator{}).choose(n, "take", []*Callee{a, b}, []expr{{t: sub, text: "s"}})
}

type choiceTypes struct{ fakeTypes }

func (choiceTypes) Call(n *Node) *TypedCall {
	return &TypedCall{Owner: "p.X", Name: "take", Params: []string{"p.Base"}, Dispatch: "static",
		ArgConv: [][]string{nil}}
}

// A body that opens a file records and replays in a private directory: FileWriter's
// `super(new FileOutputStream(fileName))` and File's createNewFile, never Math.abs.
func TestSandboxedBodies(t *testing.T) {
	stream := parseAST(t, `{"k":"constructor_body","c":[{"k":"explicit_constructor_invocation","c":[{"k":"super","f":"constructor","x":"super"},
{"k":"argument_list","f":"arguments","c":[{"k":"object_creation_expression","c":[{"k":"new"},
{"k":"type_identifier","f":"type","x":"FileOutputStream"},{"k":"argument_list","f":"arguments","c":[{"k":"identifier","x":"fileName"}]}]}]}]}]}`)
	if why := Sandboxed(stream); !strings.Contains(why, "new FileOutputStream") || Blocking(stream) != "" {
		t.Fatalf("Sandboxed = %q, Blocking = %q", why, Blocking(stream))
	}
	create := parseAST(t, `{"k":"method_invocation","c":[{"k":"identifier","f":"object","x":"f"},{"k":"identifier","f":"name","x":"createNewFile"}]}`)
	if why := Sandboxed(create); !strings.Contains(why, "createNewFile") {
		t.Fatalf("Sandboxed = %q", why)
	}
	abs := parseAST(t, `{"k":"method_invocation","c":[{"k":"identifier","f":"object","x":"Math"},{"k":"identifier","f":"name","x":"abs"}]}`)
	if why := Sandboxed(abs); why != "" {
		t.Fatalf("Sandboxed(Math.abs) = %q", why)
	}
}

// A sandboxed replay enters flint.java.internal.oraclesandbox's private directory before its first case.
func TestSandboxedReplayEntersTheSandbox(t *testing.T) {
	g := "2"
	text, err := DReplay("p.W#open(int)", ReplayTarget{Call: "W.open", Sandbox: true}, []JType{TInt}, TInt,
		[]Case{{Args: []string{"1"}, Result: &g}}, func(string) (string, error) { return "", nil })
	if err != nil {
		t.Fatal(err)
	}
	enter := strings.Index(text, "OracleSandbox.enter()")
	if enter < 0 || !strings.Contains(text, "scope (exit)\n        sandbox.leave();") ||
		enter > strings.Index(text, "W.open(1)") {
		t.Fatal(text)
	}
}
