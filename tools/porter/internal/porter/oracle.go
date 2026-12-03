// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bufio"
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/body"
)

// The body oracle's run (porter-plan gate (c)): goldens recorded on the pinned Temurin under
// api/port-oracle/<upstream>-<tag>/<type>.json, a `port:oracle` unittest per body generated beside its type, and a
// runner that executes exactly those unittests on DMD and LDC. With --oracle, a translated body lands only when its
// replay passes on both.

// OracleJava is the pinned Java runtime under the API cache.
const OracleJava = "temurin-jdk-21.0.13+9"

type oracleInfo struct {
	element, typeID, project, tag string
	name                          string // Java's method name
	dClass, dMember               string
	static, receiver, ctor        bool
	params                        []body.JType
	returns                       body.JType
	digest                        string
	// set per oracle round: the constructor that makes a receiver, or a constructor body's observers
	maker     *classMember
	observers []*classMember
	hand      bool // a lane wrote it (a port:body region): never refused, reported
	literals  map[string][]body.Value
	extra     [][]body.Value // a lane's own inputs from the golden file
	noOracle  string         // why a hand body can't be sampled
	blocks    string         // why the oracle never calls it on Temurin (body.Blocking)
}

// classMember is a constructor or a zero-argument observer of a type, as the oracle can call it.
type classMember struct {
	element, name, dName string
	params               []body.JType
	returns              body.JType
}

// classInfo is what the oracle needs of a type to make objects and look at them.
type classInfo struct {
	abstract, noCtors bool
	ctors, observers  []*classMember
}

// noteClass records a type's constructors and observers whose types the oracle can sample and compare.
func (b *BodyTranslator) noteClass(ctx *context, env *typeEnv) {
	info := &classInfo{abstract: has(ctx.decl.Modifiers, "abstract") || ctx.javaInterface,
		noCtors: len(ctx.decl.Constructors) == 0}
	typed := func(params []Param) ([]body.JType, bool) {
		var out []body.JType
		for _, p := range params {
			if p.Variadic {
				return nil, false
			}
			t, err := env.Type(p.TypeText())
			if err != nil || !body.Sampleable(t) {
				return nil, false
			}
			out = append(out, t)
		}
		return out, true
	}
	for _, c := range ctx.decl.Constructors {
		if str(c.TypeParameters) != "" {
			continue
		}
		if params, ok := typed(c.Parameters); ok {
			info.ctors = append(info.ctors, &classMember{element: ctx.typeID + "#" + ctorSignature(c), name: "<init>",
				params: params})
		}
	}
	if info.noCtors {
		info.ctors = append(info.ctors, &classMember{element: ctx.typeID + "#<init>()", name: "<init>"})
	}
	for _, m := range ctx.decl.Methods {
		if has(m.Modifiers, "static") || len(m.Parameters) > 0 || str(m.TypeParameters) != "" ||
			has(m.Modifiers, "native") {
			continue
		}
		if _, isObject := javaObject[Signature(m)]; isObject {
			continue
		}
		t, err := env.Type(str(m.Type) + str(m.Dimensions))
		if err != nil || (t.Kind != body.Prim && t.Kind != body.Str) {
			continue
		}
		info.observers = append(info.observers, &classMember{element: ctx.typeID + "#" + Signature(m), name: m.Name,
			dName: DName(m.Name), returns: t})
	}
	b.mu.Lock()
	b.classes[ctx.typeID] = info
	b.mu.Unlock()
}

// declared is the set of a derived type's elements its D text declares.
func declared(d *Derived) map[string]bool {
	out := map[string]bool{}
	for _, el := range d.RowKeys {
		if !d.IsBody(el) {
			out[el] = true
		}
	}
	return out
}

