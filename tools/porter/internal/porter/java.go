// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"encoding/json"
	"os/exec"
	"strings"
	"sync"

	"flint/tools/porter/internal/py"
)

// The declaration tree the C helper (`flint-port-spring --describe`) prints for one Java file, every type and
// expression as its source text. Absent or null values are nil pointers.

// Annotation is one Java annotation on a declaration.
type Annotation struct {
	Name      string  `json:"name"`
	Arguments *string `json:"arguments"`
}

// Param is one formal parameter.
type Param struct {
	Name        string       `json:"name"`
	Type        *string      `json:"type"`
	Variadic    bool         `json:"variadic"`
	Modifiers   []string     `json:"modifiers"`
	Annotations []Annotation `json:"annotations"`
}

// TypeText is the parameter's type text ("" for null).
func (p *Param) TypeText() string { return str(p.Type) }

// Declarator is one variable of a field declaration.
type Declarator struct {
	Name       string  `json:"name"`
	Dimensions *string `json:"dimensions"`
	Value      *string `json:"value"`
}

// Field is one field declaration.
type Field struct {
	Line        int          `json:"line"`
	Modifiers   []string     `json:"modifiers"`
	Annotations []Annotation `json:"annotations"`
	Type        *string      `json:"type"`
	Javadoc     *string      `json:"javadoc"`
	Declarators []Declarator `json:"declarators"`
}

// Callable is a method or constructor.
type Callable struct {
	Name           string       `json:"name"`
	Line           int          `json:"line"`
	Modifiers      []string     `json:"modifiers"`
	Annotations    []Annotation `json:"annotations"`
	Javadoc        *string      `json:"javadoc"`
	TypeParameters *string      `json:"typeParameters"`
	Type           *string      `json:"type"`
	Dimensions     *string      `json:"dimensions"`
	Parameters     []Param      `json:"parameters"`
	Throws         *string      `json:"throws"`
	Body           *string      `json:"body"`
}

// TypeDecl is a class, interface, enum, record or annotation declaration.
type TypeDecl struct {
	Kind           string       `json:"kind"`
	Name           string       `json:"name"`
	Line           int          `json:"line"`
	Modifiers      []string     `json:"modifiers"`
	Annotations    []Annotation `json:"annotations"`
	Javadoc        *string      `json:"javadoc"`
	TypeParameters *string      `json:"typeParameters"`
	Superclass     *string      `json:"superclass"`
	Interfaces     *string      `json:"interfaces"`
	Permits        *string      `json:"permits"`
	Parameters     []Param      `json:"parameters"`
	Fields         []*Field     `json:"fields"`
	Constructors   []*Callable  `json:"constructors"`
	Methods        []*Callable  `json:"methods"`
	Types          []*TypeDecl  `json:"types"`
	Initializers   []string     `json:"initializers"`
}

// Import is one import declaration.
type Import struct {
	Path     string `json:"path"`
	Static   bool   `json:"static"`
	Wildcard bool   `json:"wildcard"`
}

// Tree is the helper's whole output for one file.
type Tree struct {
	Package          string    `json:"package"`
	ReferenceImports []Import  `json:"referenceImports"`
	Type             *TypeDecl `json:"type"`
}

func str(p *string) string {
	if p == nil {
		return ""
	}
	return *p
}

func has(list []string, value string) bool {
	for _, v := range list {
		if v == value {
			return true
		}
	}
	return false
}

// Helper runs the C helper, once per file within a run: the parsed tree or the Unsupported reason.
type Helper struct {
	Path  string
	mu    sync.Mutex
	cache map[string]*helperResult
}

type helperResult struct {
	once sync.Once
	raw  []byte
	err  error
}

// NewHelper wraps the helper binary.
func NewHelper(path string) *Helper { return &Helper{Path: path, cache: map[string]*helperResult{}} }

func (h *Helper) entry(path string) *helperResult {
	h.mu.Lock()
	defer h.mu.Unlock()
	r := h.cache[path]
	if r == nil {
		r = &helperResult{}
		h.cache[path] = r
	}
	return r
}

func (h *Helper) run(path string) *helperResult {
	r := h.entry(path)
	r.once.Do(func() {
		cmd := exec.Command(h.Path, "--describe", path)
		var stdout, stderr bytes.Buffer
		cmd.Stdout, cmd.Stderr = &stdout, &stderr
		if err := cmd.Run(); err != nil {
			if _, ok := err.(*exec.ExitError); !ok {
				panic("cannot run the helper: " + err.Error())
			}
			lines := py.SplitLines(py.Strip(py.Universal(stderr.String())), false)
			last := "?"
			if len(lines) > 0 {
				last = lines[len(lines)-1]
			}
			last = strings.ReplaceAll(last, path, "<source>")
			r.err = Unsupportedf("the helper cannot read the source: %s", py.Head(last, 160))
			return
		}
		r.raw = stdout.Bytes()
	})
	return r
}

// Prefetch runs the helper over files concurrently, so later Describe calls find their result.
func (h *Helper) Prefetch(paths []string) {
	parallel(len(paths), func(i int) { h.run(paths[i]) })
}

// Describe is accessors.describe_java: a fresh tree per call (callers mutate nothing, but items keep pointers
// into it the way Python keeps the dicts json.loads made).
func (h *Helper) Describe(path string) (*Tree, error) {
	r := h.run(path)
	if r.err != nil {
		return nil, r.err
	}
	var tree Tree
	if err := json.Unmarshal(r.raw, &tree); err != nil {
		panic("the helper printed invalid JSON for " + path + ": " + err.Error())
	}
	return &tree, nil
}
