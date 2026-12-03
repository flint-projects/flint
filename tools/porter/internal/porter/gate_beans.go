// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"path/filepath"
	"sort"
	"strings"

	"flint/tools/porter/internal/py"

	"flint/tools/porter/internal/tables"
)

// The pure-bean whole-type shape (tools/port-spring/bean_types.py): classes made of fields, trivial accessors and
// mechanical constructors, derived whole, spliced over the hand class and compared on DMD and LDC, with the owning
// package's tests.

// BeanShape is the shape name of a pure-bean class.
const BeanShape = "bean-class"

// BeanItem is one pure-bean hand-ported class.
type BeanItem struct {
	Type      string
	Job       GateJob
	Class     *TypeDecl
	Scope     *Scope
	Accessors []*AccessorEntry // Row may be nil
}

// BeanCorpus is bean_types.corpus over the gate's jobs.
func (g *Gate) BeanCorpus(jobs []GateJob) ([]*BeanItem, *py.Counter) {
	items, read, skipped := g.readAll(jobs, "class")
	var out []*BeanItem
	for i, item := range items {
		job := read[i]
		found := AccessorsOf(item.Class)
		trivial := map[*Callable]bool{}
		for _, a := range found {
			trivial[a.Method] = true
		}
		pure := len(found) > 0
		for _, m := range item.Class.Methods {
			pure = pure && trivial[m]
		}
		if !pure {
			continue
		}
		b := &BeanItem{Type: job.Type, Job: job, Class: item.Class, Scope: item.Scope}
		for _, a := range found {
			element := job.Type + "#" + Signature(a.Method)
			b.Accessors = append(b.Accessors, &AccessorEntry{
				AccessorItem: AccessorItem{Accessor: a, TypeID: job.Type, Scope: item.Scope, Class: item.Class},
				Element:      element, Job: job, Row: g.U.Row(job.Project, job.Tag, element)})
		}
		out = append(out, b)
	}
	return out, skipped
}

// BeanDerived is bean_types.derive's result: the class text, its D name and its rows in insertion order.
type BeanDerived struct {
	Text, Name string
	Rows       map[string]RowStatus
	RowKeys    []string
	// Inputs are the base facts the derivation used, for the determinism check.
	Overloads [][]string
	Members   map[string]bool
}

func (d *BeanDerived) setRow(element string, row RowStatus) {
	if _, ok := d.Rows[element]; !ok {
		d.RowKeys = append(d.RowKeys, element)
	}
	d.Rows[element] = row
}

// beanFields is bean_types.derive_fields.
func beanFields(decl *TypeDecl, scope *Scope, names map[string]string) ([]string, error) {
	var lines []string
	for _, f := range decl.Fields {
		if has(f.Modifiers, "static") {
			if has(f.Modifiers, "private") && len(f.Declarators) == 1 && f.Declarators[0].Name == "serialVersionUID" {
				continue
			}
			return nil, Unsupportedf("a static field")
		}
		if !has(f.Modifiers, "private") {
			return nil, Unsupportedf("a non-private instance field (R24)")
		}
		_, typeNullable := StripAnnotations(str(f.Type))
		nullable := annotated(f.Annotations, "Nullable") || typeNullable
		for _, d := range f.Declarators {
			dtype, err := DType(str(f.Type)+str(d.Dimensions), nullable, scope, Rules{}, false, false)
			if err != nil {
				return nil, err
			}
			value := ""
			if str(d.Value) != "" {
				v, err := LiteralText(*d.Value, "a field initializer")
				if err != nil {
					return nil, err
				}
				value = " = " + v
			}
			lines = append(lines, "private "+dtype+" "+names[d.Name]+value+";")
		}
	}
	return lines, nil
}

