// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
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
// Schema flint.engine-bindings/2 (docs/spring/phase2/compiler-ir.md section 3, schema
// api/compiler/schema/engine-bindings-2.json): {"bindings": {"<internal Java method id>": {"d", "module", "args",
// "result", "throws", "receiver", "on", "reference", "status", "prose", "note"}}}.
//   - "module" is one D module of the tree; "d" is a function it declares, by its name or fully qualified
//     (`flint.os.file.closeFile`), or a member of a type it declares (`WeakHandle.refersTo`), or a literal the call
//     becomes (`true`, `null`).
//   - "args" is the D argument list, one item each: "$N" is the N-th Java argument, counted from 1, and "$0" the Java
//     receiver (`this` for an unqualified call); a literal (true, false, null, a number, {"long": N}, a string);
//     {"cast": T, "of": item}; {"call": name, "args": [...]} or {"name": name} of what the module declares
//     (`LocaleId.of($1)`); {"field": name}, a field of the receiver. A receiver the arguments don't name is never
//     evaluated: bindings fit JDK-internal singletons such as Unsafe's U, static helpers, and per-object engines
//     through $0 (`java.lang.Object#wait()` -> `monitorWait($0)`).
//   - "attrs" are the engine function's D attributes a caller may keep ("pure", "nothrow", "@nogc"): the whole-library
//     compile infers a caller's attributes from its callees' (L15), and a binding without them gives its callers none.
//   - "throws" lists what the engine function throws ({"when", "java", "message", "before", "text"}); a binding
//     that throws makes the body not nothrow. "result" says how the engine's value becomes Java's.
//   - "receiver": "ignore" says the Java method is an instance method whose receiver the D call drops (Unsafe's U):
//     the call keeps Java's dispatch (an instance call, as javac resolves it), and the receiver is not evaluated.
//     A row that names $0 is an instance method too; any other row binds a static method.
//   - "on" (B47, VarHandle and Unsafe accessors) makes "d" a member function of flint:conc's ProcessWord or
//     ProcessSlot, called on the storage of the field a handle names: {"storage": "$0"} for a VarHandle (the
//     receiver, whose coordinates follow it; "args" then count the value arguments after the coordinates), or
//     {"storage": "$N", "of": "$M"} for an Unsafe field offset $N of object $M. "reference" names the ProcessSlot
//     member when "d" is ProcessWord's (a VarHandle is signature-polymorphic), and "int" the ProcessWord member for a
//     Java int field when it differs (getAndAddInt wraps at 32 bits). Only the IR's calls pass lowers them.
//   - "status": "doc" marks a row v2 can't express: it documents the engine call ("prose" keeps v1's words), and
//     nothing translates through it.
// The porter translates through the forms v1's templates had ($N, literals, casts, names and calls); a row with a
// field argument or a "result" waits for the calls pass (Phase B, B5). A row whose module or function the tree lacks
// is refused with that reason, so a body never calls a function that doesn't exist.

// bindingFieldWaits is why a row with a field argument doesn't translate in emit mode (library mode lowers it).
func bindingFieldWaits(field string) string {
	return "its argument {\"field\": \"" + field + "\"} reads the receiver's field, which the calls pass (B5) translates"
}

// bindingResultWaits is why a row with a result rule doesn't translate yet (library mode binds a cast rule, M4).
const bindingResultWaits = "its result rule waits for the calls pass (B5)"

// Binding is one engine binding row.
type Binding struct {
	D        string            `json:"d"`
	Module   string            `json:"module"`
	Items    []json.RawMessage `json:"args"`
	Result   json.RawMessage   `json:"result"`
	Throws   []json.RawMessage `json:"throws"`
	Receiver string            `json:"receiver"`
	On       *BindingStorage   `json:"on"`
	Attrs    []string          `json:"attrs"`
	// Reference is the ProcessSlot member of a row whose "d" is ProcessWord's, and Int the ProcessWord member for a
	// Java int field when it differs from "d" (32-bit arithmetic) (B47).
	Reference *BindingTarget `json:"reference"`
	Int       *BindingTarget `json:"int"`
	Status    string         `json:"status"`
	Prose     string         `json:"prose"`
	V1Args    string         `json:"v1Args"`
	Note      string         `json:"note"`
	// Args is the row's argument list as D text over $N ("" passes nothing), and Waits why the porter doesn't
	// translate through the row yet ("" when it does); LoadBindings sets both.
	Args  string `json:"-"`
	Waits string `json:"-"`
}

