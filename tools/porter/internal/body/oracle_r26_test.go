// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import (
	"encoding/json"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"testing"

	"flint/tools/porter/internal/tables"
)

// r26ArrayDeviations are the committed bodies whose Temurin outcome for an empty array differs from null's: R26's
// listed deviation D-JDK-20 (api/deviations/D-JDK-20.json names each). The oracle records both cases and replays only
// the empty ones that agree (r26Empty).
var r26ArrayDeviations = []string{
	"java.security.Signature#update(byte[])",
	"java.security.SignatureSpi#engineVerify(byte[],int,int)",
	"java.security.UnresolvedPermission#getUnresolvedCerts()",
	"java.security.cert.PolicyQualifierInfo#<init>(byte[])",
	"javax.crypto.spec.DESKeySpec#<init>(byte[],int)",
	"javax.crypto.spec.DESKeySpec#isParityAdjusted(byte[],int)",
	"javax.crypto.spec.DESKeySpec#isWeak(byte[],int)",
	"javax.crypto.spec.DESedeKeySpec#<init>(byte[],int)",
	"javax.crypto.spec.DESedeKeySpec#isParityAdjusted(byte[],int)",
	"javax.crypto.spec.GCMParameterSpec#<init>(int,byte[])",
	"javax.crypto.spec.IvParameterSpec#<init>(byte[])",
	"javax.crypto.spec.IvParameterSpec#<init>(byte[],int,int)",
	"javax.crypto.spec.PBEKeySpec#<init>(char[],byte[],int)",
	"javax.crypto.spec.PBEKeySpec#<init>(char[],byte[],int,int)",
	"javax.crypto.spec.RC2ParameterSpec#<init>(int,byte[],int)",
	"javax.crypto.spec.RC5ParameterSpec#<init>(int,int,int,byte[],int)",
	"javax.crypto.spec.SecretKeySpec#doSanityCheck(byte[],String)",
}

// TestR26ArrayDeviationsAreListed reads every committed golden: the bodies where Java tells an empty array from null
// are exactly r26ArrayDeviations, and D-JDK-20 names each one.
func TestR26ArrayDeviationsAreListed(t *testing.T) {
	root := tables.Root()
	paths, err := filepath.Glob(filepath.Join(root, "api", "port-oracle", "*", "*.json"))
	if err != nil || len(paths) == 0 {
		t.Skip("no committed goldens")
	}
	var found []string
	for _, path := range paths {
		raw, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		var g GoldenFile
		if err := json.Unmarshal(raw, &g); err != nil {
			t.Fatal(path, err)
		}
		for element, golden := range g.Bodies {
			if r26Distinguished(golden.Cases) {
				found = append(found, element)
			}
		}
	}
	sort.Strings(found)
	want := append([]string{}, r26ArrayDeviations...)
	sort.Strings(want)
	if strings.Join(found, "\n") != strings.Join(want, "\n") {
		t.Errorf("bodies where Java tells an empty array from null:\n%s\nlisted (D-JDK-20):\n%s",
			strings.Join(found, "\n"), strings.Join(want, "\n"))
	}
	deviation, err := os.ReadFile(filepath.Join(root, "api", "deviations", "D-JDK-20.json"))
	if err != nil {
		t.Fatal(err)
	}
	for _, element := range want {
		member := element[strings.LastIndex(element[:strings.Index(element, "#")], ".")+1:]
		_, method, _ := strings.Cut(member, "#")
		if !strings.Contains(string(deviation), "#"+method) {
			t.Errorf("D-JDK-20 doesn't name %s", element)
		}
	}
}

// r26Distinguished reports whether a golden has an empty-array case whose outcome differs from the same case with
// null: the array positions are those where some case passes an array value.
func r26Distinguished(cases []Case) bool {
	var params []JType
	for _, c := range cases {
		in := append(append([]Value{}, c.Ctor...), c.Args...)
		if params == nil {
			params = make([]JType, len(in))
		}
		for i, v := range in {
			if i < len(params) && strings.HasPrefix(v, "[") {
				params[i] = JType{Kind: Array}
			}
		}
	}
	for _, c := range cases {
		flat := Case{Args: append(append([]Value{}, c.Ctor...), c.Args...), Result: c.Result, Throws: c.Throws,
			Observed: c.Observed}
		var all []Case
		for _, o := range cases {
			all = append(all, Case{Args: append(append([]Value{}, o.Ctor...), o.Args...), Result: o.Result,
				Throws: o.Throws, Observed: o.Observed})
		}
		if r26Empty(flat, all, params, nil) {
			return true
		}
	}
	return false
}
