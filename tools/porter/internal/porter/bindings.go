// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"encoding/json"
	"fmt"
	"os"
	"regexp"
	"strconv"
	"strings"
	"sync"

	"flint/tools/porter/internal/body"
)

// Engine bindings (docs/spring/phase2/jdk-engines.md): api/port-plan/engine-bindings.json maps a JDK-internal method
// that OpenJDK bodies call (`jdk.internal.misc.Unsafe#park(boolean,long)`) to a Flint engine function. The body
// translator resolves such a call like a mapped callee (B12), importing the bound D module, so a body that only
// lacked the binding translates and the oracle checks it like any other.
//
// Schema flint.engine-bindings/1: {"bindings": {"<internal Java method id>": {"d", "module", "args", "throws",
// "note"}}}.
//   - "module" is one D module of the tree; "d" is a function it declares, by its name or fully qualified
//     (`flint.os.file.closeFile`), or a member of a type it declares (`WeakHandle.refersTo`), or a literal the call
//     becomes (`true`, `null`).
//   - "args" is the D argument list: `$N` is the N-th Java argument, counted from 1, and `$0` is the Java receiver
//     (`this` for an unqualified call), with literals, `cast(T) item`, and names or calls of what the module declares
//     (`LocaleId.of($1)`). "" passes nothing. A receiver the template doesn't name is never evaluated: bindings fit
//     JDK-internal singletons such as Unsafe's U, static helpers, and per-object engines through $0
//     (`java.lang.Object#wait()` -> `monitorWait($0)`).
//   - "throws" lists what the engine function throws; a binding that throws makes the body not nothrow.
// A row whose module or function the tree lacks, or whose "args" is prose rather than a template, is refused with
// that reason, so a body never calls a function that doesn't exist.

// Binding is one engine binding row.
type Binding struct {
	D      string            `json:"d"`
	Module string            `json:"module"`
	Args   string            `json:"args"`
	Throws map[string]string `json:"throws"`
	Note   string            `json:"note"`
}

// LoadBindings reads the binding table; a missing file is an empty table.
func LoadBindings(path string) map[string]*Binding {
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil
	}
	var file struct {
		Schema   string              `json:"schema"`
		Bindings map[string]*Binding `json:"bindings"`
	}
	if err := json.Unmarshal(raw, &file); err != nil {
		panic(fmt.Sprintf("%s: %v", path, err))
	}
	if file.Schema != "flint.engine-bindings/1" {
		panic(fmt.Sprintf("%s: schema %q, want flint.engine-bindings/1", path, file.Schema))
	}
	return file.Bindings
}

var (
	bindingModuleRe      = regexp.MustCompile(`^[a-z_][a-z0-9_]*(\.[a-z_][a-z0-9_]*)*$`)
	bindingLiteral       = regexp.MustCompile(`^(true|false|null|-?[0-9][0-9_]*[lL]?|"(?:[^"\\]|\\.)*")$`)
	bindingName          = regexp.MustCompile(`^[A-Za-z_]\w*(\.[A-Za-z_]\w*)*$`)
	bindingPlaceholderRe = regexp.MustCompile(`^\$([0-9]+)$`)
	castRe               = regexp.MustCompile(`^cast\(\s*([A-Za-z_][\w.]*)\s*\)\s*(.+)$`)
	placeholderAnyRe     = regexp.MustCompile(`\$([0-9]+)`)
)

// resolvedBinding is a binding checked against the tree: its call template and what it imports.
type resolvedBinding struct {
	template string
	imports  [][2]string // (name, symbol)
	returns  body.JType
}

// declaredName finds a declaration of name in a D module's text and returns its result type ("" when none).
func declaredName(source, name string) (string, bool) {
	re := goRe(`(?m)(?:^|[;{])\s*(?:(?:public|private|package(?:\([\w.]*\))?|static|final|override|abstract|extern\(\w+\)|` +
		`@\w+|pure|nothrow|ref|auto|immutable|const|shared)\s+)*([\w!().\[\]*]+)\s+` + regexp.QuoteMeta(name) +
		`\s*(?:\([^)]*\)\s*)?\(`)
	for _, m := range re.FindAllStringSubmatch(source, -1) {
		switch m[1] {
		case "return", "if", "while", "else", "assert", "new", "case":
			continue
		}
		return m[1], true
	}
	if goRe(`(?m)^\s*(?:(?:public|private|package|static|final|abstract)\s+)*(?:struct|class|interface|enum|union)\s+`+
		regexp.QuoteMeta(name)+`\b`).MatchString(source) ||
		goRe(`(?m)\benum\s+(?:\w+\s+)?`+regexp.QuoteMeta(name)+`\s*=`).MatchString(source) {
		return "", true
	}
	return "", false
}