// BindingStorage is a B47 row's "on": the handle argument that names a field, and the object argument it is a field
// of ("" for a VarHandle, whose coordinates say).
type BindingStorage struct {
	Storage string `json:"storage"`
	Of      string `json:"of"`
}

// BindingTarget is another D target of a row: a member function and the module that declares its type.
type BindingTarget struct {
	D      string `json:"d"`
	Module string `json:"module"`
}

// Instance reports whether a row binds a Java instance method: its receiver is dropped ("receiver": "ignore") or
// named ($0), or the call is on a field's storage ("on"). The translator's callee keeps javac's dispatch.
func (b *Binding) Instance() bool {
	if b.Receiver == "ignore" || b.On != nil {
		return true
	}
	for _, raw := range b.Items {
		for _, m := range placeholderAnyRe.FindAllStringSubmatch(string(raw), -1) {
			if m[1] == "0" {
				return true
			}
		}
	}
	return false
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
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&file); err != nil {
		panic(fmt.Sprintf("%s: %v", path, err))
	}
	if file.Schema != "flint.engine-bindings/2" {
		panic(fmt.Sprintf("%s: schema %q, want flint.engine-bindings/2", path, file.Schema))
	}
	for key, b := range file.Bindings {
		if err := b.compile(); err != nil {
			panic(fmt.Sprintf("%s: %s: %v", path, key, err))
		}
	}
	return file.Bindings
}

// compile writes a row's argument items as D text and says what the porter doesn't translate yet.
func (b *Binding) compile() error {
	switch b.Status {
	case "":
	case "doc":
		b.Waits = "it documents the engine call only (status doc): " + b.Prose
		return nil
	default:
		return fmt.Errorf("status %q is not doc", b.Status)
	}
	if len(b.Result) > 0 {
		b.Waits = bindingResultWaits
	}
	switch b.Receiver {
	case "", "ignore":
	default:
		return fmt.Errorf("receiver %q is not ignore", b.Receiver)
	}
	if b.On != nil {
		if !bindingPlaceholderRe.MatchString(b.On.Storage) || (b.On.Of != "" && !bindingPlaceholderRe.MatchString(b.On.Of)) {
			return fmt.Errorf("on %+v: storage and of are $N", *b.On)
		}
		if !strings.Contains(b.D, ".") {
			return fmt.Errorf("on: d %q is not a member of a type (ProcessWord.get)", b.D)
		}
		b.Waits = "it is an accessor over a field's flint:conc storage, which the IR's calls pass lowers (B47)"
	} else if b.Reference != nil || b.Int != nil {
		return fmt.Errorf("reference or int without on")
	}
	items := make([]string, len(b.Items))
	for i, raw := range b.Items {
		text, waits, err := bindingItem(raw)
		if err != nil {
			return err
		}
		if waits != "" {
			b.Waits = waits
		}
		items[i] = text
	}
	b.Args = strings.Join(items, ", ")
	return nil
}

// bindingItem is one argument item as D text; waits is set for a form the porter doesn't translate yet.
func bindingItem(raw json.RawMessage) (text, waits string, err error) {
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.UseNumber()
	var v any
	if err := dec.Decode(&v); err != nil {
		return "", "", err
	}
	switch x := v.(type) {
	case nil:
		return "null", "", nil
	case bool:
		return strconv.FormatBool(x), "", nil
	case json.Number:
		if _, err := strconv.ParseInt(string(x), 10, 64); err != nil {
			return "", "", fmt.Errorf("argument %s is not an integer", x)
		}
		return string(x), "", nil
	case string:
		if bindingPlaceholderRe.MatchString(x) {
			return x, "", nil
		}
		return strconv.Quote(x), "", nil
	case map[string]any:
		var item struct {
			Long  *json.Number      `json:"long"`
			Cast  string            `json:"cast"`
			Of    json.RawMessage   `json:"of"`
			Call  string            `json:"call"`
			Args  []json.RawMessage `json:"args"`
			Name  string            `json:"name"`
			Field string            `json:"field"`
		}
		d := json.NewDecoder(bytes.NewReader(raw))
		d.DisallowUnknownFields()
		d.UseNumber()
		if err := d.Decode(&item); err != nil {
			return "", "", fmt.Errorf("argument %s: %v", raw, err)
		}
		switch {
		case item.Long != nil:
			return string(*item.Long) + "L", "", nil
		case item.Cast != "":
			inner, waits, err := bindingItem(item.Of)
			return "cast(" + item.Cast + ") " + inner, waits, err
		case item.Call != "":
			var parts []string
			waits := ""
			for _, a := range item.Args {
				t, w, err := bindingItem(a)
				if err != nil {
					return "", "", err
				}
				if w != "" {
					waits = w
				}
				parts = append(parts, t)
			}
			return item.Call + "(" + strings.Join(parts, ", ") + ")", waits, nil
		case item.Name != "":
			return item.Name, "", nil
		case item.Field != "":
			// the receiver's field path, as JNI's GetIntField reads it: library mode lowers it (fieldPaths)
			return "$0." + item.Field, bindingFieldWaits(item.Field), nil
		}
	}
	return "", "", fmt.Errorf("argument %s is not an argument item", raw)
}

