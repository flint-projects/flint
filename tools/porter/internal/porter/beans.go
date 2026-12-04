// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"regexp"
	"strings"

	"flint/tools/porter/internal/py"

	"flint/tools/porter/internal/tables"
)

// The pure-bean shape's rules the skeletons reuse (tools/port-spring/bean_types.py), and beans.doc_text.

var (
	// Literal is bean_types.LITERAL, for re.fullmatch.
	Literal      = py.Full(`true|false|null|-?(?:0|[1-9][0-9_]*)[lL]?|"(?:[^"\\]|\\.)*"`)
	callRe       = py.Full(`(super|this)\s*\((.*)\)`)
	assignmentRe = py.Full(`(?:this\.)?(\w+)\s*=\s*(.+)`)
	causeRe      = py.Anchored(`Throwable \w+ = null$`)
	stringLitRe  = regexp.MustCompile(`"(?:[^"\\]|\\.)*"`)
	longSuffixRe = regexp.MustCompile(`[lL]$`)
	fileLine     = []string{"string file = __FILE__", "ulong line = cast(ulong)__LINE__"}
)

// R8's no-argument constructor of a Throwable subclass. Java's `new X()` reaches a template, so the caller's file
// and line are recorded; it forwards to a protected (line, file) constructor that holds the body, and that a
// subclass's no-argument constructor calls as super(line, file). A plain `this(string file = __FILE__, size_t line =
// __LINE__)` beside the message constructor `this(string s, string file = __FILE__, size_t line = __LINE__)` makes
// `new X("msg")` ambiguous; the template's (file, line) parameters can't be the protected constructor's either, as
// two overloads matching (string, size_t) exactly are ambiguous too, hence its (line, file) order.
const (
	r8DefaultHead  = "this()(string file = __FILE__, size_t line = __LINE__) pure nothrow"
	r8InternalHead = "protected this(size_t line, string file) pure nothrow"
	r8InternalDoc  = "/// R8: the no-argument constructor's body, with the caller's file and line; a subclass's\n" +
		"/// no-argument constructor calls it as `super(line, file)`."
)

// r8Default is the text of R8's no-argument constructor: the template forwarder, with prefix (deprecation,
// visibility), then the protected constructor holding body (its lines inside the braces, indented).
func r8Default(prefix, body string) string {
	return prefix + r8DefaultHead + "\n{\n    this(line, file);\n}\n\n" + r8InternalDoc + "\n" + r8InternalHead + "\n{\n" +
		body + "}"
}

// BaseName is bean_types.base_name: the D name of a mapped superclass or interface.
func BaseName(java string, scope *Scope) (string, error) {
	java, _ = StripAnnotations(java)
	if strings.Contains(java, "<") {
		return GenericBaseName(java, scope, Rules{}) // R27
	}
	full, err := scope.Resolve(java)
	if err != nil {
		return "", err
	}
	if d := tables.Druntime(full); d != "" {
		return d, nil
	}
	row := scopeRow(scope, full)
	if row == nil {
		return "", Unsupportedf("base %s is not mapped to a D symbol", full)
	}
	if err := rawGeneric(scope.U, full, row); err != nil {
		return "", err
	}
	spelled, name, symbol := NestedRef(scope.U, full, row) // R13: a nested base through its outer type
	scope.Used.Set(name, symbol)
	return spelled, nil
}

// Throwable is bean_types.throwable: whether a Java superclass chain reaches Throwable, Exception or
// RuntimeException.
func Throwable(u *Universe, typeID string) bool {
	seen := map[string]bool{}
	parent := ParentOf(u, typeID)
	for parent != "" && !seen[parent] {
		if tables.ThrowableRoot(parent) {
			return true
		}
		seen[parent] = true
		parent = ParentOf(u, parent)
	}
	return false
}

// DParameters is bean_types.d_parameters: a D parameter list split at top-level commas.
func DParameters(text string) []string {
	var parts []string
	depth, start := 0, 0
	for i := 0; i < len(text); i++ {
		switch text[i] {
		case '(', '[', '{':
			depth++
		case ')', ']', '}':
			depth--
		case ',':
			if depth == 0 {
				parts = append(parts, py.Strip(text[start:i]))
				start = i + 1
			}
		}
	}
	parts = append(parts, py.Strip(text[start:]))
	var out []string
	for _, p := range parts {
		if p != "" {
			out = append(out, p)
		}
	}
	return out
}

// ConstructorParameters is bean_types.constructor_parameters: the parameter lists of every constructor a
// describe!(Base) text lists.
func ConstructorParameters(description, name string) [][]string {
	q := regexp.QuoteMeta(name)
	re := cachedRe(`^(?:` + q + `\.__ctor#\d+ \S+ .*?` + q + `\((.*)\)( [\w@ ]*)?$)`)
	found := [][]string{}
	for _, line := range py.SplitLines(description, false) {
		if m := re.FindStringSubmatch(line); m != nil {
			found = append(found, DParameters(m[1]))
		}
	}
	return found
}

