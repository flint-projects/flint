// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"

	"flint/tools/porter/internal/py"

	"flint/tools/porter/internal/tables"
)

// Closure probes for generated JDK leaves (docs/spring/phase2/jdk-port.md, "The link-closure gate"). Every public
// leaf of a flint:java* package needs a probe the link-closure step builds and audits; a generated leaf gets one
// that names its type at run time (`typeid(T)`), which links what using the type costs: its TypeInfo and, for a
// class, its vtable and every override. The probe's declared closure starts empty and is settled from the audit.

const (
	probeDirectory = "closure-probes"
	probeSourceDir = "closure/generated"
	controlDir     = "closure/generated/controls"
	probeName      = "type"
)

var (
	generatedTypeRe  = regexp.MustCompile(`(?m)^// port:generated \S+ \S+ (\S+) sha256:`)
	declaredModuleRe = regexp.MustCompile(`(?m)^\s*module\s+([\w.]+)\s*;`)
	declarationRe    = regexp.MustCompile(`(?m)^(?:(?:final|abstract)\s+)*(?:class|interface)\s+\w+(?:\([^)]*\))?\s*:\s*([^\n{]+)`)
	importLineRe     = regexp.MustCompile(`(?m)^import\s+([\w.]+)\s*:\s*([^;]+);`)
	violationRe      = regexp.MustCompile(`new violation: (link\|([^|]+)\|([^|]+)\|([^|]+)\|(?:O3|Oz)\|(undeclared leaf|undeclared module records) ([\w.]+))`)
)

// ProbeRecord is one closure-probes/<leaf>/<probe>.json.
type ProbeRecord struct {
	Source string   `json:"source"`
	Leaves []string `json:"leaves"`
	Data   []string `json:"data"`
}

// generatedProbe reports whether a probe record is the porter's own (its source under closure/generated).
func generatedProbe(path string) bool {
	text, err := os.ReadFile(path)
	if err != nil {
		return false
	}
	var record ProbeRecord
	return json.Unmarshal(text, &record) == nil && strings.HasPrefix(record.Source, probeSourceDir+"/")
}

// packageDir is the directory of a DUB sub-package, by its name.
func (r *Repo) packageDir(name string) (string, error) {
	for _, dir := range r.SubPackages() {
		sdl := filepath.Join(dir, "dub.sdl")
		if isFile(sdl) {
			if m := nameRe.FindStringSubmatch(r.Text(sdl)); m != nil && m[1] == name {
				return dir, nil
			}
		}
	}
	return "", fmt.Errorf("no DUB sub-package is named %s", name)
}

// generatedLeaves is {leaf module: D type name} for every generated JDK leaf of a package without a probe record.
func generatedLeaves(dir string) (map[string]string, map[string]string, error) {
	out, paths := map[string]string{}, map[string]string{}
	err := filepath.Walk(filepath.Join(dir, "source"), func(path string, info os.FileInfo, err error) error {
		if err != nil || info.IsDir() || !strings.HasSuffix(path, ".d") || filepath.Base(path) == "package.d" {
			return err
		}
		text, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		module := declaredModuleRe.FindSubmatch(text)
		types := generatedTypeRe.FindAllSubmatch(text, -1)
		if module == nil || len(types) != 1 {
			return nil // a hand module, or one holding several types: its lane writes the probe
		}
		leaf := string(module[1])
		if _, err := os.Stat(filepath.Join(dir, probeDirectory, leaf)); err == nil {
			return nil
		}
		id := string(types[0][1])
		out[leaf] = DName(id[strings.LastIndex(id, ".")+1:])
		paths[leaf] = path
		return nil
	})
	return out, paths, err
}

// porterLeaves answers whether a module is a leaf the porter wrote: its file holds exactly one generated region and
// is not a package module. A lane's hand probe may declare such leaves when the porter's types reach into it; the
// porter never adds a hand-written leaf to a lane's probe.
func (r *Repo) porterLeaves() func(string) bool {
	var once sync.Once
	var index Index
	var mu sync.Mutex
	cache := map[string]bool{}
	return func(module string) bool {
		once.Do(func() { index = r.ModuleIndex(r.ImportRoots()) })
		mu.Lock()
		defer mu.Unlock()
		if v, ok := cache[module]; ok {
			return v
		}
		v := false
		if places := index[module]; len(places) == 1 && filepath.Base(places[0].Path) != "package.d" {
			v = len(generatedTypeRe.FindAllString(r.Text(places[0].Path), -1)) == 1
		}
		cache[module] = v
		return v
	}
}

// settleHandProbe adds the porter-written leaves among a lane's probe's undeclared ones to its record; the lane's
// own leaves, data and source stay as they are.
func settleHandProbe(path string, undeclared []string, porterLeaf func(string) bool) (bool, error) {
	var record ProbeRecord
	text, err := os.ReadFile(path)
	if err != nil {
		return false, err
	}
	if err := json.Unmarshal(text, &record); err != nil {
		return false, fmt.Errorf("%s: %w", path, err)
	}
	have := map[string]bool{}
	for _, l := range record.Leaves {
		have[l] = true
	}
	grew := false
	for _, l := range undeclared {
		if !have[l] && porterLeaf(l) {
			record.Leaves, have[l], grew = append(record.Leaves, l), true, true
		}
	}
	if grew {
		return true, writeRecord(path, record)
	}
	return false, nil
}