// javaOfD is the Java type a D result type stands for, for the translator's typing (Unknown when it has none).
func javaOfD(d string) body.JType {
	switch d {
	case "void":
		return body.TVoid
	case "bool":
		return body.TBoolean
	case "byte", "short", "int", "long", "float", "double":
		return body.JType{Kind: body.Prim, Name: d}
	case "wchar":
		return body.TChar
	case "string":
		return body.TString
	}
	return body.JType{Kind: body.Ref, Name: body.Unknown}
}

// resolveBinding checks a row against the tree (source gives a module's D text, "" when the tree has none) and
// builds its call template. javaType spells a Java type name of a cast in D (with its import).
func resolveBinding(key string, b *Binding, source func(string) string, javaType func(string) (string, error)) (
	*resolvedBinding, error) {
	if !bindingModuleRe.MatchString(b.Module) {
		return nil, fmt.Errorf("engine binding %s: module %q is not one D module", key, b.Module)
	}
	text := source(b.Module)
	if text == "" {
		return nil, fmt.Errorf("engine binding %s: module %s is not in the tree", key, b.Module)
	}
	r := &resolvedBinding{}
	declared := func(name string) (string, error) {
		head, _, _ := strings.Cut(name, ".")
		ret, ok := declaredName(text, head)
		if !ok {
			return "", fmt.Errorf("engine binding %s: %s declares no %s", key, b.Module, head)
		}
		if head != name {
			_, member, _ := strings.Cut(name, ".")
			last := member[strings.LastIndex(member, ".")+1:]
			if ret, ok = declaredName(text, last); !ok {
				return "", fmt.Errorf("engine binding %s: %s declares no %s", key, b.Module, name)
			}
		}
		r.imports = append(r.imports, [2]string{head, b.Module + "." + head})
		return ret, nil
	}
	d := strings.TrimSpace(b.D)
	if bindingLiteral.MatchString(d) {
		if strings.TrimSpace(b.Args) != "" {
			return nil, fmt.Errorf("engine binding %s: a literal %s takes no arguments", key, d)
		}
		r.template = d
		switch {
		case d == "true" || d == "false":
			r.returns = body.TBoolean
		case d == "null":
			r.returns = body.TNull
		case strings.HasPrefix(d, `"`):
			r.returns = body.TString
		case strings.HasSuffix(strings.ToLower(d), "l"):
			r.returns = body.TLong
		default:
			r.returns = body.TInt
		}
		return r, nil
	}
	d = strings.TrimPrefix(d, b.Module+".")
	if !bindingName.MatchString(d) {
		return nil, fmt.Errorf("engine binding %s: d %q is not a D function name", key, b.D)
	}
	ret, err := declared(d)
	if err != nil {
		return nil, err
	}
	r.returns = javaOfD(ret)
	var items []string
	if args := strings.TrimSpace(b.Args); args != "" {
		for _, item := range DParameters(args) {
			out, err := r.argument(key, item, declared, javaType)
			if err != nil {
				return nil, err
			}
			items = append(items, out)
		}
	}
	r.template = d + "(" + strings.Join(items, ", ") + ")"
	return r, nil
}

// argument checks one item of a binding's argument template.
func (r *resolvedBinding) argument(key, item string, declared func(string) (string, error),
	javaType func(string) (string, error)) (string, error) {
	item = strings.TrimSpace(item)
	switch {
	case bindingPlaceholderRe.MatchString(item), bindingLiteral.MatchString(item):
		return item, nil
	case castRe.MatchString(item):
		m := castRe.FindStringSubmatch(item)
		inner, err := r.argument(key, m[2], declared, javaType)
		if err != nil {
			return "", err
		}
		t, err := javaType(m[1])
		if err != nil {
			if _, derr := declared(m[1]); derr != nil {
				return "", fmt.Errorf("engine binding %s: cast to %s: %v", key, m[1], err)
			}
			t = m[1]
		}
		return "cast(" + t + ") " + inner, nil
	}
	name, rest, call := strings.Cut(item, "(")
	if bindingName.MatchString(name) && (!call || strings.HasSuffix(rest, ")")) {
		if _, err := declared(name); err != nil {
			return "", fmt.Errorf("engine binding %s: args %q: %v", key, item, err)
		}
		if !call {
			return name, nil
		}
		var inner []string
		for _, a := range DParameters(rest[:len(rest)-1]) {
			out, err := r.argument(key, a, declared, javaType)
			if err != nil {
				return "", err
			}
			inner = append(inner, out)
		}
		return name + "(" + strings.Join(inner, ", ") + ")", nil
	}
	return "", fmt.Errorf("engine binding %s: args %q is not a machine template ($N, literals, casts, and what the "+
		"module declares)", key, item)
}

