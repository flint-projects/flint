// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"

	"flint/tools/porter/internal/py"
)

// The Java Beans shape (tools/port-spring/beans.py): boot's `@ConfigurationProperties` spec derived from the pinned
// spring-boot sources and compared, per field, with boot's hand spec (boot/tools/configuration_properties.py, read
// as data through a JSON dump).

// ConfigUpstream is the pinned upstream the shape reads.
const ConfigUpstream = "spring-boot-v4.2.0"

var (
	cpScalars = map[string]string{"boolean": "bool", "int": "int", "long": "long", "float": "float",
		"double": "double", "String": "string", "Duration": "Duration"}
	cpBoxed       = map[string]string{"Boolean": "bool", "Integer": "int", "Long": "long", "Float": "float", "Double": "double"}
	cpText        = map[string]bool{"Charset": true, "Locale": true, "TimeZone": true, "InetAddress": true, "Class": true}
	cpUnsupported = map[string]bool{"DataSize": true, "MediaType": true, "Resource": true, "File": true,
		"ClassLoader": true, "Character": true}
	cpLists      = map[string]bool{"List": true, "Set": true, "Collection": true}
	cpEmpty      = py.Full(`new (ArrayList|LinkedHashSet|HashSet|TreeSet)<>\(\)`)
	cpNewMap     = py.Full(`new (LinkedHashMap|HashMap|TreeMap)<>\(\)|new EnumMap<>\([A-Za-z_.]+\.class\)`)
	cpNewObject  = py.Full(`new ([A-Z][A-Za-z0-9_]*)\(\)`)
	cpSetter     = py.Full(`\{\s*this\.(\w+)\s*=\s*(\w+)\s*;\s*\}`)
	cpGetter     = py.Full(`\{\s*return\s+(?:this\.)?(\w+)\s*;\s*\}`)
	cpNumber     = py.Full(`-?(0|[1-9][0-9_]*)[lL]?`)
	cpString     = py.Full(`"((?:[^"\\]|\\.)*)"`)
	cpFloat      = py.Full(`-?[0-9]+\.[0-9]+[dDfF]?`)
	cpArray      = py.Full(`(?:new String\[\] )?\{ ?(.*?),? ?\}`)
	cpListOf     = py.Full(`new ArrayList<>\((?:List\.of|Arrays\.asList)\((.*)\)\)`)
	cpEnumSet    = py.Full(`EnumSet\.allOf\((\w+)\.class\)`)
	cpDuration   = py.Full(`Duration\.of(Millis|Seconds|Minutes|Hours|Days)\((\d+)\)`)
	cpConstant   = py.Full(`([A-Z][A-Za-z0-9_]*(?:\.[A-Z][A-Za-z0-9_]*)*)\.([A-Z][A-Z0-9_]*)`)
	cpUpperName  = py.Full(`[A-Z][A-Z0-9_]*`)
	cpReference  = py.Full(`[A-Z][A-Za-z0-9_]*(\.[A-Z][A-Za-z0-9_]*)*`)
	cpPrefix     = py.Full(`\((?:(?:value|prefix)\s*=\s*)?"([^"]*)"\)`)
	cpTypeAnnoRe = py.Re(`@\w+\s*`)
)

// cpDecl is the part of the helper's tree the shape reads, enum constants included.
type cpDecl struct {
	Kind        string       `json:"kind"`
	Name        string       `json:"name"`
	Modifiers   []string     `json:"modifiers"`
	Annotations []Annotation `json:"annotations"`
	Javadoc     *string      `json:"javadoc"`
	Constants   []struct {
		Name      string  `json:"name"`
		Javadoc   *string `json:"javadoc"`
		Arguments *string `json:"arguments"`
		Body      *string `json:"body"`
	} `json:"constants"`
	Fields  []*Field    `json:"fields"`
	Methods []*Callable `json:"methods"`
	Types   []*cpDecl   `json:"types"`
}

type cpTree struct {
	Package          string   `json:"package"`
	ReferenceImports []Import `json:"referenceImports"`
	Type             *cpDecl  `json:"type"`
}

