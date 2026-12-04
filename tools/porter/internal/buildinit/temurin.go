// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import (
	"bufio"
	"bytes"
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"
)

// TemurinJava is the pinned runtime tier 2 runs (the oracle's).
const TemurinJava = "temurin-jdk-21.0.13+9"

// Share is one object a build class's graph shares with another class's static (V16).
type Share struct {
	Field string // the build field whose graph holds the object
	Other string // the other class's static that reaches it
	Kind  string // root: the build field's value itself; interior: an object inside its graph
}

// TemurinRun is one JVM's snapshots.
type TemurinRun struct {
	Classes map[string]*ClassSnap
	Sharing []Share
	Note    string // the driver's diagnostics (X lines)
}

// Variant is one JVM configuration: the base run, the perturbation run, or an S8 order run.
type Variant struct {
	Name  string
	Order []string          // the build classes in trigger order
	Env   map[string]string // environment overrides
	Props map[string]string // -D system properties
	VM    []string          // extra VM options
}

var moduleOf = regexp.MustCompile(`/src/([^/]+)/`)

// opens are the --add-opens the driver needs: every package of the corpus, in its module.
func (x *Index) opens() []string {
	set := map[string]bool{}
	for _, u := range x.Corpus.Units {
		m := u.Module
		if m == "" {
			if g := moduleOf.FindStringSubmatch(u.Source); g != nil {
				m = g[1]
			}
		}
		if m == "" || u.Package == "" {
			continue
		}
		set[m+"/"+u.Package] = true
	}
	return sortedKeys(set)
}

// driverInput is the driver's input file.
func (r *Result) driverInput(order []string) string {
	var b strings.Builder
	for _, s := range r.Index.Sorted() {
		fmt.Fprintf(&b, "corpus\t%s\n", r.Index.Types[s].Binary())
	}
	for _, f := range r.Classifier.Policy.Forbidden.Types {
		fmt.Fprintf(&b, "forbid\t%s\n", f)
	}
	for _, f := range r.Classifier.Policy.Stateful.Types {
		fmt.Fprintf(&b, "forbid\t%s\n", f)
	}
	for _, s := range order {
		t := r.Index.Types[s]
		fmt.Fprintf(&b, "build\t%s\n", t.Binary())
		for _, m := range t.Node.Members {
			if m.K != "EnumConstant" && (m.K != "Field" || (!hasMod(m, "static") && !t.Interface())) {
				continue
			}
			if m.K == "Field" && r.Classifier.Policy.HandleField(m) {
				continue
			}
			if fp := r.Plan.Class(s).Field(m.Sym); fp != nil && fp.Form == FormMutable {
				continue
			}
			_, name, _ := SplitField(m.Sym)
			fmt.Fprintf(&b, "field\t%s\t%s\t%s\n", t.Binary(), name, m.Sym)
		}
	}
	return b.String()
}