// plan sets a body's receiver constructor or observers for this round; "" when it has an oracle, else why not.
func (b *BodyTranslator) plan(info *oracleInfo, d *Derived) string {
	b.mu.Lock()
	class := b.classes[info.typeID]
	b.mu.Unlock()
	info.maker, info.observers = nil, nil
	if why := oracleable(info); why != "" {
		return why
	}
	if !info.ctor && (info.static || !info.receiver) {
		return ""
	}
	if class == nil || class.abstract {
		return "an abstract class's body that reads its object"
	}
	if d == nil {
		return "the type is not emitted"
	}
	have := declared(d)
	if info.ctor {
		for _, o := range class.observers {
			if have[o.element] && o.element != info.element {
				info.observers = append(info.observers, o)
			}
		}
		return ""
	}
	for _, c := range class.ctors {
		usable := have[c.element] || (class.noCtors && !strings.Contains(d.Text, "@disable this();"))
		if usable && (info.maker == nil || len(c.params) > len(info.maker.params)) {
			info.maker = c
		}
	}
	if info.maker == nil {
		return "no declared constructor with sampleable parameters to make the receiver"
	}
	return ""
}

type replayText struct {
	text    string
	imports [][2]string // (name, symbol)
}

func (b *BodyTranslator) remember(ctx *context, s *sibling, res *body.Result, file *body.File) {
	if s == nil {
		return
	}
	ast := file.Find(s.line(), s.name())
	info := &oracleInfo{element: s.element, typeID: ctx.typeID, project: ctx.item.Project, tag: ctx.item.Tag,
		name: s.method.Name, dClass: DName(ctx.decl.Name), dMember: DName(s.method.Name), static: s.static,
		receiver: res.Receiver, ctor: s.ctor, params: s.params, returns: s.returns, digest: body.SourceDigest(ast),
		literals: body.Literals(ast), blocks: body.Blocking(ast)}
	b.mu.Lock()
	b.info[s.element] = info
	b.mu.Unlock()
}

// replays is the unittest text Derive appends after a type: one block per generated body with a replay.
func (b *BodyTranslator) replays(ctx *context) string {
	var elements []string
	for el := range ctx.generated {
		elements = append(elements, el)
	}
	for el := range ctx.filled { // the batch's filled bodies: only this type's
		if strings.HasPrefix(el, ctx.typeID+"#") {
			elements = append(elements, el)
		}
	}
	sort.Strings(elements)
	var out strings.Builder
	b.mu.Lock()
	defer b.mu.Unlock()
	for _, el := range elements {
		r := b.replay[el]
		if r == nil {
			continue
		}
		for _, imp := range r.imports {
			ctx.scope.Used.Set(imp[0], imp[1])
		}
		out.WriteString("\n\n" + r.text)
	}
	return out.String()
}

// oracleable is "" when the oracle can sample and compare a body, else why not.
func oracleable(i *oracleInfo) string {
	switch {
	case !i.ctor && !body.Comparable(i.returns):
		return "a result of type " + i.returns.String()
	}
	for _, p := range i.params {
		if !body.Sampleable(p) {
			return "a parameter of type " + p.String()
		}
	}
	return ""
}

func (i *oracleInfo) makerElement() string {
	if i.maker == nil {
		return ""
	}
	return i.maker.element
}

func (i *oracleInfo) observerNames() []string {
	var out []string
	for _, o := range i.observers {
		out = append(out, o.name)
	}
	return out
}

func (p *Porter) goldenPath(root string, i *oracleInfo) string {
	return filepath.Join(root, "api", "port-oracle", i.project+"-"+i.tag, i.typeID+".json")
}

func readGolden(path string) *body.GoldenFile {
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil
	}
	var g body.GoldenFile
	if json.Unmarshal(raw, &g) != nil || g.Schema != body.OracleVersion {
		return nil
	}
	return &g
}

// OracleOptions are the emit's oracle settings.
type OracleOptions struct {
	GoldenRoot string // the checkout (--in-place) or the output directory the goldens are written under
}