// bindingParams are a binding key's Java parameter types as the translator sees them.
func (e *typeEnv) bindingParams(sig string) []body.JType {
	_, list, _ := strings.Cut(sig, "(")
	list = strings.TrimSuffix(list, ")")
	var out []body.JType
	for _, p := range SplitArguments(list) {
		p = strings.TrimSpace(p)
		if p == "" {
			continue
		}
		if t, err := e.Type(p); err == nil {
			out = append(out, t)
		} else if t, ok := e.manifestType(p, ""); ok {
			out = append(out, body.JType{Kind: body.Ref, Name: t})
		} else {
			out = append(out, body.JType{Kind: body.Ref, Name: body.Unknown})
		}
	}
	return out
}

// bindingOwner is the Java type id a call's receiver names: the class itself (""), a field of the class (its
// declared type), or a type name, resolved through the class's imports even when the type is not pinned (a
// JDK-internal type).
func (e *typeEnv) bindingOwner(receiver string) string {
	if receiver == "" {
		return e.ctx.typeID
	}
	text := receiver
	if f, _ := e.field(receiver); f != nil {
		text, _ = StripAnnotations(str(f.Type))
		text, _, _ = strings.Cut(text, "<")
	}
	head, rest, dotted := strings.Cut(text, ".")
	scope := e.ctx.scope
	if full, ok := scope.Imports[head]; ok {
		if dotted {
			return full + "." + rest
		}
		return full
	}
	if full, err := scope.Resolve(text); err == nil {
		return full
	}
	if strings.Contains(text, ".") && text[0] >= 'a' && text[0] <= 'z' {
		return text // fully qualified
	}
	return scope.Package + "." + text
}

func (e *typeEnv) Bound(receiver, name string) ([]*body.Callee, error) {
	if len(e.u.Bindings) == 0 {
		return nil, nil
	}
	return e.boundOwner(e.bindingOwner(receiver), name)
}

// boundOwner are the engine bindings of owner's methods named name.
func (e *typeEnv) boundOwner(owner, name string) ([]*body.Callee, error) {
	prefix := owner + "#" + name + "("
	var out []*body.Callee
	for key, b := range e.u.Bindings {
		if !strings.HasPrefix(key, prefix) {
			continue
		}
		source := func(module string) string {
			if e.u.Bodies == nil || e.u.Bodies.DeclaredKind == nil {
				return ""
			}
			return e.u.Bodies.DeclaredKind(module)
		}
		javaType := func(name string) (string, error) {
			t, err := e.Type(name)
			if err != nil {
				return "", err
			}
			return e.D(t)
		}
		r, err := resolveBinding(key, b, source, javaType)
		if err != nil {
			return nil, body.Refuse("engine binding", "%s", err.Error())
		}
		for _, imp := range r.imports {
			e.ctx.scope.Used.Set(imp[0], imp[1])
		}
		// the engine function's attributes aren't known here: the body carries none it would owe to them
		c := &body.Callee{D: r.template, Template: r.template, Params: e.bindingParams(key[len(owner)+1:]),
			Returns: r.returns, Static: true, Element: key}
		for _, m := range placeholderAnyRe.FindAllStringSubmatch(r.template, -1) {
			if n, _ := strconv.Atoi(m[1]); n > len(c.Params) {
				return nil, body.Refuse("engine binding", "%s: args name $%d of %d Java arguments", key, n,
					len(c.Params))
			}
		}
		out = append(out, c)
	}
	return out, nil
}

var goReCache sync.Map

// goRe compiles a Go regular expression once.
func goRe(pattern string) *regexp.Regexp {
	if re, ok := goReCache.Load(pattern); ok {
		return re.(*regexp.Regexp)
	}
	re := regexp.MustCompile(pattern)
	goReCache.Store(pattern, re)
	return re
}