// CPField is boot's spec F: the attributes the comparison reads.
type CPField struct {
	Name       string  `json:"name"`
	DType      string  `json:"dtype"`
	Default    *string `json:"default"`
	Doc        string  `json:"doc"`
	RO         bool    `json:"ro"`
	UDA        *string `json:"uda"`
	Schema     *string `json:"schema"`
	Ctor       bool    `json:"ctor"`
	Setter     *string `json:"setter"`
	SetterBody any     `json:"setter_body"`
}

// CPEnum is boot's spec Enum.
type CPEnum struct {
	Name, Doc string
	Members   [][2]string
}

// CPClass is boot's spec Cls.
type CPClass struct {
	Name   string     `json:"name"`
	Doc    string     `json:"doc"`
	Fields []*CPField `json:"fields"`
	Nested []*CPClass `json:"nested"`
	Prefix *string    `json:"prefix"`
	enums  []*CPEnum
}

type cpDerived struct {
	cls         *CPClass
	unsupported map[string]string
	custom      map[string]string
	notes       []string
	children    map[string]*cpDerived
}

type cpContext struct {
	enums, types map[string]bool
	constants    map[string]string
}

func cpUnsupportedf(format string, args ...any) error { return Unsupportedf(format, args...) }

// cpSplitArguments is beans.split_arguments: top-level comma-separated parts.
func cpSplitArguments(text string) []string {
	var parts []string
	depth, start := 0, 0
	runes := []rune(text)
	for i, c := range runes {
		switch {
		case strings.ContainsRune("<([{", c):
			depth++
		case strings.ContainsRune(">)]}", c):
			depth--
		case c == ',' && depth == 0:
			parts = append(parts, py.Strip(string(runes[start:i])))
			start = i + 1
		}
	}
	if tail := py.Strip(string(runes[start:])); tail != "" {
		parts = append(parts, tail)
	}
	return parts
}

func cpElement(java string, ctx *cpContext) (string, error) {
	java = py.Strip(java)
	if d, ok := cpScalars[java]; ok {
		return d, nil
	}
	if d, ok := cpBoxed[java]; ok {
		return d, nil
	}
	return cpReferenceOf(java, ctx)
}

func cpReferenceOf(java string, ctx *cpContext) (string, error) {
	base, _, _ := strings.Cut(java, "<")
	if cpText[base] {
		return "string", nil
	}
	if cpUnsupported[lastPart(base)] || cpUnsupported[base] {
		return "", cpUnsupportedf("no Flint type for %s", java)
	}
	if strings.Contains(java, "<") || !cpReference.MatchString(java) {
		return "", cpUnsupportedf("unsupported type %s", java)
	}
	return java, nil
}

// cpDType is beans.d_type: (D type, schema type or nil).
func cpDType(java string, nullable bool, ctx *cpContext) (string, *string, error) {
	if strings.HasSuffix(java, "[]") {
		e, err := cpElement(java[:len(java)-2], ctx)
		return e + "[]", nil, err
	}
	if d, ok := cpScalars[java]; ok {
		if nullable && d == "Duration" {
			return "Optional!Duration", nil, nil
		}
		return d, nil, nil
	}
	if d, ok := cpBoxed[java]; ok {
		return "Optional!" + d, nil, nil
	}
	base, rest, _ := strings.Cut(java, "<")
	if cpLists[base] {
		e, err := cpElement(rest[:len(rest)-1], ctx)
		return e + "[]", nil, err
	}
	if base == "Map" {
		parts := cpSplitArguments(rest[:len(rest)-1])
		if len(parts) != 2 {
			panic(fmt.Sprintf("ValueError: a Map type with %d arguments: %s", len(parts), java))
		}
		key, value := parts[0], parts[1]
		dvalue, err := cpElement(value, ctx)
		if err != nil {
			return "", nil, err
		}
		if py.Strip(key) == "String" {
			return "Map!(string, " + dvalue + ")", nil, nil
		}
		erased := "string"
		for _, v := range cpScalars {
			if v == dvalue {
				erased = dvalue
			}
		}
		k, err := cpReferenceOf(py.Strip(key), ctx)
		if err != nil {
			return "", nil, err
		}
		schema := "Map!(" + k + ", " + dvalue + ")"
		return "Map!(string, " + erased + ")", &schema, nil
	}
	if cpText[base] {
		return "string", nil, nil
	}
	target, err := cpReferenceOf(java, ctx)
	if err != nil {
		return "", nil, err
	}
	if nullable {
		if strings.Contains(target, ".") {
			return "Optional!(" + target + ")", nil, nil
		}
		return "Optional!" + target, nil, nil
	}
	return target, nil, nil
}