// Oracle runs one round over an emit's translated bodies: it refuses those without an oracle, records missing
// goldens, writes replays, and once the replays are in the modules, runs them. It reports whether the emit must be
// derived again (replays added or bodies refused).
func (p *Porter) Oracle(result *EmitResult, scratch string, opts OracleOptions, log func(string)) bool {
	b := p.U.Bodies
	present := map[string]bool{}
	modules := map[string]Place{}
	for place, text := range result.Files {
		for _, s := range translatedSpans(text) {
			present[s.element] = true
		}
		_ = place
	}
	for _, t := range result.Order {
		if item := result.Items[t]; item != nil {
			modules[item.Module] = item.Place
		}
	}
	// bodies lanes wrote by hand in the emitted types: replayed like translated ones, but reported, never refused
	b.mu.Lock()
	for el, info := range b.hand {
		if d := result.Derived[info.typeID]; d != nil && !b.handDone[el] {
			present[el] = true
		}
	}
	b.mu.Unlock()
	var elements []string
	for el := range present {
		elements = append(elements, el)
	}
	sort.Strings(elements)
	changed := false
	var need []*oracleInfo
	for _, el := range elements {
		b.mu.Lock()
		info, replayed, passed := b.info[el], b.replay[el] != nil, b.passed[el]
		_, unchecked := b.NoOracle[el]
		b.mu.Unlock()
		if passed || replayed || unchecked {
			continue
		}
		if info == nil {
			changed = b.fail(el, "no oracle: the body was not recorded") || changed
			continue
		}
		if info.noOracle != "" {
			changed = b.fail(el, "no oracle: "+info.noOracle) || changed
			continue
		}
		if info.blocks != "" {
			changed = b.fail(el, "no oracle: "+info.blocks) || changed
			continue
		}
		if why := b.plan(info, result.Derived[info.typeID]); why != "" {
			changed = b.fail(el, "no oracle: "+why) || changed
			continue
		}
		need = append(need, info)
	}
	if len(need) > 0 {
		goldens := p.recordGoldens(need, scratch, opts, log)
		for _, info := range need {
			g := goldens[info.element]
			if g == nil {
				continue // refused while recording
			}
			target := body.ReplayTarget{Call: info.dClass + "." + info.dMember}
			switch {
			case info.ctor:
				target = body.ReplayTarget{New: info.dClass}
				for _, o := range info.observers {
					target.Observers = append(target.Observers, o.dName)
					target.ObserverTypes = append(target.ObserverTypes, o.returns)
				}
			case info.maker != nil:
				target = body.ReplayTarget{Call: info.dMember, New: info.dClass, CtorParams: info.maker.params}
			case !info.static:
				// a non-virtual call: LDC leaves an abstract class's vtable empty
				target.Call = "self." + info.dClass + "." + info.dMember
				target.Setup = "    auto storage = new void[__traits(classInstanceSize, " + info.dClass + ")];\n" +
					"    storage[] = __traits(initSymbol, " + info.dClass + ")[];\n" +
					"    auto self = cast(" + info.dClass + ") storage.ptr; // no constructor: the body never reads it\n"
			}
			var imports [][2]string
			exception := func(java string) (string, error) {
				row := MappedRow(p.U, java)
				if row == nil || row.DName() == "" {
					return "", fmt.Errorf("the thrown %s is not mapped", java)
				}
				imports = append(imports, [2]string{lastPart(row.DName()), row.DName()})
				return lastPart(row.DName()), nil
			}
			if _, npe := body.NullStrings(g.Cases, info.params, target.CtorParams); npe {
				b.mu.Lock()
				b.nullR26[info.element] = true
				b.mu.Unlock()
			}
			text, err := body.DReplay(info.element, target, info.params, info.returns, g.Cases, exception)
			if err != nil {
				changed = b.fail(info.element, "no oracle: "+err.Error()) || changed
				continue
			}
			if text, err = formatTop(p.U.Root, text); err != nil {
				changed = b.fail(info.element, "no oracle: "+err.Error()) || changed
				continue
			}
			b.mu.Lock()
			b.replay[info.element] = &replayText{text: text, imports: imports}
			b.mu.Unlock()
			changed = true
		}
		return true
	}
	if changed {
		return true
	}
	// every present body has its replay in the modules: run the ones not yet passed
	byModule := map[string][]string{}
	for _, el := range elements {
		b.mu.Lock()
		info, passed := b.info[el], b.passed[el]
		_, unchecked := b.NoOracle[el]
		b.mu.Unlock()
		if passed || info == nil || unchecked || b.handDoneOf(el) {
			continue
		}
		for _, t := range result.Order {
			if t == info.typeID || strings.HasPrefix(info.typeID, t+".") {
				byModule[result.Items[t].Module] = append(byModule[result.Items[t].Module], el)
			}
		}
	}
	names := make([]string, 0, len(byModule))
	for m := range byModule {
		names = append(names, m)
	}
	sort.Strings(names)
	type job struct{ module, compiler string }
	var jobs []job
	for _, m := range names {
		for _, c := range Compilers {
			jobs = append(jobs, job{m, c})
		}
	}
	outcomes := make([]map[string]string, len(jobs)) // element -> "" (passed) or the failure
	parallel(len(jobs), func(i int) {
		outcomes[i] = p.runReplays(result, scratch, jobs[i].module, jobs[i].compiler, byModule[jobs[i].module])
	})
	verdict := map[string]string{}
	for i, j := range jobs {
		for _, el := range byModule[j.module] {
			failure, ok := outcomes[i][el]
			if !ok {
				failure = "no result"
			}
			if failure != "" && verdict[el] == "" {
				verdict[el] = j.compiler + ": " + failure
			} else if _, seen := verdict[el]; !seen {
				verdict[el] = ""
			}
		}
	}
	for el, failure := range verdict {
		b.mu.Lock()
		if failure == "" {
			b.passed[el] = true
		} else {
			delete(b.replay, el)
		}
		b.mu.Unlock()
		if failure != "" {
			changed = b.fail(el, "oracle: "+failure) || changed
		} else {
			b.mu.Lock()
			if b.hand[el] != nil {
				b.handDone[el] = true
				b.HandReport[el] = "verified"
			}
			b.mu.Unlock()
		}
	}
	return changed
}