// DeriveBean is bean_types.derive: one pure-bean class. baseOverloads (nil is None) are the D base's constructor
// parameter lists; baseMembers its member names.
func DeriveBean(item *BeanItem, u *Universe, baseOverloads [][]string, baseMembers map[string]bool) (*BeanDerived, error) {
	decl, scope, typeID := item.Class, item.Scope, item.Type
	inputOverloads := baseOverloads
	plan, ok := u.Plans[typeID]
	if !ok || plan == nil {
		return nil, Unsupportedf("the type has no port plan entry")
	}
	if k := plan.kind(); plan.Kind == nil || (k != "class" && k != "final class" && k != "abstract class") {
		return nil, Unsupportedf("plan kind %s", plan.KindText())
	}
	if str(decl.TypeParameters) != "" {
		return nil, Unsupportedf("a generic class")
	}
	if len(decl.Types) > 0 {
		return nil, Unsupportedf("a nested type")
	}
	if len(decl.Initializers) > 0 {
		return nil, Unsupportedf("an initializer block")
	}
	for _, a := range decl.Annotations {
		if a.Name != "SuppressWarnings" {
			return nil, Unsupportedf("class annotation @%s", a.Name)
		}
	}
	var bases []string
	if str(decl.Superclass) != "" {
		b, err := BaseName(*decl.Superclass, scope)
		if err != nil {
			return nil, err
		}
		bases = append(bases, b)
	}
	for _, i := range JavaInterfaces(decl, scope) {
		b, err := BaseName(i, scope)
		if err != nil {
			return nil, err
		}
		bases = append(bases, b)
	}
	throwable := Throwable(u, typeID)
	if throwable && baseOverloads == nil {
		if tables.Druntime(ParentOf(u, typeID)) == "" {
			return nil, Unsupportedf("a Throwable subclass whose D base constructors are unknown")
		}
		baseOverloads = [][]string{{"string msg", "string file = __FILE__", "ulong line = cast(ulong)__LINE__",
			"Throwable nextInChain = null"}} // druntime's Exception and Throwable
	}
	if throwable {
		any := false
		for _, p := range baseOverloads {
			any = any || FileLineAt(p) >= 0
		}
		if !any {
			baseOverloads = nil
		}
	} else {
		baseOverloads = nil // not a Throwable: plain forwarding
	}
	names := FieldNames(decl)
	body, err := beanFields(decl, scope, names)
	if err != nil {
		return nil, err
	}
	d := &BeanDerived{Rows: map[string]RowStatus{}}
	d.setRow(typeID, RowStatus{"ported", []string{}})
	for _, ctor := range decl.Constructors {
		text, status, rules, sig, err := DeriveConstructor(ctor, decl, scope, names, baseOverloads)
		if err != nil {
			return nil, err
		}
		if attrs, ok := plan.Methods[ctorSignature(ctor)]; ok {
			text = withCtorAttributes(text, attrs) // the port plan's attributes, as skeleton mode reads them
		}
		body = append(body, text)
		d.setRow(typeID+"#"+sig, RowStatus{status, rules})
	}
	byLine := append([]*AccessorEntry(nil), item.Accessors...)
	sort.SliceStable(byLine, func(i, j int) bool { return byLine[i].Method.Line < byLine[j].Method.Line })
	for _, member := range byLine {
		ai := member.AccessorItem
		ai.BaseMembers = baseMembers
		a, err := DeriveAccessor(&ai, u, nil)
		if err != nil {
			return nil, err
		}
		body = append(body, a.Text)
		d.setRow(member.Element, RowStatus{a.Status, a.Rules})
	}
	var modifiers []string
	for _, m := range []string{"abstract", "final"} {
		if has(decl.Modifiers, m) {
			modifiers = append(modifiers, m)
		}
	}
	if *plan.Kind == "final class" && !has(modifiers, "final") {
		modifiers = append(modifiers, "final")
	}
	d.Name = DName(decl.Name)
	head := strings.Join(append(modifiers, "class", d.Name), " ")
	if len(bases) > 0 {
		head += " : " + strings.Join(bases, ", ")
	}
	cut := len(body) - len(d.RowKeys) + 1
	fields, members := body[:cut], body[cut:]
	var blocks []string
	if len(fields) > 0 {
		blocks = append(blocks, strings.Join(fields, "\n"))
	}
	blocks = append(blocks, members...)
	for i, b := range blocks {
		blocks[i] = Indented("    "+b, "    ")
	}
	d.Text = head + "\n{\n" + strings.Join(blocks, "\n\n") + "\n}"
	d.Overloads, d.Members = inputOverloads, baseMembers
	return d, nil
}

