// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"crypto/sha256"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/ir"
)

// Translation validation over a FIR corpus (B9). The base tree is the stage-L corpus printed as it is; the opt tree
// is the corpus after the optimizer passes (stage O), printed the same way. Every translated body the oracle can
// call is sampled from its FIR types (IRBodies, irsample.go); a body with a golden gets its `port:oracle` replay, and
// every one gets its `port:record` record, over the golden's inputs or, without a golden, the inputs sampled from
// its types. The replay and record text is written once, from the base corpus, into both trees: a pass may change
// how a body computes, never how the oracle calls it.

// OptimizerPasses are the registered optimizer passes (compiler-ir.md 4), in their default order: --opt=all. Phase
// C adds them one at a time: O4 (erased engines under thin template façades, 4.4) is the first.
var OptimizerPasses = []*ir.Pass{ir.O4Pass}

// FIRTV is a FIR corpus's translation validation.
type FIRTV struct {
	Corpus   *ir.Corpus
	Passes   *ir.Registry            // the optimizer passes a pass list names
	Printer  *Printer                //
	Goldens  map[string]*body.Golden // element -> Temurin's golden (api/port-oracle's form)
	Excluded map[string]string       // element -> why the oracle can't call it here
	bodies   []*IRBody
	texts    map[string]string // D module -> the replay and record text appended to it
}

// firCallable is why TV on FIR can't call a body ("" when it can): a body that reads its object needs a receiver
// constructor, which the FIR path doesn't plan yet (Porter.plan does it for the emitter's bodies).
func firCallable(b *IRBody) string {
	switch {
	case b.Method.Body == nil || b.Method.Body.K != "Block":
		return "not a translated body"
	case b.Unit.DModule == "" || b.Owner.DName == "" || b.Method.DName == "" && !b.Ctor:
		return "not a stage-L declaration"
	case !b.Ctor && !b.Static && b.Receiver:
		return "it reads its object: no receiver constructor is planned on FIR yet"
	}
	for _, p := range b.Params {
		if !body.Sampleable(p) {
			return "a parameter of type " + p.String()
		}
	}
	return ""
}

// firTarget is how a replay or record reaches a FIR body.
func firTarget(b *IRBody) body.ReplayTarget {
	class, member := b.Owner.DName, b.Method.DName
	if n := len(b.Owner.TypeParams); n > 0 {
		// a generic owner is called through its erasure's instance, as Temurin calls the erased method: O4 keeps
		// the call valid whether the member stays in the façade or moves to the engine
		class += "!(" + strings.TrimSuffix(strings.Repeat("Object, ", n), ", ") + ")"
	}
	switch {
	case b.Ctor:
		return body.ReplayTarget{New: class}
	case b.Static:
		return body.ReplayTarget{Call: class + "." + member}
	}
	// a body that never reads its object, called on one made without a constructor (as Porter.replayOf does)
	return body.ReplayTarget{Call: "self." + class + "." + member,
		Setup: "    auto storage = new void[__traits(classInstanceSize, " + class + ")];\n" +
			"    storage[] = __traits(initSymbol, " + class + ")[];\n" +
			"    auto self = cast(" + class + ") storage.ptr; // no constructor: the body never reads it\n"}
}

// FIRDigest is a FIR body's golden key: the oracle version and the method's canonical FIR bytes.
func FIRDigest(m *ir.Node) string {
	data, err := ir.Marshal(m)
	if err != nil {
		panic(err)
	}
	sum := sha256.Sum256(append([]byte(body.OracleVersion+"\n"), data...))
	return fmt.Sprintf("%x", sum[:])
}

// Prepare samples the corpus's bodies and writes their replays and records.
func (f *FIRTV) Prepare() ([]TVBody, error) {
	if f.Excluded == nil {
		f.Excluded = map[string]string{}
	}
	f.texts = map[string]string{}
	var out []TVBody
	for _, b := range IRBodies(f.Corpus) {
		if why := firCallable(b); why != "" {
			f.Excluded[b.Element] = why
			continue
		}
		target := firTarget(b)
		g := f.Goldens[b.Element]
		var cases []body.Case
		if g != nil {
			cases = g.Cases
		} else {
			for _, in := range IRInputs(b, nil, nil) {
				cases = append(cases, body.Case{Args: in})
			}
		}
		tb := TVBody{Element: b.Element, Module: b.Unit.DModule, Record: true}
		var text strings.Builder
		if g != nil {
			replay, err := body.DReplay(b.Element, target, b.Params, b.Returns, g.Cases, func(java string) (string,
				error) {
				return "", fmt.Errorf("the thrown %s is not mapped in a FIR case", java)
			})
			if err != nil {
				f.Excluded[b.Element] = "replay: " + err.Error()
				continue
			}
			text.WriteString("\n" + replay + "\n")
			tb.Replay = true
		}
		record, err := body.DRecord(b.Element, target, b.Params, cases)
		if err != nil {
			f.Excluded[b.Element] = "record: " + err.Error()
			continue
		}
		text.WriteString("\n" + record + "\n")
		f.texts[b.Unit.DModule] += text.String()
		f.bodies = append(f.bodies, b)
		out = append(out, tb)
	}
	return out, nil
}