// recordGoldens loads each body's golden or records it on Temurin; a body whose recording fails is refused.
func (p *Porter) recordGoldens(need []*oracleInfo, scratch string, opts OracleOptions,
	log func(string)) map[string]*body.Golden {
	b := p.U.Bodies
	out := map[string]*body.Golden{}
	files := map[string]*body.GoldenFile{}
	var record []*oracleInfo
	for _, info := range need {
		path := p.goldenPath(opts.GoldenRoot, info)
		g, ok := files[path]
		if !ok {
			g = readGolden(path)
			if g == nil && opts.GoldenRoot != p.U.Root {
				g = readGolden(p.goldenPath(p.U.Root, info))
			}
			if g == nil {
				g = &body.GoldenFile{Schema: body.OracleVersion, Java: OracleJava, Type: info.typeID,
					Bodies: map[string]*body.Golden{}}
			}
			files[path] = g
		}
		old := g.Bodies[info.element]
		if old != nil {
			info.extra = old.Extra // a lane's own inputs (the golden's "extra") are recorded with the sampled ones
		}
		if old != nil && old.Source == info.digest && old.Ctor == info.makerElement() &&
			strings.Join(old.Observers, ",") == strings.Join(info.observerNames(), ",") && old.HasExtra() {
			out[info.element] = old
			continue
		}
		record = append(record, info)
	}
	if len(record) > 0 {
		recorded, why := p.runJava(record, scratch, log)
		for _, info := range record {
			cases := recorded[info.element]
			if cases == nil {
				reason := why[info.element]
				if reason == "" {
					reason = "Temurin did not run the body"
				}
				b.fail(info.element, "no oracle: "+reason)
				continue
			}
			g := &body.Golden{Source: info.digest, Ctor: info.makerElement(), Observers: info.observerNames(),
				Extra: info.extra, Cases: cases}
			files[p.goldenPath(opts.GoldenRoot, info)].Bodies[info.element] = g
			out[info.element] = g
		}
		for path, g := range files {
			if len(g.Bodies) == 0 {
				continue
			}
			if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
				panic(err)
			}
			if err := os.WriteFile(path, g.Marshal(), 0o644); err != nil {
				panic(err)
			}
		}
	}
	return out
}