// APILines is bean_types.api_lines: the description's lines less private members.
func APILines(description string) []string {
	var out []string
	for _, line := range py.SplitLines(description, false) {
		if f := py.Fields(line); len(f) < 2 || f[1] != "private" {
			out = append(out, line)
		}
	}
	return out
}

// beanBaseFacts is the D base facts bean_types.compare reads for a package: constructor overloads and member
// names of each class's mapped D base.
func (g *Gate) beanBaseFacts(group []*BeanItem, roots []string) (map[string][][]string, map[string]map[string]bool) {
	bases := map[string]string{}
	for _, item := range group {
		if parent := ParentOf(g.U, item.Type); parent != "" {
			if row := g.U.Rows[parent]; row != nil {
				bases[item.Type] = row.DName()
			}
		}
	}
	described := map[string]string{}
	describe := func(symbols []string) {
		found := make([]map[string]string, len(symbols))
		parallel(len(symbols), func(i int) {
			found[i], _ = g.P.Describer.Describe(Compilers[0], "", "", roots, symbols[i:i+1])
		})
		for _, f := range found {
			for k, v := range f {
				described[k] = v
			}
		}
	}
	set := map[string]bool{}
	for _, s := range bases {
		set[s] = true
	}
	describe(sortedKeys(set))
	ancestors := map[string]bool{}
	for _, text := range described {
		for _, line := range py.SplitLines(text, false) {
			if f := py.Fields(line); len(f) == 3 && f[1] == "base" && !strings.HasPrefix(f[2], "object.") {
				if _, ok := described[f[2]]; !ok {
					ancestors[f[2]] = true
				}
			}
		}
	}
	describe(sortedKeys(ancestors))
	overloads, members := map[string][][]string{}, map[string]map[string]bool{}
	for typeID, symbol := range bases {
		text, ok := described[symbol]
		if !ok {
			continue
		}
		overloads[typeID] = ConstructorParameters(text, lastPart(symbol))
		chain := []string{symbol}
		for _, line := range py.SplitLines(text, false) {
			if f := py.Fields(line); len(f) == 3 && f[1] == "base" {
				chain = append(chain, f[2])
			}
		}
		members[typeID] = map[string]bool{}
		for _, s := range chain {
			if t, ok := described[s]; ok {
				for _, n := range memberNames(t) {
					members[typeID][n] = true
				}
			}
		}
	}
	return overloads, members
}