// FileLineAt is bean_types.file_line_at: where R8's `file, line` pair sits in a D parameter list, or -1.
func FileLineAt(params []string) int {
	for i := 0; i+1 < len(params); i++ {
		if params[i] == fileLine[0] && params[i+1] == fileLine[1] {
			return i
		}
	}
	return -1
}

// SuperArguments is bean_types.super_arguments: the D `super` arguments of a Throwable subclass.
func SuperArguments(arguments []string, baseOverloads [][]string) ([]string, error) {
	cat := func(parts ...[]string) []string {
		var out []string
		for _, p := range parts {
			out = append(out, p...)
		}
		return out
	}
	if len(arguments) == 0 {
		// R8's no-argument constructor: the base's protected (line, file) constructor (r8Default)
		for _, params := range baseOverloads {
			// describe!(Base) spells it with D's size_t as ulong
			if len(params) == 2 && params[0] == "ulong line" && params[1] == "string file" {
				return []string{"line", "file"}, nil
			}
		}
	}
	for _, params := range baseOverloads {
		at := FileLineAt(params)
		if at < 0 {
			continue
		}
		before, after := params[:at], params[at+2:]
		if len(before) == len(arguments) && len(after) == 0 {
			return cat(arguments, []string{"file", "line"}), nil
		}
		if len(before) == len(arguments)+1 && causeRe.MatchString(before[len(before)-1]) && len(after) == 0 {
			return cat(arguments, []string{"null", "file", "line"}), nil
		}
		if len(after) == 1 && causeRe.MatchString(after[0]) {
			if len(before) == len(arguments) {
				return cat(arguments, []string{"file", "line"}), nil
			}
			if len(before)+1 == len(arguments) {
				return cat(arguments[:len(arguments)-1], []string{"file", "line", arguments[len(arguments)-1]}), nil
			}
		}
	}
	return nil, Unsupportedf("the D base has no constructor taking %d argument(s) and file, line (R8)", len(arguments))
}

// LiteralText is bean_types.literal: a Java literal as D spells it.
func LiteralText(text, where string) (string, error) {
	text = py.Strip(text)
	if !Literal.MatchString(text) {
		return "", Unsupportedf("%s is not a parameter or literal: %s", where, py.Head(text, 60))
	}
	if text != "" && strings.ContainsRune("-0123456789", rune(text[0])) {
		return groupDigits(longSuffixRe.ReplaceAllString(strings.ReplaceAll(text, "_", ""), "L")), nil
	}
	return text, nil
}

var decimalRe = regexp.MustCompile(`^(-?)([1-9][0-9]*)([LUlu]*)$`)

// groupDigits writes a decimal integer's digits in D-Scanner's groups (1_000_000L, number_style_check), the one
// grouping api/compiler/identifiers.json gives bodies too; hex, octal and shorter literals are unchanged.
func groupDigits(text string) string {
	m := decimalRe.FindStringSubmatch(text)
	if m == nil {
		return text
	}
	return m[1] + tables.GroupDigits(m[2]) + m[3]
}

// FieldNames is bean_types.field_names: {Java field name: D field name}.
func FieldNames(decl *TypeDecl) map[string]string {
	methods := map[string]bool{}
	for _, m := range decl.Methods {
		methods[DName(m.Name)] = true
	}
	names := map[string]string{}
	for _, f := range decl.Fields {
		for _, d := range f.Declarators {
			name := DName(d.Name)
			if methods[name] {
				name += "_"
			}
			names[d.Name] = name
		}
	}
	return names
}

// statements is bean_types.statements.
func statements(body *string) ([]string, error) {
	text := py.JoinFields(str(body))
	if !(strings.HasPrefix(text, "{") && strings.HasSuffix(text, "}")) {
		return nil, Unsupportedf("a constructor without a body")
	}
	inner := py.Strip(text[1 : len(text)-1])
	if strings.Contains(inner, `"`) && strings.Contains(strings.Join(stringLitRe.FindAllString(inner, -1), ""), ";") {
		return nil, Unsupportedf("a string literal holding a semicolon")
	}
	var out []string
	for _, s := range strings.Split(inner, ";") {
		if s = py.Strip(s); s != "" {
			out = append(out, s)
		}
	}
	return out, nil
}