// runJava records the bodies on the pinned Temurin: element -> cases, and element -> why a body has none (it blocks,
// it crashed the JVM, or the driver could not call it).
func (p *Porter) runJava(bodies []*oracleInfo, scratch string, log func(string)) (map[string][]body.Case,
	map[string]string) {
	var calls []body.OracleBody
	opens := map[string]bool{}
	for _, info := range bodies {
		call := body.OracleBody{Element: info.element, Type: info.typeID, Name: info.name, Static: info.static,
			Params: info.params, Returns: info.returns,
			Inputs: append(body.Inputs(info.element, info.params, info.literals), info.extra...)}
		switch {
		case info.ctor:
			call.Name, call.Ctor, call.Observers = "<init>", info.params, info.observerNames()
			if call.Ctor == nil {
				call.Ctor = []body.JType{}
			}
		case info.maker != nil:
			call.Ctor = info.maker.params
			if call.Ctor == nil {
				call.Ctor = []body.JType{}
			}
			call.Inputs = append(body.Inputs(info.element, append(append([]body.JType{}, info.maker.params...),
				info.params...), info.literals), info.extra...)
		}
		calls = append(calls, call)
		if entry, ok := p.U.Types[info.typeID]; ok && entry.T.Module != nil && entry.T.Package != nil {
			opens[*entry.T.Module+"/"+*entry.T.Package] = true
		} else if entry, ok := p.U.Types[headPart(info.typeID)]; ok && entry.T.Module != nil && entry.T.Package != nil {
			opens[*entry.T.Module+"/"+*entry.T.Package] = true
		}
	}
	keys := make([]string, 0, len(opens))
	for k := range opens {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	out, why := map[string][]body.Case{}, map[string]string{}
	// A call that crashes the JVM ends the run: the bodies before it keep their cases, it gets no oracle, and the
	// rest run again without it.
	for attempt := 0; len(calls) > 0 && attempt < 8; attempt++ {
		stdout, stderr, err := p.javaOnce(calls, keys, filepath.Join(scratch, fmt.Sprintf("oracle-java-%d", attempt)))
		done := parseJava(calls, stdout, out, why, log)
		if err == nil {
			for _, c := range calls {
				if !done[c.Element] && why[c.Element] == "" {
					why[c.Element] = "Temurin did not run the body"
				}
			}
			break
		}
		crashed := -1
		for i, c := range calls {
			if !done[c.Element] && why[c.Element] == "" {
				crashed = i
				break
			}
		}
		if crashed < 0 {
			log(fmt.Sprintf("oracle: Temurin failed: %v: %s", err, head(stderr, 1500)))
			break
		}
		why[calls[crashed].Element] = "the JVM exited while running it (" + strings.TrimSpace(head(stderr, 160)) + ")"
		calls = calls[crashed+1:]
	}
	for _, c := range calls {
		if _, ok := out[c.Element]; !ok && why[c.Element] == "" {
			why[c.Element] = "Temurin did not run the body"
		}
	}
	return out, why
}

// javaOnce runs the driver over calls once.
func (p *Porter) javaOnce(calls []body.OracleBody, opens []string, dir string) (*bytes.Buffer, string, error) {
	java := filepath.Join(p.U.Cache, OracleJava, "bin", "java")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		panic(err)
	}
	source := filepath.Join(dir, "Driver.java")
	if err := os.WriteFile(source, []byte(body.JavaDriver(calls)), 0o644); err != nil {
		panic(err)
	}
	args := []string{"-Xshare:auto", "-XX:TieredStopAtLevel=1"}
	for _, k := range opens {
		args = append(args, "--add-opens", k+"=ALL-UNNAMED")
	}
	args = append(args, source)
	cmd := exec.Command(java, args...)
	cmd.Dir = dir
	var stdout, stderr bytes.Buffer
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	err := cmd.Run()
	return &stdout, stderr.String(), err
}