// cpStringLiteral is beans.string_literal: Java string literals joined by `+`, as one JSON-quoted string.
func cpStringLiteral(text string) (string, bool) {
	var parts []string
	start := 0
	for i := 0; i < len(text); i++ {
		if text[i] == '+' && strings.Count(text[i+1:], `"`)%2 == 0 {
			parts = append(parts, py.Strip(text[start:i]))
			start = i + 1
		}
	}
	parts = append(parts, py.Strip(text[start:]))
	var b strings.Builder
	for _, p := range parts {
		if !cpString.MatchString(p) {
			return "", false
		}
		var s string
		if err := json.Unmarshal([]byte(p), &s); err != nil {
			panic(fmt.Sprintf("json.decoder.JSONDecodeError: %s: %v", p, err))
		}
		b.WriteString(s)
	}
	return py.Quote(b.String()), true
}

func cpArrayLiteral(values string, ctx *cpContext, elementType string) (string, error) {
	var items []string
	for _, item := range cpSplitArguments(values) {
		v, err := cpValueOf(item, ctx, elementType)
		if err != nil {
			return "", err
		}
		items = append(items, v)
	}
	return "[" + strings.Join(items, ", ") + "]", nil
}

// cpValueOf is beans.value_of: the D expression for a Java initializer.
func cpValueOf(text string, ctx *cpContext, dtype string) (string, error) {
	text = py.JoinFields(text)
	switch {
	case text == "true" || text == "false":
		return text, nil
	case cpNumber.MatchString(text):
		return strings.TrimRight(strings.ReplaceAll(text, "_", ""), "lL"), nil
	case cpFloat.MatchString(text):
		return strings.TrimRight(text, "dD"), nil
	case text == "Integer.MAX_VALUE":
		return "int.max", nil
	}
	if literal, ok := cpStringLiteral(text); ok {
		return literal, nil
	}
	if text == "StandardCharsets.UTF_8" {
		return `"UTF-8"`, nil
	}
	if m := cpArray.FindStringSubmatch(text); m != nil {
		return cpArrayLiteral(m[1], ctx, "string")
	}
	if m := cpListOf.FindStringSubmatch(text); m != nil {
		return cpArrayLiteral(m[1], ctx, dtype[:len(dtype)-2])
	}
	if m := cpEnumSet.FindStringSubmatch(text); m != nil {
		return "[EnumMembers!" + m[1] + "]", nil
	}
	if m := cpDuration.FindStringSubmatch(text); m != nil {
		return `dur!"` + strings.ToLower(m[1]) + `"(` + m[2] + ")", nil
	}
	if m := cpConstant.FindStringSubmatch(text); m != nil {
		if last := lastPart(m[1]); ctx.enums[last] || ctx.types[last] {
			return text, nil
		}
	}
	if cpUpperName.MatchString(text) {
		if v, ok := ctx.constants[text]; ok {
			return cpValueOf(v, ctx, dtype)
		}
	}
	return "", cpUnsupportedf("unsupported initializer %s", text)
}

func cpCap(name string) string {
	r := []rune(name)
	return strings.ToUpper(string(r[0])) + string(r[1:])
}

func cpBodyOf(methods []*Callable, name string, arity int) *Callable {
	for _, m := range methods {
		if m.Name == name && len(m.Parameters) == arity && !has(m.Modifiers, "static") {
			return m
		}
	}
	return nil
}

func cpScope(decl *cpDecl, outer *cpContext) *cpContext {
	ctx := &cpContext{enums: map[string]bool{}, types: map[string]bool{}, constants: map[string]string{}}
	if outer != nil {
		for k := range outer.enums {
			ctx.enums[k] = true
		}
		for k := range outer.types {
			ctx.types[k] = true
		}
		for k, v := range outer.constants {
			ctx.constants[k] = v
		}
	}
	for _, nested := range decl.Types {
		if nested.Kind == "enum" {
			ctx.enums[nested.Name] = true
		} else {
			ctx.types[nested.Name] = true
		}
	}
	for _, f := range decl.Fields {
		if has(f.Modifiers, "static") && has(f.Modifiers, "final") {
			for _, d := range f.Declarators {
				if str(d.Value) != "" {
					ctx.constants[d.Name] = *d.Value
				}
			}
		}
	}
	return ctx
}