// controlSource is the control program a leaf's budget is measured against: it names the leaf's D bases the way
// the probe names the leaf, so the budget counts only what the leaf adds (its own TypeInfo, vtable and module
// record), as hand ports measure a subclass against a control that already uses its base. "" when the leaf has no
// base to subtract.
func controlSource(leafText string) string {
	m := declarationRe.FindStringSubmatch(leafText)
	if m == nil {
		return ""
	}
	imports := map[string]string{}
	for _, im := range importLineRe.FindAllStringSubmatch(leafText, -1) {
		for _, name := range strings.Split(im[2], ",") {
			imports[strings.TrimSpace(name)] = im[1]
		}
	}
	var lines, uses []string
	for _, base := range strings.Split(m[1], ",") {
		base = strings.TrimSpace(base)
		if i := strings.IndexAny(base, "!("); i >= 0 {
			return "" // a templated base: no plain typeid to subtract
		}
		if base == "" {
			continue
		}
		if module, ok := imports[base]; ok {
			lines = append(lines, "import "+module+" : "+base+";\n")
		} else if !tables.DruntimeClass(base) {
			return "" // a base the leaf declares or reaches another way
		}
		uses = append(uses, "typeid("+base+").toString().length > 0")
	}
	if len(uses) == 0 {
		return ""
	}
	importBlock := ""
	if len(lines) > 0 {
		importBlock = strings.Join(lines, "") + "\n" // dfmt keeps one blank line, never two (only D bases: no imports)
	}
	return "// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0\n" +
		"// Generated by tools/porter (--probes): the control a leaf's budget is measured against (its bases).\n" +
		"module app;\n\n" + importBlock + "@safe:\n\n" +
		"int main(string[] args)\n{\n    return args.length > 0 && " + strings.Join(uses, " && ") + " ? 0 : 1;\n}\n"
}

var templateDeclRe = regexp.MustCompile(`(?m)^(?:(?:final|abstract)\s+)*(?:class|interface|struct)\s+(\w+)\(([^)]*)\)`)

// probeType is how a probe names a leaf's type: a template (R27) is instantiated with Object for each parameter,
// the way the emit's compile check instantiates it.
func probeType(leafText, name string) string {
	for _, m := range templateDeclRe.FindAllStringSubmatch(leafText, -1) {
		if m[1] != name {
			continue
		}
		params := strings.Split(m[2], ",")
		args := make([]string, len(params))
		for i := range params {
			args[i] = "Object"
		}
		if len(args) == 1 {
			return name + "!Object"
		}
		return name + "!(" + strings.Join(args, ", ") + ")"
	}
	return name
}

// ProbeSource is the probe program for one generated leaf.
func ProbeSource(leaf, name, typeName string) string {
	return "// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0\n" +
		"// Generated by tools/porter (--probes): links what naming `" + name + "` at run time costs.\n" +
		"module app;\n\nimport " + leaf + " : " + name + ";\n\n@safe:\n\n" +
		"int main(string[] args)\n{\n    return args.length > 0 && typeid(" + typeName + ").toString().length > 0 ? 0 : 1;\n}\n"
}

func writeRecord(path string, record ProbeRecord) error {
	sort.Strings(record.Leaves)
	if record.Leaves == nil {
		record.Leaves = []string{}
	}
	if record.Data == nil {
		record.Data = []string{}
	}
	text, err := json.MarshalIndent(record, "", "  ")
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	return os.WriteFile(path, append(text, '\n'), 0o644)
}

// WriteProbes writes a probe for every generated leaf of the packages that has none. It returns how many.
func (r *Repo) WriteProbes(packages []string, log io.Writer) (int, error) {
	total := 0
	for _, pkg := range packages {
		dir, err := r.packageDir(pkg)
		if err != nil {
			return total, err
		}
		leaves, leafPaths, err := generatedLeaves(dir)
		if err != nil {
			return total, err
		}
		names := make([]string, 0, len(leaves))
		for leaf := range leaves {
			names = append(names, leaf)
		}
		sort.Strings(names)
		for _, leaf := range names {
			source := filepath.Join(probeSourceDir, leaf+".d")
			if err := os.MkdirAll(filepath.Join(dir, probeSourceDir), 0o755); err != nil {
				return total, err
			}
			leafText, _ := os.ReadFile(leafPaths[leaf])
			if err := os.WriteFile(filepath.Join(dir, source), []byte(ProbeSource(leaf, leaves[leaf],
				probeType(string(leafText), leaves[leaf]))), 0o644); err != nil {
				return total, err
			}
			if err := writeRecord(filepath.Join(dir, probeDirectory, leaf, probeName+".json"),
				ProbeRecord{Source: source}); err != nil {
				return total, err
			}
			if text, err := os.ReadFile(leafPaths[leaf]); err == nil {
				if control := controlSource(string(text)); control != "" {
					if control, err = layoutControl(r.Root, control); err != nil {
						return total, err
					}
					if err := os.MkdirAll(filepath.Join(dir, controlDir), 0o755); err != nil {
						return total, err
					}
					if err := os.WriteFile(filepath.Join(dir, controlDir, leaf+".d"), []byte(control), 0o644); err != nil {
						return total, err
					}
				}
			}
			total++
		}
		fmt.Fprintf(log, "%s: %d probes written\n", pkg, len(names))
	}
	return total, nil
}