// parseJava reads the driver's lines into out (complete bodies only) and why; it returns the bodies whose run
// finished, with or without cases.
func parseJava(calls []body.OracleBody, stdout *bytes.Buffer, out map[string][]body.Case, why map[string]string,
	log func(string)) map[string]bool {
	cases := map[string][]body.Case{}
	bad := map[string]bool{}
	seen := map[string]int{}
	scanner := bufio.NewScanner(stdout)
	scanner.Buffer(make([]byte, 1<<20), 1<<24)
	for scanner.Scan() {
		parts := strings.SplitN(scanner.Text(), "\t", 4)
		if len(parts) != 4 {
			continue
		}
		bi, _ := strconv.Atoi(parts[0])
		ci, _ := strconv.Atoi(parts[1])
		if bi < 0 || bi >= len(calls) || ci >= len(calls[bi].Inputs) {
			continue
		}
		el := calls[bi].Element
		seen[el]++
		if ci < 0 {
			log("oracle: Temurin cannot call " + el + ": " + parts[3])
			why[el] = "Temurin cannot call it: " + head(parts[3], 160)
			bad[el] = true
			continue
		}
		if parts[2] == "T" {
			if why[el] == "" {
				why[el] = fmt.Sprintf("a call does not return within %d ms on Temurin (it blocks)",
					body.CallTimeoutMillis)
			}
			bad[el] = true
			continue
		}
		in := calls[bi].Inputs[ci]
		if calls[bi].Name != "<init>" && calls[bi].Ctor != nil {
			n := len(calls[bi].Ctor)
			c := body.Case{Ctor: in[:n], Args: in[n:]}
			switch parts[2] {
			case "R":
				v := parts[3]
				c.Result = &v
			case "E":
				c.Throws = parts[3]
			default:
				bad[el] = true
				continue
			}
			cases[el] = append(cases[el], c)
			continue
		}
		c := body.Case{Args: in}
		switch parts[2] {
		case "R":
			v := parts[3]
			if v == "ref" {
				bad[el] = true
				continue
			}
			if obs, ok := strings.CutPrefix(v, "obs:"); ok {
				c.Observed = []body.Value{}
				if obs != "" {
					c.Observed = strings.Split(obs, "|")
				}
				for _, o := range c.Observed {
					if o == "ref" {
						bad[el] = true
					}
				}
				break
			}
			c.Result = &v
		case "E":
			c.Throws = parts[3]
		default:
			bad[el] = true
			continue
		}
		cases[el] = append(cases[el], c)
	}
	done := map[string]bool{}
	for _, c := range calls {
		n := seen[c.Element]
		if n >= len(c.Inputs) || bad[c.Element] && why[c.Element] != "" {
			done[c.Element] = true
		}
		if !bad[c.Element] && len(cases[c.Element]) == len(c.Inputs) {
			out[c.Element] = cases[c.Element]
		} else if done[c.Element] && why[c.Element] == "" {
			why[c.Element] = "Temurin gave a result the oracle can't compare"
		}
	}
	return done
}

func head(s string, n int) string {
	if len(s) <= n {
		return s
	}
	return s[:n]
}

func tail(s string, n int) string {
	if len(s) <= n {
		return s
	}
	return s[len(s)-n:]
}