var (
	bindingModuleRe      = regexp.MustCompile(`^[a-z_][a-z0-9_]*(\.[a-z_][a-z0-9_]*)*$`)
	bindingLiteral       = regexp.MustCompile(`^(true|false|null|-?[0-9][0-9_]*[lL]?|"(?:[^"\\]|\\.)*")$`)
	bindingName          = regexp.MustCompile(`^[A-Za-z_]\w*(\.[A-Za-z_]\w*)*$`)
	bindingPlaceholderRe = regexp.MustCompile(`^\$([0-9]+)$`)
	bindingFieldPathRe   = regexp.MustCompile(`^(\$0(\.[A-Za-z_]\w*)+|\(\$0\.\w+ is null \? -1 : \$0\.\w+\.\w+\))$`)
	castRe               = regexp.MustCompile(`^cast\(\s*([A-Za-z_][\w.]*)\s*\)\s*(.+)$`)
	placeholderAnyRe     = regexp.MustCompile(`\$([0-9]+)`)
)

// resolvedBinding is a binding checked against the tree: its call template and what it imports.
type resolvedBinding struct {
	template string
	imports  [][2]string // (name, symbol)
	returns  body.JType
	dReturn  string // the engine function's D result type as declared ("" for a literal or none found)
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
	if b.Waits != "" {
		return nil, fmt.Errorf("engine binding %s: %s", key, b.Waits)
	}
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
			// a name the module imports selectively (filenatives' FileOpenMode, from flint.os.file): the call
			// site imports it from that module, the engine's own signature type
			if from := selectiveImportOf(text, head); from != "" && head != name {
				r.imports = append(r.imports, [2]string{head, from + "." + head})
				return "", nil
			}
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
	r.returns, r.dReturn = javaOfD(ret), ret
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
	case bindingPlaceholderRe.MatchString(item), bindingLiteral.MatchString(item), bindingFieldPathRe.MatchString(item):
		// a placeholder, a literal, or the receiver's field path library mode resolved (CL71: $0.fd.fd)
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

// libraryBindingParams are a binding key's parameters as the whole-library compile checks a call's arguments against
// them: a primitive is its JVM descriptor letter, so a primitive argument passes by Java's identity or widening
// conversion (JLS 5.3), and a reference is "?", which the engine function's D signature checks.
func libraryBindingParams(key string) []string {
	_, sig, _ := strings.Cut(key, "#")
	_, list, _ := strings.Cut(strings.TrimSuffix(sig, ")"), "(")
	letters := map[string]string{"boolean": "Z", "byte": "B", "char": "C", "short": "S", "int": "I", "long": "J",
		"float": "F", "double": "D"}
	var out []string
	for _, p := range SplitArguments(list) {
		p = strings.TrimSpace(p)
		if p == "" {
			continue
		}
		if l, ok := letters[p]; ok {
			out = append(out, l)
		} else {
			out = append(out, "?")
		}
	}
	return out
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
			Returns: r.returns, Static: !b.Instance(), Element: key}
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

// selectiveImportOf is the module a D text imports name from selectively (`import a.b : X, name;`), "" for none.
func selectiveImportOf(text, name string) string {
	for _, m := range goRe(`(?s)\bimport\s+([\w.]+)\s*:([^;]*);`).FindAllStringSubmatch(text, -1) {
		for _, part := range strings.Split(m[2], ",") {
			if strings.TrimSpace(part) == name {
				return m[1]
			}
		}
	}
	return ""
}