// DeriveConstructor is bean_types.derive_constructor: (text, row status, rules, element signature) for one
// mechanical constructor; baseOverloads (non-nil) marks a Throwable subclass.
func DeriveConstructor(ctor *Callable, decl *TypeDecl, scope *Scope, names map[string]string,
	baseOverloads [][]string) (string, string, []string, string, error) {
	fail := func(err error) (string, string, []string, string, error) { return "", "", nil, "", err }
	visibility := ""
	for _, v := range []string{"public", "protected", "private"} {
		if has(ctor.Modifiers, v) {
			visibility = v
			break
		}
	}
	if visibility == "" {
		return fail(Unsupportedf("a package-private constructor"))
	}
	if str(ctor.TypeParameters) != "" {
		return fail(Unsupportedf("a generic constructor"))
	}
	deprecated := ""
	for _, a := range ctor.Annotations {
		if a.Name == "Deprecated" {
			if since := sinceRe.FindStringSubmatch(str(a.Arguments)); since != nil {
				deprecated = `deprecated("since ` + since[1] + `") `
			} else {
				deprecated = "deprecated "
			}
		} else if a.Name != "SuppressWarnings" {
			return fail(Unsupportedf("constructor annotation @%s", a.Name))
		}
	}
	rules := Rules{}
	var parameters []string
	renamed := map[string]string{}
	for _, p := range ctor.Parameters {
		if p.Variadic {
			return fail(Unsupportedf("a variadic constructor (R7)"))
		}
		for _, a := range p.Annotations {
			if a.Name != "Nullable" {
				return fail(Unsupportedf("parameter annotation @%s", a.Name))
			}
		}
		nullable := annotated(p.Annotations, "Nullable")
		if stripped, _ := StripAnnotations(p.TypeText()); nullable && baseOverloads != nil && stripped == "String" {
			nullable = false // R26: an exception's detail message stays a plain string
			rules["R26"] = true
		}
		dtype, err := DType(p.TypeText(), nullable, scope, rules, false, false)
		if err != nil {
			return fail(err)
		}
		renamed[p.Name] = DName(p.Name)
		parameters = append(parameters, dtype+" "+renamed[p.Name])
	}
	fields := map[string]bool{}
	for _, f := range decl.Fields {
		if !has(f.Modifiers, "static") {
			for _, d := range f.Declarators {
				fields[d.Name] = true
			}
		}
	}
	argument := func(text string) (string, error) {
		text = py.Strip(text)
		if r, ok := renamed[text]; ok {
			return r, nil
		}
		return LiteralText(text, "a constructor argument")
	}
	list, err := statements(ctor.Body)
	if err != nil {
		return fail(err)
	}
	var body []string
	for index, statement := range list {
		if call := callRe.FindStringSubmatch(statement); call != nil && index == 0 {
			var args []string
			if py.Strip(call[2]) != "" {
				for _, a := range SplitArguments(call[2]) {
					arg, err := argument(a)
					if err != nil {
						return fail(err)
					}
					args = append(args, arg)
				}
			}
			if baseOverloads != nil {
				if call[1] == "this" && len(args) == 0 {
					args = []string{"line", "file"} // R8's no-argument constructor (r8Default)
				} else if call[1] == "this" {
					args = append(args, "file", "line")
				} else if args, err = SuperArguments(args, baseOverloads); err != nil {
					return fail(err)
				}
			}
			body = append(body, call[1]+"("+strings.Join(args, ", ")+");")
			continue
		}
		assignment := assignmentRe.FindStringSubmatch(statement)
		if assignment == nil || !fields[assignment[1]] {
			return fail(Unsupportedf("a constructor statement that is not a field assignment: %s", py.Head(statement, 60)))
		}
		if _, isParam := renamed[assignment[1]]; !strings.HasPrefix(statement, "this.") && isParam {
			return fail(Unsupportedf("a constructor statement that is not a field assignment: %s", py.Head(statement, 60)))
		}
		value, err := argument(assignment[2])
		if err != nil {
			return fail(err)
		}
		body = append(body, "this."+names[assignment[1]]+" = "+value+";")
	}
	suffix := ""
	if baseOverloads != nil {
		if len(list) == 0 || !callRe.MatchString(list[0]) {
			args, err := SuperArguments(nil, baseOverloads)
			if err != nil {
				return fail(err)
			}
			body = append([]string{"super(" + strings.Join(args, ", ") + ");"}, body...)
		}
		if len(parameters) == 0 {
			var inner strings.Builder
			for _, s := range body {
				inner.WriteString("    " + s + "\n")
			}
			sorted := rules.Sorted()
			status := "ported"
			if len(sorted) > 0 {
				status = "adapted"
			}
			prefix := deprecated
			if visibility != "public" {
				prefix += visibility + " "
			}
			return r8Default(prefix, inner.String()), status, sorted, "<init>()", nil
		}
		parameters = append(parameters, "string file = __FILE__", "size_t line = __LINE__")
		suffix = " pure nothrow"
	}
	var b strings.Builder
	b.WriteString(deprecated + visibility + " this(" + strings.Join(parameters, ", ") + ")" + suffix + "\n{\n")
	for _, s := range body {
		b.WriteString("    " + s + "\n")
	}
	b.WriteString("}")
	sorted := rules.Sorted()
	status := "ported"
	if len(sorted) > 0 {
		status = "adapted"
	}
	return b.String(), status, sorted, "<init>(" + parameterTypes(ctor.Parameters) + ")", nil
}

