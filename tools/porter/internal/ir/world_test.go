// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

// worldCase loads the world golden case and runs the world pass over it, with the case's api/ directory or dir.
func worldCase(t *testing.T, api string) (*Corpus, *ElementReport, error) {
	t.Helper()
	root := filepath.Join(goldenRoot(t), "cases", "world")
	inputs, err := ReadJTreeDir(filepath.Join(root, "jtree"))
	if err != nil {
		t.Fatal(err)
	}
	if api == "" {
		api = filepath.Join(root, "api")
	}
	st := &State{JTree: inputs, API: api}
	_, err = Default().Run(st, Options{Passes: []string{LoadName, WorldName}, Initial: []string{"jtree"},
		Verify: true})
	return st.Corpus, st.Elements, err
}

func TestWorldElements(t *testing.T) {
	c, rep, err := worldCase(t, "")
	if err != nil {
		t.Fatal(err)
	}
	if rep.ManifestTypes != 4 || rep.ManifestMembers != 14 || rep.Matched != 14 || len(rep.Unmatched) != 0 ||
		len(rep.Ambiguous) != 0 {
		t.Fatalf("report: %+v", rep)
	}
	// the manifest's spelling wins over the rule's (Pair as the source writes it, not World.Pair)
	if want := []string{"w.World#implicit(Pair) <- w.World#implicit(World.Pair)"}; !reflect.DeepEqual(rep.Respelled, want) {
		t.Errorf("respelled %q, want %q", rep.Respelled, want)
	}
	for why, want := range map[string]string{
		"private":       "w.World#hidden(int[][],Map.Entry...)",
		"mandated":      "w.World.Level#valueOf(String)",
		"unlisted-type": "w.Named#name()",
	} {
		found := false
		for _, e := range rep.Spelled[why] {
			found = found || e == want
		}
		if !found {
			t.Errorf("spelled[%s] = %q, want %s in it", why, rep.Spelled[why], want)
		}
	}
	elements := map[string]string{}
	for _, u := range c.Units {
		Walk(u.Decls[0], "", func(_ string, n *Node) bool {
			if n.Element != "" {
				elements[n.Sym] = n.Element
			}
			return true
		})
	}
	for sym, want := range map[string]string{
		"T:w.World$Inner": "w.World.Inner",
		"M:w.World.max(Ljava/lang/Comparable;Ljava/lang/Comparable;)Ljava/lang/Comparable;": "w.World#max(K,K)",
		"M:w.World.<init>(Ljava/lang/Number;)V":                                             "w.World#<init>(N)",
		"M:w.World.put([Ljava/lang/String;)V":                                               "w.World#put(String...)",
		"F:w.World.amount:Ljava/lang/Number;":                                               "w.World#amount",
		"M:w.World$Pair.left()I":                                                            "w.World.Pair#left()",
	} {
		if elements[sym] != want {
			t.Errorf("%s: element %q, want %q", sym, elements[sym], want)
		}
	}
	world := map[string]*Symbol{}
	for _, s := range c.World.Symbols {
		world[s.Sym] = s
	}
	for sym, want := range map[string]Symbol{
		"T:java.util.Map$Entry": {Element: "java.util.Map.Entry", Status: StatusMapped,
			D: "flint.java.util.map.Map.Entry"},
		"M:java.util.Map$Entry.getKey()Ljava/lang/Object;": {Element: "java.util.Map.Entry#getKey()",
			Status: StatusMapped, D: "flint.java.util.map.Map.Entry.getKey"},
		"M:java.util.Map.entrySet()Ljava/util/Set;": {Element: "java.util.Map#entrySet()", Status: StatusMapped,
			Row: "java.util.Map#**", D: "flint.java.util.map.Map"},
		"M:java.time.DayOfWeek.values()[Ljava/time/DayOfWeek;": {Element: "java.time.DayOfWeek#values()",
			Status: StatusExcluded, Row: "java.time.**", Category: "time"},
		"F:java.lang.System.out:Ljava/io/PrintStream;": {Element: "java.lang.System#out", Status: StatusExcluded,
			Category: "io"},
		"M:java.lang.String.valueOf(Ljava/lang/Object;)Ljava/lang/String;": {Element: "java.lang.String#valueOf(Object)",
			Status: StatusUnmapped},
	} {
		s := world[sym]
		if s == nil {
			t.Errorf("%s: not in the world", sym)
			continue
		}
		got := Symbol{Element: s.Element, Status: s.Status, Row: s.Row, D: s.D, Category: s.Category}
		if !reflect.DeepEqual(got, want) {
			t.Errorf("%s: %+v, want %+v", sym, got, want)
		}
	}
}