// Build is the TVBuilder: the corpus after the passes, printed, with the replays and records appended.
func (f *FIRTV) Build(passes []string) (TVTree, error) {
	c, err := cloneCorpus(f.Corpus)
	if err != nil {
		return nil, err
	}
	if len(passes) > 0 {
		if _, err := f.Passes.Run(&ir.State{Corpus: c}, ir.Options{Passes: passes, Initial: []string{"fir"},
			Verify: true}); err != nil {
			return nil, err
		}
	}
	byModule := map[string][]*ir.Unit{}
	for _, u := range c.Units {
		byModule[u.DModule] = append(byModule[u.DModule], u)
	}
	tree := TVTree{}
	for module, units := range byModule {
		text, err := f.Printer.ModuleText(units)
		if err != nil {
			return nil, fmt.Errorf("%s: %w", module, err)
		}
		tree[strings.ReplaceAll(module, ".", "/")+".d"] = text + f.texts[module]
	}
	return tree, nil
}

// cloneCorpus copies a corpus through its canonical bytes, so a pass run on the copy leaves the original alone.
func cloneCorpus(c *ir.Corpus) (*ir.Corpus, error) {
	out := &ir.Corpus{}
	copyOf := func(from, to any) error {
		data, err := ir.Marshal(from)
		if err != nil {
			return err
		}
		return ir.Unmarshal(data, to)
	}
	if err := copyOf(&c.Header, &out.Header); err != nil {
		return nil, err
	}
	if err := copyOf(&c.World, &out.World); err != nil {
		return nil, err
	}
	for _, u := range c.Units {
		v := &ir.Unit{}
		if err := copyOf(u, v); err != nil {
			return nil, err
		}
		out.Units = append(out.Units, v)
	}
	return out, nil
}

// ReadFIRGoldens reads the golden files under dir (<type>.json, flint.port-oracle/2), keeping each body whose golden
// matches its FIR digest.
func ReadFIRGoldens(dir string, bodies []*IRBody) map[string]*body.Golden {
	out := map[string]*body.Golden{}
	files := map[string]*body.GoldenFile{}
	for _, b := range bodies {
		path := filepath.Join(dir, b.TypeID+".json")
		g, ok := files[path]
		if !ok {
			g = readGolden(path)
			files[path] = g
		}
		if g == nil {
			continue
		}
		if old := g.Bodies[b.Element]; old != nil && old.Source == FIRDigest(b.Method) {
			out[b.Element] = old
		}
	}
	return out
}

// RecordFIRGoldens records the bodies' goldens on the pinned Temurin under cache, sampled from their FIR types,
// and writes them to dir; it returns the bodies Temurin couldn't run, with why.
func RecordFIRGoldens(cache, dir, scratch string, bodies []*IRBody, log func(string)) (map[string]*body.Golden,
	map[string]string, error) {
	p := &Porter{U: &Universe{Cache: cache, Types: map[string]*TypeEntry{}}}
	var infos []*oracleInfo
	for _, b := range bodies {
		if firCallable(b) != "" {
			continue
		}
		infos = append(infos, &oracleInfo{element: b.Element, typeID: b.TypeID, name: b.Name, static: b.Static,
			ctor: b.Ctor, params: b.Params, returns: b.Returns, literals: b.Literals, digest: FIRDigest(b.Method)})
	}
	recorded, why := p.runJava(infos, scratch, log)
	out := map[string]*body.Golden{}
	files := map[string]*body.GoldenFile{}
	for _, info := range infos {
		cases := recorded[info.element]
		if cases == nil {
			continue
		}
		g := &body.Golden{Source: info.digest, Cases: cases}
		out[info.element] = g
		file := files[info.typeID]
		if file == nil {
			file = &body.GoldenFile{Schema: body.OracleVersion, Java: OracleJava, Type: info.typeID,
				Bodies: map[string]*body.Golden{}}
			files[info.typeID] = file
		}
		file.Bodies[info.element] = g
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return nil, nil, err
	}
	types := make([]string, 0, len(files))
	for t := range files {
		types = append(types, t)
	}
	sort.Strings(types)
	for _, t := range types {
		if err := os.WriteFile(filepath.Join(dir, t+".json"), files[t].Marshal(), 0o644); err != nil {
			return nil, nil, err
		}
	}
	return out, why, nil
}