// CompareBeans is bean_types.compare: {type id: result} for every pure-bean class.
func (g *Gate) CompareBeans(jobs []GateJob, scratch string) ([]*BeanItem, *Results, map[string]*BeanDerived, *py.Counter) {
	items, skipped := g.BeanCorpus(jobs)
	results := NewResults()
	derived := map[string]*BeanDerived{}
	index := g.P.Index()
	byPackage := map[string][]*BeanItem{}
	for _, item := range items {
		var owners []string
		for _, place := range index[item.Job.Module] {
			owners = append(owners, g.Repo.PackageOf(place.Path))
		}
		if len(owners) == 0 || owners[0] == "" {
			results.Set(item.Type, &Result{Result: "rejected", Reason: "no package declares " + item.Job.Module})
			continue
		}
		byPackage[owners[0]] = append(byPackage[owners[0]], item)
	}
	pkgs := make([]string, 0, len(byPackage))
	for p := range byPackage {
		pkgs = append(pkgs, p)
	}
	sort.Strings(pkgs)
	spliced := make([][]beanSplice, len(pkgs))
	derivedEach := make([]map[string]*BeanDerived, len(pkgs))
	parallel(len(pkgs), func(i int) {
		derivedEach[i] = map[string]*BeanDerived{}
		spliced[i] = g.compareBeanPackage(pkgs[i], byPackage[pkgs[i]], derivedEach[i], results, index,
			filepath.Join(scratch, "overlay", pkgs[i]))
	})
	for _, m := range derivedEach {
		for k, v := range m {
			derived[k] = v
		}
	}
	for _, item := range items {
		d, ok := derived[item.Type]
		if !ok {
			continue
		}
		elements := append([]string(nil), d.RowKeys...)
		sort.Strings(elements)
		for _, element := range elements {
			rs := d.Rows[element]
			row := g.U.Row(item.Job.Project, item.Job.Tag, element)
			if row == nil {
				results.Diverge(item.Type, "mapping", element+": no exact hand row")
			} else if row.Status != rs.Status || !sameStrings(row.Rules, rs.Rules) {
				results.Diverge(item.Type, "mapping", fmt.Sprintf("%s: hand %s %s, porter %s %s", element, row.Status,
					pyList(row.Rules), rs.Status, pyList(rs.Rules)))
			}
		}
	}
	if g.Tests {
		// The tests see only the classes whose API matched, so one divergent splice can't fail its neighbours'.
		var files []SplicedFile
		for _, s := range spliced {
			for _, f := range s {
				var clean []*BeanItem
				for _, i := range f.items {
					if !hasKind(results.Get(i.Type).Kind, "api") {
						clean = append(clean, i)
					}
				}
				if len(clean) == 0 {
					continue
				}
				text := g.Repo.Text(f.path)
				var keys []string
				for _, item := range clean {
					next, err := SpliceOne(text, lastPart(item.Job.Symbol), BeanWithImports(derived[item.Type].Text, text))
					if err != nil {
						panic(err)
					}
					text = next
					keys = append(keys, item.Type)
				}
				files = append(files, SplicedFile{f.path, text, keys})
			}
		}
		if len(files) > 0 {
			g.RunTests(files, results, filepath.Join(scratch, "tests"))
		}
	}
	return items, results, derived, skipped
}

type beanSplice struct {
	path  string
	items []*BeanItem
}