// TestWorldReportsManifestGaps: a manifest member no declaration matches, or two match, is reported, never guessed.
func TestWorldReportsManifestGaps(t *testing.T) {
	api := t.TempDir()
	src := filepath.Join(goldenRoot(t), "cases", "world", "api")
	if err := copyTree(src, api); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(api, "upstream", "w-1.json")
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	text := strings.Replace(string(data), `"signature": "first(Map)"`, `"signature": "first(Set)"`, 1)
	text = strings.Replace(text, `"signature": "put(Object)"`, `"signature": "put(Inner)"`, 1)
	if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	_, rep, err := worldCase(t, api)
	if err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(rep.Unmatched, []string{"w.World#first(Set)"}) {
		t.Errorf("unmatched %q", rep.Unmatched)
	}
	if len(rep.Ambiguous) != 1 || !strings.HasPrefix(rep.Ambiguous[0], "w.World#put(Inner) (also w.World#put(World.Inner)") {
		t.Errorf("ambiguous %q", rep.Ambiguous)
	}
	if _, _, err := worldCase(t, filepath.Join(t.TempDir(), "none")); err == nil {
		t.Error("a missing api directory loads")
	}
}

// TestWorldVerify: after world, the checker requires element IDs and statuses.
func TestWorldVerify(t *testing.T) {
	for _, tc := range []struct {
		msg     string
		breakIt func(c *Corpus)
	}{
		{"without its element ID after world", func(c *Corpus) { c.World.Symbols[0].Element = "" }},
		{`status "predicted?" after world`, func(c *Corpus) { c.World.Symbols[0].Status = "predicted?" }},
		{"Method M:w.World.name()Ljava/lang/String; without its element ID", func(c *Corpus) {
			for _, m := range c.Unit("w.World").Decls[0].Members {
				if m.Name == "name" {
					m.Element = ""
				}
			}
		}},
	} {
		c, _, err := worldCase(t, "")
		if err != nil {
			t.Fatal(err)
		}
		tc.breakIt(c)
		found := false
		for _, p := range Verify(c) {
			found = found || p.Inv == "I3" && strings.Contains(p.Msg, tc.msg)
		}
		if !found {
			t.Errorf("%q: not reported", tc.msg)
		}
	}
}