func cpDeriveEnum(decl *cpDecl) (*CPEnum, error) {
	for _, c := range decl.Constants {
		if str(c.Arguments) != "" || str(c.Body) != "" {
			return nil, cpUnsupportedf("enum %s has members beyond its constants (R15)", decl.Name)
		}
	}
	if len(decl.Fields) > 0 || len(decl.Methods) > 0 {
		return nil, cpUnsupportedf("enum %s has members beyond its constants (R15)", decl.Name)
	}
	e := &CPEnum{Name: decl.Name, Doc: DocText(decl.Javadoc)}
	for _, c := range decl.Constants {
		e.Members = append(e.Members, [2]string{c.Name, DocText(c.Javadoc)})
	}
	return e, nil
}

func strp(s string) *string { return &s }

func cpDeriveClass(decl *cpDecl, outer *cpContext, external map[string]bool) (*cpDerived, error) {
	ctx := cpScope(decl, outer)
	for k := range external {
		ctx.enums[k] = true
	}
	var fields []*CPField
	unsupported, custom := map[string]string{}, map[string]string{}
	var notes []string
	for _, f := range decl.Fields {
		if has(f.Modifiers, "static") {
			continue
		}
		java := py.Strip(cpTypeAnnoRe.ReplaceAllString(str(f.Type), ""))
		nullable := strings.Contains(str(f.Type), "@Nullable") || annotated(f.Annotations, "Nullable")
		var udas []Annotation
		for _, a := range f.Annotations {
			if a.Name != "Nullable" {
				udas = append(udas, a)
			}
		}
		for _, d := range f.Declarators {
			name := d.Name
			field, err := func() (*CPField, error) {
				prefix := "get"
				if java == "boolean" {
					prefix = "is"
				}
				getter := cpBodyOf(decl.Methods, prefix+cpCap(name), 0)
				if getter == nil {
					getter = cpBodyOf(decl.Methods, "get"+cpCap(name), 0)
				}
				setter := cpBodyOf(decl.Methods, "set"+cpCap(name), 1)
				if getter == nil {
					return nil, cpUnsupportedf("no getter: private state, not a property")
				}
				if m := cpGetter.FindStringSubmatch(str(getter.Body)); m == nil || m[1] != name {
					return nil, cpUnsupportedf("getter %s does more than return the field", getter.Name)
				}
				dtype, schema, err := cpDType(java+str(d.Dimensions), nullable, ctx)
				if err != nil {
					return nil, err
				}
				ro := has(f.Modifiers, "final")
				var def *string
				value := d.Value
				newObject := func() string {
					if value == nil {
						return ""
					}
					if m := cpNewObject.FindStringSubmatch(*value); m != nil {
						return m[1]
					}
					return ""
				}()
				switch {
				case value == nil:
					if v, ok := map[string]string{"bool": "false", "int": "0", "long": "0", "float": "0",
						"double": "0"}[dtype]; ok {
						def = strp(v)
					}
				case newObject != "" && newObject == dtype:
					def = strp("new " + dtype)
				case cpNewMap.MatchString(py.JoinFields(*value)) && strings.HasPrefix(dtype, "Map!"):
					def = strp("new LinkedHashMap" + dtype[3:])
				case cpEmpty.MatchString(*value) || *value == "new String[0]":
				default:
					v, err := cpValueOf(*value, ctx, dtype)
					if err != nil {
						return nil, err
					}
					def = &v
				}
				ctor := def != nil && (strings.HasPrefix(*def, "[EnumMembers!") || (!ro && strings.HasPrefix(*def, "new ")))
				var uda *string
				for _, a := range udas {
					switch a.Name {
					case "DurationUnit":
						uda = strp("@DurationUnit" + str(a.Arguments))
					case "SuppressWarnings":
					case "Deprecated", "NestedConfigurationProperty":
						notes = append(notes, name+": @"+a.Name+" not carried")
					default:
						return nil, cpUnsupportedf("annotation @%s", a.Name)
					}
				}
				if ro && setter != nil {
					return nil, cpUnsupportedf("final field with a setter")
				}
				if !ro && setter == nil {
					return nil, cpUnsupportedf("mutable field without a setter")
				}
				if setter != nil {
					m := cpSetter.FindStringSubmatch(str(setter.Body))
					if m == nil || m[1] != name || m[2] != setter.Parameters[0].Name {
						custom[name] = str(setter.Body)
					}
				}
				return &CPField{Name: name, DType: dtype, Default: def, Doc: DocText(f.Javadoc), RO: ro, UDA: uda,
					Schema: schema, Ctor: ctor}, nil
			}()
			if err != nil {
				if AsUnsupported(err) == nil {
					panic(err)
				}
				unsupported[name] = err.Error()
				continue
			}
			fields = append(fields, field)
		}
	}
	var nested []*CPClass
	var enums []*CPEnum
	children := map[string]*cpDerived{}
	for _, inner := range decl.Types {
		var err error
		if inner.Kind == "enum" {
			var e *CPEnum
			if e, err = cpDeriveEnum(inner); err == nil {
				enums = append(enums, e)
			}
		} else if inner.Kind == "class" && has(inner.Modifiers, "static") && has(inner.Modifiers, "public") {
			var child *cpDerived
			if child, err = cpDeriveClass(inner, ctx, external); err == nil {
				children[inner.Name] = child
				nested = append(nested, child.cls)
			}
		}
		if err != nil {
			if AsUnsupported(err) == nil {
				panic(err)
			}
			unsupported[inner.Name] = err.Error()
		}
	}
	docs := map[string]string{}
	for _, n := range nested {
		docs[n.Name] = n.Doc
	}
	for _, f := range fields {
		if d, ok := docs[f.DType]; ok && f.Doc == "" {
			f.Doc = d
		}
	}
	var prefix *string
	for _, a := range decl.Annotations {
		if a.Name == "ConfigurationProperties" {
			m := cpPrefix.FindStringSubmatch(str(a.Arguments))
			if m == nil {
				return nil, cpUnsupportedf("unsupported @ConfigurationProperties%s", str(a.Arguments))
			}
			p := m[1]
			if strings.HasPrefix(p, "spring.") {
				p = "flint." + p[len("spring."):]
			}
			prefix = &p
		}
	}
	return &cpDerived{cls: &CPClass{Name: decl.Name, Doc: DocText(decl.Javadoc), Fields: fields, Nested: nested,
		Prefix: prefix, enums: enums}, unsupported: unsupported, custom: custom, notes: notes, children: children}, nil
}