func (g *Gate) compareBeanPackage(pkg string, group []*BeanItem, derived map[string]*BeanDerived, results *Results,
	index Index, overlay string) []beanSplice {
	roots := g.Repo.ImportPaths(pkg)
	overloads, members := g.beanBaseFacts(group, roots)
	var live []*BeanItem
	for _, item := range group {
		var o [][]string
		if v, ok := overloads[item.Type]; ok {
			o = v
			if o == nil {
				o = [][]string{}
			}
		}
		d, err := DeriveBean(item, g.U, o, members[item.Type])
		if err != nil {
			if AsUnsupported(err) == nil {
				panic(err)
			}
			results.Set(item.Type, &Result{Result: "rejected", Reason: err.Error()})
			continue
		}
		derived[item.Type] = d
		results.Set(item.Type, &Result{Result: "reproduced", Shape: BeanShape})
		live = append(live, item)
	}
	set := map[string]bool{}
	for _, item := range live {
		set[item.Job.Symbol] = true
	}
	declaring := g.Locator.Locate(roots, sortedKeys(set))
	var fileOrder []Place
	files := map[Place][]*BeanItem{}
	for _, item := range live {
		var place *Place
		for _, p := range index[declaring[item.Job.Symbol]] {
			if has(roots, p.Root) {
				p := p
				place = &p
				break
			}
		}
		if place == nil {
			results.Diverge(item.Type, "api", "the hand type is not declared in the package's import paths")
			continue
		}
		if _, ok := files[*place]; !ok {
			fileOrder = append(fileOrder, *place)
		}
		files[*place] = append(files[*place], item)
	}
	var spliced []beanSplice
	var compared []*BeanItem
	for _, place := range fileOrder {
		text := g.Repo.Text(place.Path)
		var ok []*BeanItem
		for _, item := range files[place] {
			next, err := SpliceOne(text, lastPart(item.Job.Symbol), BeanWithImports(derived[item.Type].Text, text))
			if err != nil {
				results.Diverge(item.Type, "api", "cannot splice: "+err.Error())
				continue
			}
			text = next
			ok = append(ok, item)
		}
		rel, err := filepath.Rel(place.Root, place.Path)
		if err != nil {
			panic(err)
		}
		writeText(filepath.Join(overlay, rel), text)
		spliced = append(spliced, beanSplice{place.Path, ok})
		compared = append(compared, ok...)
	}
	set = map[string]bool{}
	for _, item := range compared {
		set[item.Job.Symbol] = true
	}
	if len(set) == 0 {
		return spliced
	}
	wanted := sortedKeys(set)
	key := uniqueKey(overlay)
	hand, handErrs := g.describeBoth("", "", roots, wanted)
	after, afterErrs := g.describeBoth(overlay, key, roots, wanted)
	for ci, compiler := range Compilers {
		if handErrs[ci] != nil {
			panic(fmt.Sprintf("ValueError: %s does not describe the hand classes of :%s: %v", compiler, pkg, handErrs[ci]))
		}
		generated := after[ci]
		if afterErrs[ci] != nil {
			generated = map[string]string{}
			for _, item := range compared {
				found, err := g.P.Describer.Describe(compiler, overlay, key, roots, []string{item.Job.Symbol})
				if err != nil {
					results.Diverge(item.Type, "api", fmt.Sprintf("%s: the spliced :%s does not compile: %s", compiler,
						pkg, FirstError(afterErrs[ci].Error())))
					continue
				}
				for k, v := range found {
					generated[k] = v
				}
			}
		}
		for _, item := range compared {
			text, ok := generated[item.Job.Symbol]
			if !ok {
				continue
			}
			before, now := APILines(hand[ci][item.Job.Symbol]), APILines(text)
			if !sameStrings(before, now) {
				results.Diverge(item.Type, "api", compiler+": "+FirstDifference(strings.Join(before, "\n"),
					strings.Join(now, "\n")))
			}
		}
	}
	return spliced
}

var beanRejectedRe = py.Re(`(base|plan kind|annotation @?)\s?\S+`)

// SummariseBeans is bean_types.summarise.
func SummariseBeans(items []*BeanItem, results *Results, skipped *py.Counter) *py.Dict {
	totals, kinds, rejected := py.NewCounter(), py.NewCounter(), py.NewCounter()
	for _, k := range results.Keys() {
		r := results.Get(k)
		totals.Add(r.Result, 1)
		if r.Result == "diverged" {
			for _, kind := range strings.Split(r.Kind, "+") {
				kinds.Add(kind, 1)
			}
		}
		if r.Result == "rejected" {
			rejected.Add(beanRejectedRe.ReplaceAllString(r.Reason, "${1} X"), 1)
		}
	}
	totals.Add("classes", len(items))
	accepted := totals.Get("reproduced") + totals.Get("diverged")
	rate, acceptedRate := 0.0, 0.0
	if len(items) > 0 {
		rate = roundTo(float64(totals.Get("reproduced"))/float64(len(items)), 4)
	}
	if accepted > 0 {
		acceptedRate = roundTo(float64(totals.Get("reproduced"))/float64(accepted), 4)
	}
	return py.NewDict().Set("totals", totals.Dict()).Set("rate", rate).Set("acceptedRate", acceptedRate).
		Set("divergenceKinds", kinds.Dict()).Set("rejected", rejected.MostCommon(-1)).Set("typesNotRead", skipped.Dict())
}