// BeanWithImports is bean_types.with_imports: the text behind the rulebook-type imports `module` lacks.
func BeanWithImports(text, module string) string {
	var lines []string
	for _, entry := range tables.RulebookImports() {
		symbol, home := entry[0], entry[1]
		if !py.ContainsWord(text, symbol) {
			continue
		}
		if importsName(module, symbol) || importsModuleRe(home).MatchString(module) {
			continue
		}
		if leafResolver != nil && !strings.HasPrefix(home, "std.") {
			// rule 1: the leaf that declares List (flint.java.util.list), not the package module that re-exports it
			home = headPart(leafResolver.Resolve(home + "." + symbol))
		}
		lines = append(lines, "import "+home+" : "+symbol+";\n")
	}
	return strings.Join(lines, "") + text
}

// importsName is re.search(rf'^(?:public\s+|private\s+|static\s+)*import\s[^;]*\b{name}\b', module, re.M).
func importsName(module, name string) bool {
	return cachedRe(`(?m)^(?:public\s+|private\s+|static\s+)*import\s(?:[^;]*[^;\w])?` + regexp.QuoteMeta(name) +
		py.After).MatchString(module)
}

func importsModuleRe(home string) *regexp.Regexp {
	return cachedRe(`(?m)^(?:public\s+|private\s+|static\s+)*import\s+` + regexp.QuoteMeta(home) + `\s*;`)
}

// ---- beans.doc_text ----

var (
	docLeadRe   = py.Re(`^\s*\*( |$)?`)
	docInlineRe = py.Re(`\{@(code|literal|link|linkplain|value)\s+([^}]*)\}`)
	docTagRe    = regexp.MustCompile(`</?(p|em|strong|code)>`)
	docSpaceRe  = py.Re(`\s+`)
)

// DocText is beans.doc_text: the Javadoc's main description as one line, inline tags in Markdown code spans; ""
// for None.
func DocText(javadoc *string) string {
	if javadoc == nil || *javadoc == "" {
		return ""
	}
	j := *javadoc
	body := sliceFrom(j, 3)
	if n := py.Len(body); n >= 2 {
		body = py.Head(body, n-2)
	} else {
		body = ""
	}
	var lines []string
	for _, line := range strings.Split(body, "\n") {
		line = py.Strip(docLeadRe.ReplaceAllString(line, ""))
		if strings.HasPrefix(line, "@") {
			break
		}
		lines = append(lines, line)
	}
	var parts []string
	for _, l := range lines {
		if l != "" {
			parts = append(parts, l)
		}
	}
	text := strings.Join(parts, " ")
	text = docInlineRe.ReplaceAllStringFunc(text, func(match string) string {
		m := docInlineRe.FindStringSubmatch(match)
		tag, value := m[1], py.Strip(m[2])
		if tag == "link" || tag == "linkplain" {
			target, label, _ := strings.Cut(value, " ")
			value = py.Strip(label)
			if value == "" {
				value = strings.TrimLeft(strings.ReplaceAll(target, "#", "."), ".")
			}
		}
		return "`" + value + "`"
	})
	text = docTagRe.ReplaceAllString(text, "")
	return py.Strip(docSpaceRe.ReplaceAllString(text, " "))
}

// r8DefaultLibrary is r8Default for the whole-library compile (C3): the template infers its attributes from the
// constructor it forwards to, which carries the attributes the compile inferred for the body (attrs; none for a
// stub), not emit mode's fixed pure nothrow.
func r8DefaultLibrary(prefix, body string, attrs []string) string {
	internal := "protected this(size_t line, string file)"
	if len(attrs) > 0 {
		internal += " " + strings.Join(attrs, " ")
	}
	// CL82: a plain no-argument constructor, kept out of line, so `throw new X()` is the call the hand port's was: no
	// file and line arguments at every site (Java has none; a compiled throwable's toString is Java's)
	outer := "this()"
	if len(attrs) > 0 {
		outer += " " + strings.Join(attrs, " ")
	}
	// size_t.max fits no other integral parameter, so no other two-argument constructor (int, String) matches
	return "pragma(inline, false) " + prefix + outer + "\n{\n    this(size_t.max, null);\n}\n\n" +
		r8InternalDoc + "\n" + internal + "\n{\n" + body + "}"
}