// ConfigProps derives boot's spec from the pinned spring-boot sources.
type ConfigProps struct {
	Root, Helper, Cache string

	indexOnce sync.Once
	byName    map[string][]string
	byPackage map[string]map[string]bool
	mu        sync.Mutex
	described map[string]*cpDescribed
}

type cpDescribed struct {
	once sync.Once
	tree *cpTree
	err  error
}

func (c *ConfigProps) sourceIndex() {
	c.indexOnce.Do(func() {
		c.byName, c.byPackage = map[string][]string{}, map[string]map[string]bool{}
		root := filepath.Join(c.Cache, ConfigUpstream)
		marker := "/src/main/java/"
		var walk func(dir string)
		walk = func(dir string) {
			entries, err := os.ReadDir(dir)
			if err != nil {
				return
			}
			var files, dirs []string
			for _, e := range entries {
				if e.IsDir() {
					dirs = append(dirs, e.Name())
				} else {
					files = append(files, e.Name())
				}
			}
			sort.Strings(dirs)
			sort.Strings(files)
			if _, rest, ok := strings.Cut(dir+"/", marker); ok {
				pkg := strings.ReplaceAll(strings.Trim(rest, "/"), "/", ".")
				for _, f := range files {
					if strings.HasSuffix(f, ".java") {
						name := strings.TrimSuffix(f, ".java")
						c.byName[name] = append(c.byName[name], filepath.Join(dir, f))
						if c.byPackage[pkg] == nil {
							c.byPackage[pkg] = map[string]bool{}
						}
						c.byPackage[pkg][name] = true
					}
				}
			}
			for _, d := range dirs {
				walk(filepath.Join(dir, d))
			}
		}
		walk(root)
	})
}