// runReplays builds a runner that executes the module's `port:oracle` unittests (and no other test) and returns
// element -> "" for a pass or the failure.
func (p *Porter) runReplays(result *EmitResult, scratch, module, compiler string, elements []string) map[string]string {
	out := map[string]string{}
	fail := func(why string) map[string]string {
		for _, el := range elements {
			out[el] = why
		}
		return out
	}
	var item *Item
	for _, t := range result.Order {
		if result.Items[t].Module == module {
			item = result.Items[t]
			break
		}
	}
	if item == nil {
		return fail("module not emitted")
	}
	dir := filepath.Join(scratch, "oracle-d", strings.ReplaceAll(module, ".", "_")+"-"+compiler)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		panic(err)
	}
	runner := `module flint_port_oracle_runner;

import core.runtime : Runtime, UnitTestResult;
static import target = ` + module + `;

shared static this()
{
    Runtime.extendedModuleUnitTester = () => UnitTestResult(0, 0, true, false);
}

void main() @system
{
    import core.stdc.stdio : printf;

    static foreach (test; __traits(getUnitTests, target))
    {{
        static foreach (uda; __traits(getAttributes, test))
        {
            static if (is(typeof(uda) == string) && uda.length > 12 && uda[0 .. 12] == "port:oracle ")
            {
                try
                {
                    test();
                    printf("PASS\t%.*s\n", cast(int) uda.length - 12, uda.ptr + 12);
                }
                catch (Throwable e)
                {
                    printf("FAIL\t%.*s\t%.*s(%d): %.*s\n", cast(int) uda.length - 12, uda.ptr + 12,
                        cast(int) e.file.length, e.file.ptr, cast(int) e.line, cast(int) e.msg.length, e.msg.ptr);
                }
            }
        }
    }}
}
`
	source := filepath.Join(dir, "runner.d")
	if err := os.WriteFile(source, []byte(runner), 0o644); err != nil {
		panic(err)
	}
	// Unrelated modules the import closure compiles may declare natives the runner never calls (an emitted
	// `native` member is a bare prototype): the link ignores unresolved symbols, and a replay that reaches one
	// crashes and fails.
	args := []string{"-unittest", "-i", "-preview=dip1000", "-L--unresolved-symbols=ignore-all", "-I" + result.Overlay}
	for _, r := range p.Repo.ImportPaths(item.Package) {
		args = append(args, "-I"+r)
	}
	args = append(args, "-of="+filepath.Join(dir, "runner"), source)
	cmd := exec.Command(compiler, args...)
	cmd.Dir, cmd.Env = dir, CompilerEnv()
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	if err := cmd.Run(); err != nil {
		return fail("the runner does not build: " + FirstError(stderr.String()))
	}
	run := exec.Command(filepath.Join(dir, "runner"))
	var stdout bytes.Buffer
	run.Stdout, run.Stderr = &stdout, &stderr
	if err := run.Run(); err != nil {
		return fail("the runner failed: " + tail(stderr.String(), 300))
	}
	for _, line := range strings.Split(stdout.String(), "\n") {
		parts := strings.SplitN(line, "\t", 3)
		switch {
		case len(parts) >= 2 && parts[0] == "PASS":
			out[parts[1]] = ""
		case len(parts) == 3 && parts[0] == "FAIL":
			out[parts[1]] = parts[2]
		}
	}
	return out
}

// invalidate drops the replays that construct their receiver with a refused constructor body: they record again
// with another constructor.
func (b *BodyTranslator) invalidate(ctor string) {
	b.mu.Lock()
	defer b.mu.Unlock()
	for el, info := range b.info {
		if info.maker != nil && info.maker.element == ctor {
			delete(b.replay, el)
			delete(b.passed, el)
		}
	}
}

// fail refuses a translated body (true: the emit derives again) or reports a hand-written one (false: the lane's
// body stays, and the emit fails at the end).
func (b *BodyTranslator) fail(element, reason string) bool {
	b.mu.Lock()
	hand := b.hand[element] != nil
	if hand {
		b.handDone[element] = true
		b.HandReport[element] = reason
		delete(b.replay, element)
	}
	b.mu.Unlock()
	if hand {
		return false
	}
	if why, ok := strings.CutPrefix(reason, "no oracle: "); ok {
		// a body the oracle can't sample or compare lands without a replay, like a hand body without one; the
		// report lists it, and its unittests are the lane's (README, "The JDK lane procedure")
		b.mu.Lock()
		b.NoOracle[element] = why
		delete(b.replay, element)
		b.mu.Unlock()
		return false
	}
	b.Refuse(element, reason)
	return true
}

// HandFailures are the hand-written bodies whose oracle failed (not those without one).
func (b *BodyTranslator) HandFailures() []string {
	b.mu.Lock()
	defer b.mu.Unlock()
	var out []string
	for el, r := range b.HandReport {
		if strings.HasPrefix(r, "oracle:") {
			out = append(out, el)
		}
	}
	sort.Strings(out)
	return out
}

func (b *BodyTranslator) handDoneOf(element string) bool {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.handDone[element] && b.HandReport[element] != "verified" && b.replay[element] == nil
}
