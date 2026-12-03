// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import "testing"

// TestThrowableOverridesFollowTheDChain: with its base generated in the same batch, an exception's getMessage()
// overrides something in D only where a Flint class sits between it and druntime's Exception.
func TestThrowableOverridesFollowTheDChain(t *testing.T) {
	getMessage := Member{Kind: "method", Name: "getMessage", Signature: sp("getMessage()"), Visibility: sp("public")}
	types := map[string]*TypeEntry{
		"java.lang.Throwable":        {"jdk", "1", manifestType("java.lang.Throwable", "class", "java.lang", nil, getMessage)},
		"java.lang.Exception":        {"jdk", "1", manifestType("java.lang.Exception", "class", "java.lang", []string{"Throwable"})},
		"java.lang.RuntimeException": {"jdk", "1", manifestType("java.lang.RuntimeException", "class", "java.lang", []string{"Exception"})},
		"p.Base":                     {"jdk", "1", manifestType("p.Base", "class", "p", []string{"Exception"})},
		"p.Direct":                   {"jdk", "1", manifestType("p.Direct", "class", "p", []string{"Base"}, getMessage)},
		"p.Runtime":                  {"jdk", "1", manifestType("p.Runtime", "class", "p", []string{"RuntimeException"}, getMessage)},
		"p.Middle":                   {"jdk", "1", manifestType("p.Middle", "class", "p", []string{"Exception"}, getMessage)},
		"p.Below":                    {"jdk", "1", manifestType("p.Below", "class", "p", []string{"Middle"}, getMessage)},
	}
	u := newFakeUniverse(types, map[string]*Row{"java.lang.RuntimeException": row("flint.java.lang.RuntimeException")},
		map[string]*Plan{})
	for typeID, want := range map[string]bool{"p.Direct": false, "p.Runtime": true, "p.Below": true} {
		declared, known := ThrowableChainDeclares(u, typeID, "getMessage()")
		if !known || declared != want {
			t.Errorf("%s: declared %v known %v", typeID, declared, known)
		}
	}
}