// runTemurin runs the driver once under a variant.
func (r *Result) runTemurin(o Options, v Variant) (*TemurinRun, error) {
	dir := filepath.Join(o.Scratch, "temurin-"+v.Name)
	if err := os.RemoveAll(dir); err != nil {
		return nil, err
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return nil, err
	}
	src := filepath.Join(dir, "InitDriver.java")
	input := filepath.Join(dir, "input.txt")
	if err := os.WriteFile(src, []byte(driverSource), 0o644); err != nil {
		return nil, err
	}
	if err := os.WriteFile(input, []byte(r.driverInput(v.Order)), 0o644); err != nil {
		return nil, err
	}
	// the working directory differs between variants (user.dir is part of the perturbation)
	work := filepath.Join(dir, "cwd-"+v.Name)
	if err := os.MkdirAll(work, 0o755); err != nil {
		return nil, err
	}
	args := []string{"-XX:TieredStopAtLevel=1"}
	args = append(args, v.VM...)
	keys := make([]string, 0, len(v.Props))
	for k := range v.Props {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		args = append(args, "-D"+k+"="+v.Props[k])
	}
	// java.lang and java.util always: the driver reads the fields of their objects (boxes, collections)
	opens := r.Index.opens()
	for _, op := range []string{"java.base/java.lang", "java.base/java.util"} {
		if !contains(opens, op) {
			opens = append(opens, op)
		}
	}
	for _, op := range opens {
		args = append(args, "--add-opens", op+"=ALL-UNNAMED")
	}
	if o.ClassPath != "" {
		args = append(args, "-cp", o.ClassPath)
	}
	args = append(args, "--add-exports", "java.base/jdk.internal.misc=ALL-UNNAMED", src, input)
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, filepath.Join(o.Java, "bin", "java"), args...)
	cmd.Dir = work
	env := os.Environ()
	for k, val := range v.Env {
		env = append(env, k+"="+val)
	}
	cmd.Env = env
	var stdout, stderr bytes.Buffer
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	if err := cmd.Run(); err != nil {
		return nil, fmt.Errorf("Temurin (%s): %v: %s", v.Name, err, head(stderr.String(), 2000))
	}
	if err := os.WriteFile(filepath.Join(dir, "stdout.txt"), stdout.Bytes(), 0o644); err != nil {
		return nil, err
	}
	return parseDriver(stdout.Bytes())
}

func head(s string, n int) string {
	if len(s) > n {
		return s[:n]
	}
	return s
}

// parseDriver reads the driver's lines into class snapshots.
func parseDriver(data []byte) (*TemurinRun, error) {
	run := &TemurinRun{Classes: map[string]*ClassSnap{}}
	var cur *ClassSnap
	var obj *SnapObj
	sc := bufio.NewScanner(bytes.NewReader(data))
	sc.Buffer(make([]byte, 1<<20), 1<<28)
	line := 0
	for sc.Scan() {
		line++
		p := strings.Split(sc.Text(), "\t")
		bad := func() error { return fmt.Errorf("driver output line %d: %q", line, sc.Text()) }
		switch p[0] {
		case "C":
			if len(p) < 3 {
				return nil, bad()
			}
			cur = &ClassSnap{Class: p[1], Status: SnapOK}
			if p[2] == "error" {
				cur.Status = SnapError
				if len(p) > 3 {
					cur.Reason = "S9: the initializer throws " + p[3]
				}
			}
			run.Classes[cur.Class] = cur
			obj = nil
		case "F", "R":
			if cur == nil || len(p) < 3 {
				return nil, bad()
			}
			f := SnapField{Field: p[1]}
			if p[0] == "F" {
				f.Value = p[2]
			} else {
				f.Refused = p[2]
			}
			cur.Fields = append(cur.Fields, f)
			obj = nil
		case "O", "A":
			if cur == nil || len(p) < 3 {
				return nil, bad()
			}
			id, err := strconv.Atoi(p[1])
			if err != nil {
				return nil, bad()
			}
			obj = &SnapObj{ID: id}
			if p[0] == "O" {
				obj.Class = p[2]
			} else {
				obj.Array = p[2]
			}
			cur.Objects = append(cur.Objects, obj)
		case "f":
			if obj == nil || len(p) < 3 {
				return nil, bad()
			}
			obj.Fields = append(obj.Fields, [2]string{p[1], p[2]})
		case "v":
			if obj == nil || len(p) < 2 {
				return nil, bad()
			}
			obj.Values = append(obj.Values, p[1])
		case "E":
			if cur != nil {
				cur.countRefs()
			}
			cur, obj = nil, nil
		case "S":
			if len(p) < 4 {
				return nil, bad()
			}
			run.Sharing = append(run.Sharing, Share{Field: p[1], Other: p[2], Kind: p[3]})
		case "X":
			run.Note += strings.Join(p[1:], " ") + "\n"
		default:
			return nil, bad()
		}
	}
	return run, sc.Err()
}