func (c *ConfigProps) describe(path string) (*cpTree, error) {
	c.mu.Lock()
	if c.described == nil {
		c.described = map[string]*cpDescribed{}
	}
	d := c.described[path]
	if d == nil {
		d = &cpDescribed{}
		c.described[path] = d
	}
	c.mu.Unlock()
	d.once.Do(func() {
		cmd := exec.Command(c.Helper, "--describe", path)
		var stdout, stderr bytes.Buffer
		cmd.Stdout, cmd.Stderr = &stdout, &stderr
		if err := cmd.Run(); err != nil {
			if _, ok := err.(*exec.ExitError); !ok {
				panic(&EnvironmentProblem{"cannot run the helper: " + err.Error()})
			}
			msg := py.Strip(py.Universal(stderr.String()))
			if msg == "" {
				msg = path + ": describe failed"
			}
			d.err = &Unsupported{Msg: msg}
			return
		}
		var tree cpTree
		if err := json.Unmarshal(stdout.Bytes(), &tree); err != nil {
			panic(err)
		}
		d.tree = &tree
	})
	return d.tree, d.err
}

func (c *ConfigProps) javaSource(name string) (string, error) {
	c.sourceIndex()
	found := c.byName[name]
	if len(found) != 1 {
		return "", cpUnsupportedf("%s: %d candidate sources in %s", name, len(found), ConfigUpstream)
	}
	return found[0], nil
}

var publicEnumCache sync.Map

func (c *ConfigProps) importedEnums(tree *cpTree) map[string]bool {
	c.sourceIndex()
	candidates := map[string]string{}
	for name := range c.byPackage[tree.Package] {
		candidates[name] = tree.Package + "." + name
	}
	for _, i := range tree.ReferenceImports {
		if !i.Static && !i.Wildcard {
			candidates[lastPart(i.Path)] = i.Path
		}
	}
	enums := map[string]bool{}
	for name, qualified := range candidates {
		suffix := "/" + strings.ReplaceAll(qualified, ".", "/") + ".java"
		for _, path := range c.byName[name] {
			if !strings.HasSuffix(path, suffix) {
				continue
			}
			key := path + "\x00" + name
			hit, ok := publicEnumCache.Load(key)
			if !ok {
				text, err := os.ReadFile(path)
				if err != nil {
					panic(err)
				}
				hit = cachedRe(py.Before + `public enum ` + regexp.QuoteMeta(name) + py.After).Match(text)
				publicEnumCache.Store(key, hit)
			}
			if hit.(bool) {
				enums[name] = true
			}
		}
	}
	return enums
}

func (c *ConfigProps) derive(name string) (*cpDerived, error) {
	path, err := c.javaSource(name)
	if err != nil {
		return nil, err
	}
	tree, err := c.describe(path)
	if err != nil {
		return nil, err
	}
	return cpDeriveClass(tree.Type, nil, c.importedEnums(tree))
}

// HandSpec reads boot's hand spec classes through Python: the spec is boot's data, written as Python.
func (c *ConfigProps) HandSpec() []*CPClass {
	script := `import json, sys
sys.path.insert(0, sys.argv[1])
import configuration_properties as cp
def cls(c):
    return {'name': c.name, 'doc': c.doc, 'prefix': c.prefix, 'nested': [cls(n) for n in c.nested],
            'fields': [{'name': f.name, 'dtype': f.dtype, 'default': f.default, 'doc': f.doc, 'ro': f.ro,
                        'uda': f.uda, 'schema': f.schema, 'ctor': f.ctor, 'setter': f.setter,
                        'setter_body': f.setter_body} for f in c.fields]}
out = [cls(i) for unit in cp.UNITS for i in unit.items if isinstance(i, cp.Cls)]
print(json.dumps(out))
`
	cmd := exec.Command("python3", "-c", script, filepath.Join(c.Root, "boot", "tools"))
	cmd.Dir = c.Root
	var stdout, stderr bytes.Buffer
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	if err := cmd.Run(); err != nil {
		panic(&EnvironmentProblem{"cannot read boot's configuration-properties spec: " + py.Tail(stderr.String(), 400)})
	}
	var classes []*CPClass
	if err := json.Unmarshal(stdout.Bytes(), &classes); err != nil {
		panic(err)
	}
	return classes
}