func TestDescriptorsAndSpellings(t *testing.T) {
	ps, err := parseDesc("([[ILjava/util/Map$Entry;J)V")
	if err != nil || !reflect.DeepEqual(ps, []descParam{{2, "int"}, {0, "java.util.Map$Entry"}, {0, "long"}}) {
		t.Fatalf("parseDesc: %v %v", ps, err)
	}
	for _, bad := range []string{"I", "(Ljava/lang/String", "(Q)V", "([)V"} {
		if _, err := parseDesc(bad); err == nil {
			t.Errorf("parseDesc(%q): no error", bad)
		}
	}
	name, sp, call := parseSignature("log(System.Logger.Level,String,Object...)")
	if name != "log" || !call || !reflect.DeepEqual(sp, []spelledParam{{0, "System.Logger.Level"}, {0, "String"},
		{1, "Object"}}) {
		t.Fatalf("parseSignature: %s %v %v", name, sp, call)
	}
	if name, sp, call := parseSignature("since"); name != "since" || call || sp != nil {
		t.Fatalf("parseSignature(since): %s %v %v", name, sp, call)
	}
	for sig, want := range map[string]string{"I": "int", "[[TK;": "K[][]", "Ljava/util/Map<TK;TV;>.Entry<TK;TV;>;": "Map.Entry",
		"[Ljava/lang/String;": "String[]"} {
		if got := spellSig(sig); got != want {
			t.Errorf("spellSig(%s) = %s, want %s", sig, got, want)
		}
	}
	vars := map[string]string{"K": "Comparable", "T": "K"}
	canon := func(b string) string { return strings.ReplaceAll(b, "$", ".") }
	for _, tc := range []struct {
		sp   spelledParam
		dp   descParam
		want bool
	}{
		{spelledParam{0, "T"}, descParam{0, "java.lang.Comparable"}, true},
		{spelledParam{1, "Entry"}, descParam{1, "java.util.Map$Entry"}, true},
		{spelledParam{0, "Map.Entry"}, descParam{0, "java.util.Map$Entry"}, true},
		{spelledParam{0, "Entry"}, descParam{1, "java.util.Map$Entry"}, false},
		{spelledParam{0, "Date"}, descParam{0, "java.util.Updated"}, false},
		{spelledParam{0, "int"}, descParam{0, "long"}, false},
	} {
		if got := matches(tc.sp, tc.dp, vars, canon); got != tc.want {
			t.Errorf("matches(%v, %v) = %v", tc.sp, tc.dp, got)
		}
	}
	if got := spellDesc("m", "(Ljava/util/Map$Entry;[I)V", canon); got != "m(Map.Entry,int[])" {
		t.Errorf("spellDesc: %s", got)
	}
}

// TestWorldCLI runs load and world through the ir subcommand: the world digest it prints is the dump's, the report
// is written, and the dump reads back byte for byte.
func TestWorldCLI(t *testing.T) {
	var out, errOut strings.Builder
	dir := t.TempDir()
	root := filepath.Join(goldenRoot(t), "cases", "world")
	report := filepath.Join(dir, "elements.json")
	args := []string{"--jtree", filepath.Join(root, "jtree"), "--passes", "load,world", "--api",
		filepath.Join(root, "api"), "--verify-ir", "--dump-ir", "world", "--output", dir, "--elements-report", report}
	if s := Main(args, "", &out, &errOut); s != 0 {
		t.Fatalf("%d %s", s, errOut.String())
	}
	world, err := os.ReadFile(filepath.Join(dir, "01-world", WorldFile))
	if err != nil {
		t.Fatal(err)
	}
	sum := sha256.Sum256(world)
	if !strings.Contains(out.String(), "world sha256 "+hex.EncodeToString(sum[:])) ||
		!strings.Contains(out.String(), "14 of 14 manifest members matched, 0 unmatched, 0 ambiguous") {
		t.Fatalf("%s", out.String())
	}
	var rep ElementReport
	data, err := os.ReadFile(report)
	if err != nil || json.Unmarshal(data, &rep) != nil || rep.Matched != 14 {
		t.Fatalf("report: %v %s", err, data)
	}
	c, err := ReadDir(filepath.Join(dir, "01-world"))
	if err != nil {
		t.Fatal(err)
	}
	again := t.TempDir()
	if err := WriteDir(c, again); err != nil {
		t.Fatal(err)
	}
	if diffs, err := compareTrees(filepath.Join(dir, "01-world"), again); err != nil || len(diffs) > 0 {
		t.Fatalf("%v %v", err, diffs)
	}
	if s := Main([]string{"--jtree", filepath.Join(root, "jtree"), "--elements-report", report}, "", &out,
		&errOut); s != 2 {
		t.Fatalf("a report without the world pass: status %d", s)
	}
}