// SettleProbes reads a jdk_link_closure.py report and, for the porter's own probes only, adds each undeclared leaf
// to the probe's closure and `flint.java.lang` where module records are retained (decision 523bd5bd: such a probe
// may seed the baseline's module records). It returns the remaining module-record rows, one per line, for the
// baseline's labelled group, and how many records changed.
func (r *Repo) SettleProbes(pkg, report string) ([]string, int, error) {
	dir, err := r.packageDir(pkg)
	if err != nil {
		return nil, 0, err
	}
	file, err := os.Open(report)
	if err != nil {
		return nil, 0, err
	}
	defer file.Close()
	add := map[string]map[string]bool{}
	hand := map[string][]string{} // a lane's probe record -> its undeclared leaves
	porterLeaf := r.porterLeaves()
	records := map[string]bool{}
	rowModule := map[string][2]string{} // module-record row -> (probe leaf, retained module)
	var rows []string
	scanner := bufio.NewScanner(file)
	scanner.Buffer(make([]byte, 1<<20), 1<<24)
	for scanner.Scan() {
		m := violationRe.FindStringSubmatch(scanner.Text())
		if m == nil || m[2] != pkg {
			continue
		}
		leaf := m[3]
		if m[4] != probeName || !generatedProbe(filepath.Join(dir, probeDirectory, leaf, probeName+".json")) {
			if path := filepath.Join(dir, probeDirectory, leaf, m[4]+".json"); m[5] == "undeclared leaf" && isFile(path) {
				hand[path] = append(hand[path], m[6])
			}
			continue
		}
		if add[leaf] == nil {
			add[leaf] = map[string]bool{}
		}
		if m[5] == "undeclared leaf" {
			add[leaf][m[6]] = true
		} else {
			add[leaf]["flint.java.lang"] = true
			if !records[m[1]] {
				records[m[1]] = true
				rows = append(rows, m[1])
				rowModule[m[1]] = [2]string{leaf, m[6]}
			}
		}
	}
	if err := scanner.Err(); err != nil {
		return nil, 0, err
	}
	changed := 0
	declared := map[string]map[string]bool{} // probe leaf -> its leaves after settling
	for leaf, extra := range add {
		path := filepath.Join(dir, probeDirectory, leaf, probeName+".json")
		var record ProbeRecord
		text, err := os.ReadFile(path)
		if err != nil {
			return nil, 0, err
		}
		if err := json.Unmarshal(text, &record); err != nil {
			return nil, 0, fmt.Errorf("%s: %w", path, err)
		}
		if !strings.HasPrefix(record.Source, probeSourceDir+"/") {
			continue // a lane's probe: never rewritten
		}
		have := map[string]bool{}
		for _, l := range record.Leaves {
			have[l] = true
		}
		declared[leaf] = have
		grew := false
		for l := range extra {
			if !have[l] && l != leaf {
				record.Leaves = append(record.Leaves, l)
				have[l] = true
				grew = true
			}
		}
		if grew {
			changed++
			if err := writeRecord(path, record); err != nil {
				return nil, 0, err
			}
		}
	}
	paths := make([]string, 0, len(hand))
	for path := range hand {
		paths = append(paths, path)
	}
	sort.Strings(paths)
	for _, path := range paths {
		grew, err := settleHandProbe(path, hand[path], porterLeaf)
		if err != nil {
			return nil, 0, err
		}
		if grew {
			changed++
		}
	}
	// A module the probe now declares as a leaf retains its records lawfully: no baseline row for it.
	kept := rows[:0]
	for _, row := range rows {
		if lm := rowModule[row]; !declared[lm[0]][lm[1]] {
			kept = append(kept, row)
		}
	}
	rows = kept
	sort.Strings(rows)
	return rows, changed, nil
}

// layoutControl keeps a control within 120 columns: one naming several long bases passes them on its single
// return line, and dfmt lays it out as the quality check does, so the file is the formatter's fixed point. A control
// that fits is left as written.
func layoutControl(root, control string) (string, error) {
	if longestLine(control) <= hardLineLimit {
		return control, nil
	}
	return formatter.run(root, control)
}

// longestLine is the length of text's longest line, in the units WrapLongLines measures.
func longestLine(text string) int {
	longest := 0
	for _, line := range strings.Split(text, "\n") {
		if n := py.Len(line); n > longest {
			longest = n
		}
	}
	return longest
}