func pyValue(p *string) any {
	if p == nil {
		return nil
	}
	return *p
}

func truthyAny(v any) bool { return truthy(v) }

func (c *ConfigProps) compareClass(hand *CPClass, derived *cpDerived, path string, report *[]*py.Dict) {
	porter := map[string]*CPField{}
	var porterOrder []string
	for _, f := range derived.cls.Fields {
		if _, ok := porter[f.Name]; !ok {
			porterOrder = append(porterOrder, f.Name)
		}
		porter[f.Name] = f
	}
	customs := make([]string, 0, len(derived.custom))
	for k := range derived.custom {
		customs = append(customs, k)
	}
	sort.Strings(customs)
	fieldsDict, unsupported := py.NewDict(), py.NewDict()
	handOnly := []any{}
	for _, f := range hand.Fields {
		if reason, ok := derived.unsupported[f.Name]; ok {
			unsupported.Set(f.Name, reason)
			continue
		}
		p, ok := porter[f.Name]
		if !ok {
			handOnly = append(handOnly, f.Name)
			continue
		}
		diffs := py.NewDict()
		compare := func(attr string, h, q any) {
			if fmt.Sprint(h) != fmt.Sprint(q) {
				diffs.Set(attr, py.NewDict().Set("hand", h).Set("porter", q))
			}
		}
		compare("dtype", f.DType, p.DType)
		compareNullable := func(attr string, h, q *string) {
			if (h == nil) != (q == nil) || h != nil && *h != *q {
				diffs.Set(attr, py.NewDict().Set("hand", pyValue(h)).Set("porter", pyValue(q)))
			}
		}
		compareNullable("default", f.Default, p.Default)
		compare("ro", f.RO, p.RO)
		compareNullable("uda", f.UDA, p.UDA)
		compareNullable("schema", f.Schema, p.Schema)
		compare("ctor", f.Ctor, p.Ctor)
		handCustom := (f.Setter != nil && *f.Setter != "") || truthyAny(f.SetterBody)
		if _, porterCustom := derived.custom[f.Name]; handCustom != porterCustom {
			diffs.Set("customSetter", py.NewDict().Set("hand", handCustom).Set("porter", porterCustom))
		}
		entry := py.NewDict().Set("exact", diffs.Len() == 0).Set("docMatch", f.Doc == p.Doc).Set("diffs", diffs)
		if f.Doc != p.Doc {
			entry.Set("doc", py.NewDict().Set("hand", f.Doc).Set("porter", p.Doc))
		}
		fieldsDict.Set(f.Name, entry)
	}
	handNames := map[string]bool{}
	for _, f := range hand.Fields {
		handNames[f.Name] = true
	}
	var javaOnly []string
	for _, n := range porterOrder {
		if !handNames[n] && derived.children[n] == nil {
			javaOnly = append(javaOnly, n)
		}
	}
	for n := range derived.unsupported {
		if !handNames[n] && derived.children[n] == nil {
			javaOnly = append(javaOnly, n)
		}
	}
	sort.Strings(javaOnly)
	customAny := make([]any, len(customs))
	for i, s := range customs {
		customAny[i] = s
	}
	javaAny := make([]any, len(javaOnly))
	for i, s := range javaOnly {
		javaAny[i] = s
	}
	entry := py.NewDict().Set("class", path).Set("docMatch", hand.Doc == derived.cls.Doc).Set("fields", fieldsDict).
		Set("handOnly", handOnly).Set("javaOnly", javaAny).Set("unsupported", unsupported).Set("customSetters", customAny)
	*report = append(*report, entry)
	for _, nested := range hand.Nested {
		child := derived.children[nested.Name]
		if child == nil {
			missing, ok := derived.unsupported[nested.Name]
			if !ok {
				missing = "not in the Java class"
			}
			*report = append(*report, py.NewDict().Set("class", path+"."+nested.Name).Set("missing", missing))
		} else {
			c.compareClass(nested, child, path+"."+nested.Name, report)
		}
	}
}

// Compare is beans.compare: every class of boot's hand spec derived and compared, in spec order or reversed.
func (c *ConfigProps) Compare(hand []*CPClass, reverse bool) *py.Dict {
	order := append([]*CPClass(nil), hand...)
	if reverse {
		for i, j := 0, len(order)-1; i < j; i, j = i+1, j-1 {
			order[i], order[j] = order[j], order[i]
		}
	}
	var report []*py.Dict
	for _, h := range order {
		d, err := c.derive(h.Name)
		if err != nil {
			if AsUnsupported(err) == nil {
				panic(err)
			}
			report = append(report, py.NewDict().Set("class", h.Name).Set("missing", err.Error()))
			continue
		}
		c.compareClass(h, d, h.Name, &report)
	}
	sort.SliceStable(report, func(i, j int) bool {
		a, _ := report[i].Get("class")
		b, _ := report[j].Get("class")
		return a.(string) < b.(string)
	})
	totals := map[string]int{}
	keys := []string{"classes", "fields", "exact", "docMatch", "unsupported", "handOnly", "javaOnly", "missingClasses", "classDocMatch"}
	for _, entry := range report {
		if _, ok := entry.Get("missing"); ok {
			totals["missingClasses"]++
			continue
		}
		totals["classes"]++
		if v, _ := entry.Get("docMatch"); v.(bool) {
			totals["classDocMatch"]++
		}
		fields, _ := entry.Get("fields")
		fd := fields.(*py.Dict)
		totals["fields"] += fd.Len()
		for _, k := range fd.Keys() {
			v, _ := fd.Get(k)
			f := v.(*py.Dict)
			if e, _ := f.Get("exact"); e.(bool) {
				totals["exact"]++
			}
			if e, _ := f.Get("docMatch"); e.(bool) {
				totals["docMatch"]++
			}
		}
		u, _ := entry.Get("unsupported")
		totals["unsupported"] += u.(*py.Dict).Len()
		h, _ := entry.Get("handOnly")
		totals["handOnly"] += len(h.([]any))
		j, _ := entry.Get("javaOnly")
		totals["javaOnly"] += len(j.([]any))
	}
	t := py.NewDict()
	for _, k := range keys {
		t.Set(k, totals[k])
	}
	classes := make([]any, len(report))
	for i, r := range report {
		classes[i] = r
	}
	return py.NewDict().Set("upstream", ConfigUpstream).Set("totals", t).Set("classes", classes)
}

var configPropertiesRe = py.Re(`(?m)^@ConfigurationProperties` + `(?:` + py.NW + `|$)`)

// Yield is beans.yield_report's totals: every @ConfigurationProperties class of the pinned upstream.
func (c *ConfigProps) Yield() *py.Dict {
	c.sourceIndex()
	names := make([]string, 0, len(c.byName))
	for n := range c.byName {
		names = append(names, n)
	}
	sort.Strings(names)
	var paths []string
	for _, n := range names {
		for _, p := range c.byName[n] {
			if !strings.Contains(p, "/src/main/java/") {
				continue
			}
			text, err := os.ReadFile(p)
			if err != nil {
				panic(err)
			}
			if configPropertiesRe.Match(text) {
				paths = append(paths, p)
			}
		}
	}
	parallel(len(paths), func(i int) { c.describe(paths[i]) })
	totals := map[string]int{}
	var count func(d *cpDerived)
	count = func(d *cpDerived) {
		totals["classes"]++
		totals["fields"] += len(d.cls.Fields)
		totals["unsupported"] += len(d.unsupported)
		totals["customSetters"] += len(d.custom)
		for _, child := range d.children {
			count(child)
		}
	}
	for _, p := range paths {
		totals["files"]++
		tree, err := c.describe(p)
		var d *cpDerived
		if err == nil {
			d, err = cpDeriveClass(tree.Type, nil, c.importedEnums(tree))
		}
		if err != nil {
			if AsUnsupported(err) == nil {
				panic(err)
			}
			totals["failed"]++
			continue
		}
		count(d)
	}
	t := py.NewDict()
	for _, k := range []string{"files", "classes", "fields", "unsupported", "customSetters", "failed"} {
		t.Set(k, totals[k])
	}
	return t
}
