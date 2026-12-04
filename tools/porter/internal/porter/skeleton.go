// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"regexp"
	"sort"
	"strings"
	"sync"

	"flint/tools/porter/internal/py"

	"flint/tools/porter/internal/tables"
)

// Skeleton mode (tools/port-spring/skeletons.py): every declaration of a Java class or interface, with marked
// bodies.

// Annotations on a declaration (api/compiler/annotations.json): Ignored ones have no D counterpart, Inline ones
// become D's pragma(inline); any other refuses the declaration.

// Ignored reports whether a declaration's annotation, by simple name, has no D counterpart.
func Ignored(simpleName string) bool { return tables.Ignored(simpleName) }

// Inline is the pragma HotSpot's inlining directive becomes ("" for any other annotation).
func Inline(simpleName string) string { return tables.Inline(simpleName) }

var classKinds = map[string]bool{"class": true, "final class": true, "abstract class": true}

// Stripped is the reason --strip-pending gives a member whose body is not written.
const Stripped = "the body is not written yet (--strip-pending)"

func simpleName(a Annotation) string { return lastPart(a.Name) }

func bodyRegion(element, indent string) string {
	return indent + "// port:body " + element + "\n" + indent + `assert(0, "port:body ` + element + `");` + "\n" +
		indent + "// port:end-body\n"
}

var ddocTagRe = py.Re(`</?(?:b|i|tt|ul|li|ol|pre|br)\s*/?>`)

func ddoc(javadoc *string, indent int) []string {
	text := DocText(javadoc)
	if text == "" {
		return nil
	}
	text = ddocTagRe.ReplaceAllString(text, "")
	var out []string
	for _, line := range Wrap(text, 116-indent) {
		out = append(out, "/// "+line)
	}
	return out
}

// Wrap is skeletons.wrap: words greedily filled to `width` code points.
func Wrap(text string, width int) []string {
	var lines []string
	line := ""
	for _, word := range py.Fields(text) {
		if line != "" && py.Len(line)+1+py.Len(word) > width {
			lines = append(lines, line)
			line = word
		} else if line != "" {
			line += " " + word
		} else {
			line = word
		}
	}
	if line != "" {
		lines = append(lines, line)
	}
	return lines
}

var sinceRe = py.Re(`since\s*=\s*"([^"]*)"`)

func deprecation(annotations []Annotation) []string {
	for _, a := range annotations {
		if a.Name == "Deprecated" {
			if since := sinceRe.FindStringSubmatch(str(a.Arguments)); since != nil {
				return []string{`deprecated("since ` + since[1] + `")`}
			}
			return []string{"deprecated"}
		}
	}
	return nil
}

// CheckAnnotations is skeletons.check_annotations.
func CheckAnnotations(annotations []Annotation, what string) error {
	for _, a := range annotations {
		if !Ignored(simpleName(a)) && Inline(simpleName(a)) == "" {
			return Unsupportedf("%s annotation @%s", what, a.Name)
		}
	}
	return nil
}

func nullableDecl(annotations []Annotation, typ string) bool {
	_, n := StripAnnotations(typ)
	return annotated(annotations, "Nullable") || n
}

func visibilityOf(modifiers []string, iface bool) string {
	for _, v := range []string{"public", "protected", "private"} {
		if has(modifiers, v) {
			return v
		}
	}
	if iface {
		return "public"
	}
	return "package"
}

func parametersOf(member *Callable, scope *Scope, rules Rules, throwable bool) ([]string, error) {
	var params []string
	for _, p := range member.Parameters {
		if p.Variadic {
			return nil, Unsupportedf("varargs (R7)")
		}
		for _, a := range p.Annotations {
			if !Ignored(simpleName(a)) {
				return nil, Unsupportedf("parameter annotation @%s", a.Name)
			}
		}
		stripped, inner := StripAnnotations(p.TypeText())
		isNull := annotated(p.Annotations, "Nullable") || inner
		if throwable && isNull && stripped == "String" {
			isNull = false
			rules["R26"] = true // an exception's detail message stays a plain string
		}
		dtype, err := DType(p.TypeText()+"", isNull, scope, rules, false, true)
		if err != nil {
			return nil, err
		}
		params = append(params, dtype+" "+DName(p.Name))
	}
	return params, nil
}

func unpublic(text string) string { return strings.TrimPrefix(text, "public ") }

// RowStatus is (status, rules) of a mapping row.
type RowStatus struct {
	Status string
	Rules  []string
}

func status(rules Rules) RowStatus {
	sorted := rules.Sorted()
	if len(sorted) > 0 {
		return RowStatus{"adapted", sorted}
	}
	return RowStatus{"ported", sorted}
}

// Item is one Java type read for the porter: skeletons.read's dict, plus emit mode's destination.
type Item struct {
	Type        string
	Project     string
	Tag         string
	Kind        string
	Class       *TypeDecl
	Scope       *Scope
	DefaultPlan *Plan
	// emit mode
	Module, Symbol, Package string
	Place                   Place
	JDK                     bool
	// R13 (emit mode): the file's tree and the chain of declarations down to this type, the public and protected
	// nested types emitted inside it (or hoisted beside it, when it is generic), and this pass's derivations of them.
	Tree    *Tree
	Chain   []ChainLink
	Outer   *Item
	Nested  []*Item
	Hoisted bool
	// Pulled: a member type the manifests leave out, emitted because the batch needs it (transitive.go)
	Pulled  bool
	nested  map[string]*Derived
	refused map[string]string
}

// Place is (root, path) of a D source file.
type Place struct{ Root, Path string }

// ---- members ----

type context struct {
	item          *Item
	u             *Universe
	iface         bool
	decl          *TypeDecl
	scope         *Scope
	typeID        string
	baseOverloads [][]string // nil is None
	baseMembers   map[string]bool
	throwable     bool
	accessors     map[*Callable]Accessor
	finalClass    bool
	javaInterface bool
	defaults      []string
	filled        map[string][]string
	strip         bool
	dDefaults     map[string]bool // nil is None
	generated     map[string]*Translated
	baseMethods   map[string][]DSig
	// elementParam and elementMethods: a one-parameter generic type's parameter and the bases it instantiates with
	// it (elementBaseMethods, R27's element signatures).
	elementParam   string
	elementMethods map[string][]DSig
}

func (c *context) body(element, indent string) (string, error) {
	if g, ok := c.generated[element]; ok {
		var b strings.Builder
		b.WriteString(strings.TrimRight(indent+Translated_+element+": "+strings.Join(g.Rules, " "), " ") + "\n")
		for _, line := range g.Lines {
			b.WriteString(indent + line + "\n")
		}
		return b.String(), nil
	}
	if written, ok := c.filled[element]; ok {
		var b strings.Builder
		b.WriteString(indent + "// port:body " + element + "\n")
		for _, line := range written {
			if line != "" {
				b.WriteString(indent + line + "\n")
			} else {
				b.WriteString("\n")
			}
		}
		b.WriteString(indent + "// port:end-body\n")
		return b.String(), nil
	}
	if c.strip {
		return "", &Unsupported{Msg: Stripped, Kind: KindStripPending}
	}
	return bodyRegion(element, indent), nil
}

func joinLines(parts ...[]string) string {
	var all []string
	for _, p := range parts {
		all = append(all, p...)
	}
	return strings.Join(all, "\n")
}

type memberText struct {
	text    string
	row     RowStatus
	head    string    // the declaration, without documentation or body (B3's superset check)
	declRow RowStatus // the row from declaration facts alone
	pending bool
	// inherited: the signature takes the D base's own types (baseSignature), which the body translator's Java
	// types don't describe
	inherited bool
}

func deriveMethod(method *Callable, ctx *context, plan *Plan) (memberText, error) {
	sig := Signature(method)
	element := ctx.typeID + "#" + sig
	if err := CheckAnnotations(method.Annotations, "method"); err != nil {
		return memberText{}, err
	}
	scope, templateParams, err := genericMethod(method, ctx, plan) // R27
	if err != nil {
		return memberText{}, err
	}
	if has(method.Modifiers, "native") {
		// no Java body: a bare D prototype would compile and leave an undefined symbol for every link
		return memberText{}, Unsupportedf("a native method")
	}
	_, isObject := tables.R11Head(sig)
	if acc, ok := ctx.accessors[method]; ok && !isObject && sig != "toString()" {
		item := &AccessorItem{Accessor: acc, TypeID: ctx.item.Type, Scope: ctx.scope, Class: ctx.decl,
			BaseMembers: ctx.baseMembers}
		d, err := DeriveAccessor(item, ctx.u, plan)
		if err == nil {
			head, _, _ := strings.Cut(unpublic(d.Text), "\n")
			return memberText{text: joinLines(ddoc(method.Javadoc, 4), []string{unpublic(d.Text)}),
				row: RowStatus{d.Status, d.Rules}, head: head, declRow: RowStatus{d.Status, d.Rules}}, nil
		}
		if !strings.Contains(err.Error(), "package-private or private") {
			return memberText{}, err
		}
	}
	modifiers, rules := method.Modifiers, Rules{}
	name := DName(method.Name)
	if name != method.Name {
		rules["R19"] = true
	}
	static, body := has(modifiers, "static"), str(method.Body)
	isDefault := has(modifiers, "default")
	prefix := deprecation(method.Annotations)
	for _, a := range method.Annotations {
		if p := Inline(simpleName(a)); p != "" {
			prefix = append(prefix, p)
		}
	}
	visibility := visibilityOf(modifiers, ctx.iface)
	if visibility != "public" {
		prefix = append(prefix, visibility)
	}
	if static {
		prefix = append(prefix, "static")
	} else if isObject || sig == "toString()" {
		rules["R11"] = true
	}
	javaOverride := annotated(method.Annotations, "Override")
	overrides := !static && !ctx.iface && sig != "toString()" && Overrides(ctx.u, ctx.typeID, sig)
	if overrides && ctx.throwable && ctx.baseMembers == nil {
		// the base is generated in this batch, so its D facts are unknown: an override of a member only Java's
		// Throwable declares (getMessage) overrides something only below druntime's classes (P3)
		if declared, known := ThrowableChainDeclares(ctx.u, ctx.typeID, sig); known && !declared {
			overrides = false
		}
	}
	_, filledBody := ctx.filled[element]
	stripsAnyway := ctx.strip && body != "" && !filledBody && ctx.generated[element] == nil
	if overrides && ctx.baseMembers != nil && !ctx.baseMembers[name] && !stripsAnyway {
		// The D base chain doesn't declare what Java overrides: --strip-pending stripped the base's member (its
		// body isn't written), or its hand port leaves it out. A D `override` would override nothing.
		return memberText{}, Unsupportedf("overrides %s, which the D base chain does not declare", name)
	}
	if overrides || (!static && !ctx.iface && (sig == "toString()" || (javaOverride && ctx.baseMembers[name]))) {
		prefix = append(prefix, "override")
	}
	if !ctx.iface && (has(modifiers, "abstract") || (ctx.javaInterface && body == "" && !static)) {
		prefix = append(prefix, "abstract")
	}
	if has(modifiers, "final") && !ctx.finalClass && !static {
		prefix = append(prefix, "final")
	}
	var head string
	inherited := false
	if h, ok := tables.R11Head(sig); ok {
		head = h
	} else {
		returns := "void"
		if str(method.Type) != "void" {
			var err error
			returns, err = DType(str(method.Type)+str(method.Dimensions), nullableDecl(method.Annotations,
				str(method.Type)), scope, rules, false, true)
			if err != nil {
				return memberText{}, err
			}
		}
		params, err := parametersOf(method, scope, rules, false)
		if err != nil {
			return memberText{}, err
		}
		if !static && len(templateParams) == 0 {
			// only an override: an interface's redeclaration keeps R23's Any as an overload (hand implementers of
			// BlockingQueue!E override remove(Any))
			if r, p, ok := elementSignature(ctx.elementMethods[name], ctx.elementParam, returns, params); ok &&
				has(prefix, "override") {
				returns, params = r, p
				elementRules(rules, returns, params)
			}
			if r, p, ok := baseSignature(ctx.baseMethods[name], returns, params); ok {
				before := strings.Count(returns+strings.Join(params, ","), "ubyte")
				returns, params = r, p
				if strings.Count(returns+strings.Join(params, ","), "ubyte") > before {
					inherited = true
					rules["R26"] = true // Java's byte[] is the base's ubyte slice, as the base's hand rows record
				}
			}
		}
		head = returns + " " + name + templateParameterList(templateParams) + "(" + strings.Join(params, ", ") + ")"
	}
	var extra []string
	if plan.Methods != nil {
		extra = plan.Methods[sig]
	}
	declText := strings.Join(append(prefix, head), " ")
	if len(extra) > 0 {
		declText += " " + strings.Join(extra, " ")
	}
	if isDefault {
		rules["R3"] = true
	}
	declRow := status(rules)
	if g, ok := ctx.generated[element]; ok {
		extra = withAttrs(extra, g.Attrs)
	}
	suffix := ""
	if len(extra) > 0 {
		suffix = " " + strings.Join(extra, " ")
	}
	text := strings.Join(append(prefix, head), " ") + suffix
	if g, ok := ctx.generated[element]; ok {
		for _, r := range g.Adapted {
			rules[r] = true
		}
	}
	if ctx.u.Bodies.adaptedByOracle(element) {
		rules["R26"] = true // Temurin threw NullPointerException for a null String the D body takes as ""
	}
	if body == "" {
		return memberText{text: joinLines(ddoc(method.Javadoc, 4), []string{text + ";"}), row: status(rules),
			inherited: inherited, head: declText, declRow: declRow}, nil
	}
	_, written := ctx.filled[element]
	written = written || ctx.generated[element] != nil
	if isDefault && ctx.iface {
		// R3: the interface declares it, and `mixin template Defaults` carries the body for implementors.
		region, err := ctx.body(element, "    ")
		if err != nil {
			return memberText{}, err
		}
		ctx.defaults = append(ctx.defaults, joinLines(ddoc(method.Javadoc, 8), []string{text + "\n{\n" + region + "}"}))
		return memberText{text: joinLines(ddoc(method.Javadoc, 4), []string{text + ";"}), row: status(rules),
			pending: !written, inherited: inherited, head: declText, declRow: declRow}, nil
	}
	region, err := ctx.body(element, "    ")
	if err != nil {
		return memberText{}, err
	}
	return memberText{text: joinLines(ddoc(method.Javadoc, 4), []string{text + "\n{\n" + region + "}"}),
		row: status(rules), pending: !written, inherited: inherited, head: declText, declRow: declRow}, nil
}

var (
	thisCallRe  = py.Re(`(?m)^\s*this\(.*\);$`)
	superCallRe = py.Re(`(?m)^\s*super\((.*)\);$`)
)

// SuperCallFits is skeletons.super_call_fits.
func SuperCallFits(text string, overloads [][]string) bool {
	if thisCallRe.MatchString(text) {
		return true
	}
	count := 0
	if call := superCallRe.FindStringSubmatch(text); call != nil {
		count = len(SplitArguments(call[1]))
	}
	if len(overloads) == 0 {
		overloads = [][]string{{}}
	}
	for _, params := range overloads {
		required := 0
		for _, p := range params {
			if !strings.Contains(p, "=") {
				required++
			}
		}
		if required <= count && count <= len(params) {
			return true
		}
	}
	return false
}

var ctorFallbackRe = regexp.MustCompile(`constructor statement|not a parameter or literal|without a body|semicolon|` +
	`no constructor taking|package-private`)

func ctorSignature(ctor *Callable) string {
	return "<init>(" + parameterTypes(ctor.Parameters) + ")"
}

func deriveConstructor(ctor *Callable, ctx *context, names map[string]string, initialized bool) (memberText, string, error) {
	element := ctx.typeID + "#" + ctorSignature(ctor)
	if err := CheckAnnotations(ctor.Annotations, "constructor"); err != nil {
		return memberText{}, "", err
	}
	if str(ctor.TypeParameters) != "" {
		return memberText{}, "", Unsupportedf("a generic constructor")
	}
	var overloads [][]string
	if ctx.throwable {
		overloads = ctx.baseOverloads
	}
	if !initialized {
		text, rowStatus, rules, _, err := DeriveConstructor(ctor, ctx.decl, ctx.scope, names, overloads)
		if err == nil && !ctx.throwable && ctx.baseOverloads != nil && !SuperCallFits(text, ctx.baseOverloads) {
			err = Unsupportedf("no constructor taking these arguments in the D base")
		}
		if err == nil {
			head, _, _ := strings.Cut(unpublic(text), "\n")
			return memberText{text: joinLines(ddoc(ctor.Javadoc, 4), []string{unpublic(text)}),
				row: RowStatus{rowStatus, rules}, head: head, declRow: RowStatus{rowStatus, rules}}, element, nil
		}
		if !ctorFallbackRe.MatchString(err.Error()) {
			return memberText{}, "", err
		}
	}
	rules := Rules{}
	params, err := parametersOf(ctor, ctx.scope, rules, ctx.throwable)
	if err != nil {
		return memberText{}, "", err
	}
	suffix := ""
	r8 := ctx.throwable && overloads != nil && len(params) == 0 // R8's no-argument constructor (r8Default)
	if ctx.throwable && overloads != nil {
		params = append(params, "string file = __FILE__", "size_t line = __LINE__")
		suffix = " pure nothrow"
	}
	parts := deprecation(ctor.Annotations)
	if v := visibilityOf(ctor.Modifiers, false); v != "public" {
		parts = append(parts, v)
	}
	declHead := strings.Join(append(append([]string(nil), parts...), "this("+strings.Join(params, ", ")+")"+suffix),
		" ")
	if r8 {
		declHead = strings.Join(append(append([]string(nil), parts...), r8DefaultHead), " ")
	}
	declRow := status(rules)
	if g, ok := ctx.generated[element]; ok {
		if a := g.Attrs.AttrText(); a != "" && suffix == "" {
			suffix = " " + a
		}
		for _, r := range g.Adapted {
			rules[r] = true
		}
	}
	if ctx.u.Bodies.adaptedByOracle(element) {
		rules["R26"] = true
	}
	parts = append(parts, "this("+strings.Join(params, ", ")+")"+suffix)
	region, err := ctx.body(element, "    ")
	if err != nil {
		return memberText{}, "", err
	}
	_, written := ctx.filled[element]
	written = written || ctx.generated[element] != nil
	text := strings.Join(parts, " ") + "\n{\n" + region + "}"
	if r8 {
		prefix := strings.Join(parts[:len(parts)-1], " ")
		if prefix != "" {
			prefix += " "
		}
		text = r8Default(prefix, region)
	}
	return memberText{text: joinLines(ddoc(ctor.Javadoc, 4), []string{text}), row: status(rules), pending: !written,
		head: declHead, declRow: declRow}, element, nil
}

type fieldMember struct {
	text    string // "" is None
	element string
	row     RowStatus
	head    string // the declaration lines (B3's superset check)
}

type pendingEntry struct{ element, reason string }

func deriveFields(ctx *context, names map[string]string) ([]string, []fieldMember, []pendingEntry, bool, error) {
	constants := ctx.u.Bodies.constantInitializers(ctx, names)
	var lines []string
	var members []fieldMember
	var pending []pendingEntry
	computed := false
	for _, f := range ctx.decl.Fields {
		modifiers := f.Modifiers
		for _, d := range f.Declarators {
			element := ctx.typeID + "#" + d.Name
			err := func() error {
				if err := CheckAnnotations(f.Annotations, "field"); err != nil {
					return err
				}
				if ctx.javaInterface || has(modifiers, "static") {
					if has(modifiers, "static") && d.Name == "serialVersionUID" { // Java serialization is out of scope
						return nil
					}
					if !(ctx.javaInterface || has(modifiers, "final")) {
						return Unsupportedf("mutable static state")
					}
					translated, ok := constants[element] // B33: a constant expression the body forms translate
					if !ok && (str(d.Value) == "" || !Literal.MatchString(py.Strip(*d.Value))) {
						return Unsupportedf("a constant whose initializer is not a literal")
					}
					rules := Rules{}
					dtype, err := DType(str(f.Type)+str(d.Dimensions), false, ctx.scope, rules, false, true)
					if err != nil {
						return err
					}
					visibility := visibilityOf(modifiers, ctx.javaInterface)
					value := translated
					if !ok {
						if value, err = LiteralText(*d.Value, "a constant"); err != nil {
							return err
						}
					}
					var parts []string
					if visibility != "public" {
						parts = append(parts, visibility)
					}
					parts = append(parts, "enum "+dtype+" "+DName(d.Name)+" = "+value+";")
					lines = append(append(lines, ddoc(f.Javadoc, 4)...), strings.Join(parts, " "))
					if visibility != "private" {
						members = append(members, fieldMember{"", element, status(rules), strings.Join(parts, " ")})
					}
					return nil
				}
				if err := templatedStorage(str(f.Type)+str(d.Dimensions), ctx.scope); err != nil {
					return err // R27: storage stays erased (jdk-port.md rule 3)
				}
				rules := Rules{}
				dtype, err := DType(str(f.Type)+str(d.Dimensions), nullableDecl(f.Annotations, str(f.Type)), ctx.scope,
					rules, false, true)
				if err != nil {
					return err
				}
				atomic := atomicField(f, &d)
				if atomic {
					// coordinator decision 4: flint:conc's atomic storage, as the IR's members pass declares it;
					// the bodies that read or write it are B46's (the FIR body passes)
					if dtype, err = atomicStorage(ctx, str(f.Type)+str(d.Dimensions), dtype, modifiers,
						str(d.Value)); err != nil {
						return err
					}
				}
				value := ""
				if atomic {
					// Java's default value is the storage's own
				} else if str(d.Value) != "" {
					if Literal.MatchString(py.Strip(*d.Value)) {
						lit, err := LiteralText(*d.Value, "a field initializer")
						if err != nil {
							return err
						}
						value = " = " + lit
					} else {
						computed = true
					}
				}
				if value == "" {
					value = javaDefault(dtype)
				}
				visibility := visibilityOf(modifiers, false)
				name := names[d.Name]
				if (visibility == "public" || visibility == "protected") && has(modifiers, "final") {
					rules["R24"] = true
					lines = append(lines, "private "+dtype+" "+name+value+";")
					var parts []string
					if visibility != "public" {
						parts = append(parts, visibility)
					}
					parts = append(parts, "final "+dtype+" "+name[:len(name)-1]+"() => "+name+";")
					members = append(members, fieldMember{joinLines(ddoc(f.Javadoc, 4), []string{strings.Join(parts, " ")}),
						element, status(rules), "private " + dtype + " " + name + value + ";\n" + strings.Join(parts, " ")})
				} else {
					if visibility != "private" {
						lines = append(lines, ddoc(f.Javadoc, 4)...)
					}
					var parts []string
					if visibility != "public" {
						parts = append(parts, visibility)
					}
					parts = append(parts, dtype+" "+name+value+";")
					lines = append(lines, strings.Join(parts, " "))
					if visibility != "private" {
						members = append(members, fieldMember{"", element, status(rules), strings.Join(parts, " ")})
					}
				}
				return nil
			}()
			if err != nil {
				if AsUnsupported(err) == nil {
					return nil, nil, nil, false, err
				}
				if has(modifiers, "private") && !has(modifiers, "static") && !handState(ctx) {
					return nil, nil, nil, false, err // a private instance field is state every body needs
				}
				pending = append(pending, pendingEntry{element, err.Error()})
			}
		}
	}
	return lines, members, pending, computed, nil
}

// atomicStorage is a volatile instance field's D type (coordinator decision 4, B46): `shared ProcessWord` for an
// integral or a boolean, `shared ProcessSlot!(T)` for a class or interface reference, both from flint:conc. Refused
// as the IR's members pass refuses it: a public or protected field (the atomic type would be API), a float or a
// double, an Object, String or array, and an initializer other than the default's literal.
func atomicStorage(ctx *context, java, dtype string, modifiers []string, value string) (string, error) {
	visibility := visibilityOf(modifiers, false)
	value = py.Strip(value)
	switch {
	case visibility == "public" || visibility == "protected":
		return "", Unsupportedf("a %s volatile field (decision 4: atomic storage is private state)", visibility)
	case java == "float" || java == "double":
		return "", Unsupportedf("a volatile %s field (decision 4: ProcessWord holds an integral or a boolean)", java)
	case value != "" && value != "false" && value != "0" && value != "0L" && value != "0l" && value != "null":
		return "", Unsupportedf("a volatile field with an initializer (decision 4)")
	case tables.Primitive(java) != nil:
		ctx.scope.Used.Set("ProcessWord", "flint.conc.word.ProcessWord")
		return "shared ProcessWord", nil
	case dtype == "Any" || dtype == "string" || strings.HasSuffix(dtype, "]"):
		return "", Unsupportedf("a volatile %s field (decision 4: ProcessSlot holds a class or interface reference)",
			dtype)
	}
	ctx.scope.Used.Set("ProcessSlot", "flint.conc.slot.ProcessSlot")
	return "shared ProcessSlot!(" + dtype + ")", nil
}

// handState reports whether the type's port plan says its private state is hand-designed ("state": "hand", P4):
// E2's RuleBasedCollator keeps its tables in the collation engine's CollationTables, not in Java's package-private
// RBCollationTables. A private instance field the porter can't declare is then pending, not a refusal: the API is
// what the porter compares and generates, and bodies that read the field wait for it.
func handState(ctx *context) bool {
	plan := ctx.u.Plans[ctx.typeID]
	return plan != nil && plan.State == "hand"
}

// The marker interfaces a D port leaves out of its base list (rulebook, "Exclusions") are the type map's `base: drop`
// rows: Java serialization is out of scope (jvm-platform), and Cloneable declares nothing (each class that supports
// clone() declares it). The hand ports drop both the same way (Date, ArrayDeque, BitSet), and the type keeps its row.

// JavaInterfaces are a type's implemented (or, for an interface, extended) Java interfaces as written, without the
// marker interfaces a D port leaves out.
func JavaInterfaces(decl *TypeDecl, scope *Scope) []string {
	var out []string
	written := SplitArguments(str(decl.Interfaces))
	if plan := scope.plan(); plan != nil && plan.Interfaces != nil {
		written = *plan.Interfaces // the port plan's D design (P4)
	}
	for _, name := range written {
		stripped, _ := StripAnnotations(name)
		stripped, _, _ = strings.Cut(stripped, "<")
		if full, err := scope.Resolve(py.Strip(stripped)); err == nil && tables.DroppedBase(full) {
			continue
		}
		out = append(out, name)
	}
	return out
}

func (c *context) defaultsOf(bases []string) ([]string, error) {
	var found []string
	java := JavaInterfaces(c.decl, c.scope)
	offset := len(bases) - len(java)
	for i, name := range java {
		dName := bases[offset+i]
		stripped, _ := StripAnnotations(name)
		stripped, _, _ = strings.Cut(stripped, "<") // R27: a generic base's defaults are its template's
		full, err := c.scope.Resolve(py.Strip(stripped))
		if err != nil {
			return nil, err
		}
		row := MappedRow(c.u, full)
		if c.dDefaults != nil && row != nil {
			if c.dDefaults[row.DName()] {
				found = append(found, dName)
			}
			continue // a landed D interface decides by what it declares
		}
		entry, ok := c.u.Types[full]
		if !ok {
			continue
		}
		if plan, ok := c.u.Plans[full]; ok && plan.Kind != nil && *plan.Kind != "interface" {
			continue // plan.get('kind', 'interface') != 'interface'
		}
		for _, m := range entry.T.Members {
			if m.Kind == "method" && has(m.Modifiers, "default") {
				found = append(found, dName)
				break
			}
		}
	}
	return found, nil
}

// Derived is skeletons.derive's result.
type Derived struct {
	Text         string
	Name         string
	Rows         map[string]RowStatus
	RowKeys      []string
	Pending      map[string]string
	pendingOrder []string
	Bodies       []string
	Imports      *Used
	// Inputs is what base_facts gave the derivation (kept for --compare).
	Inputs [3]any
	// Symbols are the D symbols of the nested types emitted inside or beside the type (R13), by type id; replays
	// are a nested type's port:oracle unittests, which its outermost type writes at module level.
	Symbols map[string]string
	replays string
	// TypeParams are the D template parameters of a generic type (R27), and probes the member templates the
	// compile check instantiates.
	TypeParams []string
	probes     []probeMember
	// Heads and DeclRows are each element's D declaration (doc comments and bodies left out) and its row from
	// declaration facts alone (the rules a translated body or the oracle adds left out): what B3's superset check
	// compares with the IR's declaration passes (irdecls.go). BaseFacts are the D facts the derivation read.
	Heads     map[string]string
	DeclRows  map[string]RowStatus
	BaseFacts Facts
}

// setHead records an element's declaration and its declaration-only row.
func (d *Derived) setHead(element, head string, row RowStatus) {
	if d.Heads == nil {
		d.Heads, d.DeclRows = map[string]string{}, map[string]RowStatus{}
	}
	d.Heads[element], d.DeclRows[element] = head, row
}

func (d *Derived) setRow(element string, row RowStatus) {
	if _, ok := d.Rows[element]; !ok {
		d.RowKeys = append(d.RowKeys, element)
	}
	d.Rows[element] = row
}

func (d *Derived) setPending(element, reason string) {
	if _, ok := d.Pending[element]; !ok {
		d.pendingOrder = append(d.pendingOrder, element)
	}
	d.Pending[element] = reason
}

// IsBody reports whether an element's body is still the placeholder.
func (d *Derived) IsBody(element string) bool {
	for _, b := range d.Bodies {
		if b == element {
			return true
		}
	}
	return false
}

// Facts are the D facts a skeleton depends on: the base constructors (nil is None), the base chain's member
// names and the D interfaces declaring `mixin template Defaults` (nil is None).
type Facts struct {
	Overloads [][]string
	Members   map[string]bool
	DDefaults map[string]bool
	// Methods are the D signatures the base chain and the implemented interfaces declare, by member name (nil is
	// unknown): an override or implementation takes their exact parameter and result types (baseSignature).
	Methods map[string][]DSig
	// Bases are each direct base's member signatures, its own bases' included, by the base's described symbol: a
	// member the type declares under a name a base also declares with other signatures is aliased back
	// (overloads.go).
	Bases map[string]map[string][]DSig
}

// Derive is skeletons.derive.
func Derive(item *Item, u *Universe, facts Facts, filled map[string][]string, strip bool) (*Derived, error) {
	decl, scope, typeID := item.Class, item.Scope, item.Type
	hand, hasHand := filled[HandKey(typeID)] // P4: the type's D-only members and engine hooks
	if hasHand {
		decl = withHand(decl, hand)
	}
	iface := decl.Kind == "interface"
	plan, ok := u.Plans[typeID]
	if !ok {
		plan = item.DefaultPlan
	}
	if plan == nil {
		return nil, Unsupportedf("the type has no port plan entry")
	}
	if decl.Kind != "class" && decl.Kind != "interface" {
		return nil, Unsupportedf("a Java %s", decl.Kind)
	}
	if iface {
		if k := plan.kind(); plan.Kind == nil || (k != "interface" && k != "abstract class") {
			return nil, Unsupportedf("plan kind %s for a Java %s", plan.KindText(), decl.Kind)
		}
	} else if plan.Kind == nil || !classKinds[*plan.Kind] {
		return nil, Unsupportedf("plan kind %s for a Java %s", plan.KindText(), decl.Kind)
	}
	if iface && *plan.Kind == "abstract class" {
		if len(JavaInterfaces(decl, scope)) > 0 {
			return nil, Unsupportedf("an interface ported as an abstract class (D-3) that extends interfaces")
		}
		iface = false // R3's deviation D-3: an interface implemented selectively is an abstract class
	}
	if !plan.erased() {
		return nil, Unsupportedf("templated storage")
	}
	typeParams := TypeParameterNames(str(decl.TypeParameters)) // R27: a D template
	if err := CheckAnnotations(decl.Annotations, "type"); err != nil {
		return nil, err
	}
	scope.Used = newUsed()
	typeRules := Rules{}
	baseName := func(java string) (string, error) {
		if stripped, _ := StripAnnotations(java); strings.Contains(stripped, "<") {
			return GenericBaseName(stripped, scope, typeRules)
		}
		return BaseName(java, scope)
	}
	var bases, baseSymbols []string // baseSymbols: each base's described symbol, as baseFacts keys Facts.Bases
	if str(decl.Superclass) != "" {
		b, err := baseName(*decl.Superclass)
		if err != nil {
			return nil, err
		}
		bases = append(bases, b)
		symbol := ""
		if parent := ParentOf(u, typeID); parent != "" {
			if row := MappedRow(u, parent); row != nil {
				symbol = describedSymbol(u, parent, row)
			}
		}
		baseSymbols = append(baseSymbols, symbol)
	}
	for _, i := range JavaInterfaces(decl, scope) {
		b, err := baseName(i)
		if err != nil {
			return nil, err
		}
		bases = append(bases, b)
		symbol := ""
		stripped, _ := StripAnnotations(i)
		if full, err := scope.Resolve(strings.SplitN(stripped, "<", 2)[0]); err == nil {
			if row := MappedRow(u, full); row != nil {
				symbol = describedSymbol(u, full, row)
			}
		}
		baseSymbols = append(baseSymbols, symbol)
	}
	ctx := &context{item: item, u: u, iface: iface, decl: decl, scope: scope, typeID: typeID,
		baseOverloads: facts.Overloads, baseMembers: facts.Members, throwable: Throwable(u, typeID),
		accessors: map[*Callable]Accessor{}, finalClass: has(decl.Modifiers, "final"),
		javaInterface: decl.Kind == "interface", dDefaults: facts.DDefaults, filled: filled, strip: strip,
		baseMethods: facts.Methods}
	ctx.elementMethods = elementBaseMethods(typeParams, bases, baseSymbols, facts.Methods, facts.Bases)
	if ctx.elementMethods != nil {
		ctx.elementParam = typeParams[0]
	}
	if !iface {
		for _, a := range AccessorsOf(decl) {
			ctx.accessors[a.Method] = a
		}
	}
	if ctx.filled == nil {
		ctx.filled = map[string][]string{}
	}
	if ctx.throwable && facts.Overloads == nil {
		if tables.Druntime(ParentOf(u, typeID)) == "" {
			return nil, Unsupportedf("a Throwable subclass whose D base constructors are unknown")
		}
		ctx.baseOverloads = [][]string{{"string msg", "string file = __FILE__", "ulong line = cast(ulong)__LINE__",
			"Throwable nextInChain = null"}}
	}
	if ctx.throwable {
		any := false
		for _, p := range ctx.baseOverloads {
			if FileLineAt(p) >= 0 {
				any = true
				break
			}
		}
		if !any {
			ctx.throwable = false
		}
	}
	d := &Derived{Rows: map[string]RowStatus{}, Pending: map[string]string{}}
	d.setRow(typeID, status(typeRules))
	d.TypeParams = typeParams
	names := FieldNames(decl)
	for _, f := range decl.Fields {
		if (has(f.Modifiers, "public") || has(f.Modifiers, "protected")) && has(f.Modifiers, "final") &&
			!has(f.Modifiers, "static") && !iface {
			for _, dd := range f.Declarators {
				names[dd.Name] = DName(dd.Name) + "_" // R24: the private field behind the accessor
			}
		}
	}
	fields, fieldMembers, fieldPending, computed, err := deriveFields(ctx, names)
	if err != nil {
		return nil, err
	}
	for _, p := range fieldPending {
		d.setPending(p.element, p.reason)
	}
	if u.Bodies != nil && !iface {
		ctx.generated = u.Bodies.derive(ctx, plan, names, fieldPending, computed)
	}
	var members []lined
	for _, m := range fieldMembers {
		d.setRow(m.element, m.row)
		d.setHead(m.element, m.head, m.row)
		if m.text != "" {
			members = append(members, lined{-1, m.text})
		}
	}
	if len(decl.Initializers) > 0 {
		computed = true
	}
	nestedMembers, hoisted := embedNested(item, decl, d) // R13
	members = append(members, nestedMembers...)
	constructors, stripped := 0, false
	ctorTexts := map[*Callable]string{}
	for _, ctor := range decl.Constructors {
		if len(decl.Constructors) == 1 && len(ctor.Parameters) == 0 && !computed && !iface &&
			has(ctor.Modifiers, "public") && !ctx.throwable {
			if b := py.JoinFields(str(ctor.Body)); b == "{ }" || b == "{}" || b == "{ super(); }" {
				d.setRow(typeID+"#<init>()", RowStatus{"ported", []string{}}) // D's implicit default constructor
				d.setHead(typeID+"#<init>()", "", RowStatus{"ported", []string{}})
				continue
			}
		}
		text, element, err := deriveConstructor(ctor, ctx, names, computed)
		if err != nil {
			u := AsUnsupported(err)
			if u == nil {
				return nil, err
			}
			d.setPending(typeID+"#"+ctorSignature(ctor), u.Msg)
			stripped = stripped || u.Kind == KindStripPending
			continue
		}
		if attrs, ok := plan.Methods[ctorSignature(ctor)]; ok {
			text.text = withCtorAttributes(text.text, attrs) // the plan's attributes for this constructor
		}
		constructors++
		d.setRow(element, text.row)
		d.setHead(element, text.head, text.declRow)
		members = append(members, lined{ctor.Line, text.text})
		ctorTexts[ctor] = text.text
		if text.pending {
			d.Bodies = append(d.Bodies, element)
		}
	}
	if ctx.throwable && ctx.baseOverloads != nil {
		overloads := r8NullOverloads(decl.Constructors, ctorTexts) // R8: `new X(msg, null)` picks the cause form
		for _, ctor := range decl.Constructors {
			if text, ok := overloads[ctor]; ok {
				members = append(members, lined{ctor.Line, text})
			}
		}
	}
	handCtors := hasHand && memberNamesOf(strings.Join(hand, "\n"))["this"]
	if computed && len(decl.Constructors) == 0 && !iface && !handCtors {
		element := typeID + "#<init>()"
		region, err := ctx.body(element, "    ")
		if err != nil {
			d.setPending(element, err.Error())
			stripped = true
		} else {
			members = append(members, lined{decl.Line, "this()\n{\n" + region + "}"})
			if _, ok := ctx.filled[element]; !ok {
				d.Bodies = append(d.Bodies, element) // field initializers or initializer blocks run here in Java
			}
		}
	}
	if stripped && constructors == 0 && !iface && !handCtors {
		members = append(members, lined{decl.Line, "@disable this();"})
	}
	var mixins []string
	if !ctx.javaInterface {
		names, err := ctx.defaultsOf(bases)
		if err != nil {
			return nil, err
		}
		for _, name := range names {
			mixins = append(mixins, "mixin "+name+".Defaults;")
		}
	}
	hasJavaObject := false
	declaredObject := map[string]bool{}
	overloads := map[string]int{}
	for _, method := range decl.Methods {
		overloads[DName(method.Name)]++
	}
	declaredMethods := map[string][][]string{}
	for _, method := range decl.Methods {
		element := typeID + "#" + Signature(method)
		m, err := deriveMethod(method, ctx, plan)
		if err != nil {
			u := AsUnsupported(err)
			if u == nil {
				return nil, err
			}
			d.setPending(element, u.Msg)
			continue
		}
		if _, ok := tables.R11Head(Signature(method)); ok {
			hasJavaObject = true
			declaredObject[Signature(method)] = true
		}
		d.setRow(element, m.row)
		d.setHead(element, m.head, m.declRow)
		members = append(members, lined{method.Line, m.text})
		if params, ok := declaredParams(m.text, DName(method.Name)); ok {
			// the bases are described instantiated over Object (describedSymbol), so the type's own parameters are
			// compared as Object
			for i := range params {
				params[i] = objectForParams(params[i], typeParams)
			}
			declaredMethods[DName(method.Name)] = append(declaredMethods[DName(method.Name)], params)
		}
		if m.pending {
			d.Bodies = append(d.Bodies, element)
		}
		// a private member template is invisible to the probe module; its callers instantiate it
		if n := memberTemplateArity(method, scope); n > 0 && overloads[DName(method.Name)] == 1 &&
			!has(method.Modifiers, "private") {
			d.probes = append(d.probes, probeMember{DName(method.Name), n})
		}
	}
	var modifiers []string
	for _, m := range []string{"abstract", "final"} {
		if has(decl.Modifiers, m) && !iface {
			modifiers = append(modifiers, m)
		}
	}
	if *plan.Kind == "final class" && !has(modifiers, "final") {
		modifiers = append(modifiers, "final")
	}
	name := DName(decl.Name)
	if item.Hoisted {
		name = lastPart(item.Symbol) // R13: hoisted out of a generic type's template under <Outer><Name>
	}
	kindWord := "class"
	if iface {
		kindWord = "interface"
	}
	if item.Outer != nil && !item.Hoisted && !iface && javaStatic(item.Outer.Class, decl) {
		modifiers = append([]string{"static"}, modifiers...) // R13: a static nested class
	}
	headParts := append(append(deprecation(decl.Annotations), modifiers...), kindWord,
		name+templateParameterList(typeParams))
	head := strings.Join(headParts, " ")
	if len(bases) > 0 {
		head += " : " + strings.Join(bases, ", ")
	}
	d.setHead(typeID, head, d.Rows[typeID])
	var blocks []string
	blocks = append(blocks, mixins...)
	// R11's mixin calls both equals and hashCode: with --strip-pending, a type that declares only one (the other
	// stripped) mixes it in only when a base declares the other.
	if hasJavaObject && (!strip || (declaredObject["equals(Object)"] || ctx.baseMembers["equals"]) &&
		(declaredObject["hashCode()"] || ctx.baseMembers["hashCode"])) {
		blocks = append(blocks, "mixin JavaObject;")
	}
	if len(fields) > 0 {
		blocks = append(blocks, strings.Join(fields, "\n"))
	}
	if u.Batch != nil { // a generated type: D would hide the bases' other overloads (overloads.go)
		if aliases := overloadAliases(declaredMethods, bases, baseSymbols, facts.Bases); len(aliases) > 0 {
			blocks = append(blocks, strings.Join(aliases, "\n"))
		}
	}
	sort.SliceStable(members, func(i, j int) bool { return members[i].line < members[j].line })
	for _, m := range members {
		blocks = append(blocks, m.text)
	}
	if len(ctx.defaults) > 0 {
		inner := make([]string, len(ctx.defaults))
		for i, b := range ctx.defaults {
			inner[i] = Indented("    "+b, "    ")
		}
		blocks = append(blocks, "/// R3: implementors mix the default methods in with `mixin "+name+".Defaults;`.\n"+
			"mixin template Defaults()\n{\n"+strings.Join(inner, "\n\n")+"\n}")
	}
	if hasHand {
		blocks = append(blocks, handText(typeID, hand))
	}
	pendingKeys := make([]string, 0, len(d.Pending))
	for k := range d.Pending {
		pendingKeys = append(pendingKeys, k)
	}
	sort.Strings(pendingKeys)
	for _, k := range pendingKeys {
		blocks = append(blocks, "// port:pending "+k+": "+d.Pending[k])
	}
	innerBlocks := make([]string, len(blocks))
	for i, b := range blocks {
		innerBlocks[i] = Indented("    "+b, "    ")
	}
	inner := strings.Join(innerBlocks, "\n\n")
	body := head + "\n{\n}"
	if inner != "" {
		body = head + "\n{\n" + inner + "\n}"
	}
	d.Text = LayOut(u.Root, joinLines(ddoc(decl.Javadoc, 0), []string{body}))
	d.Text += accessText(ctx) // R28
	if u.Bodies != nil {
		if item.Outer != nil {
			d.replays = u.Bodies.replays(ctx) // R13: written after the outermost type, where the runner finds them
		} else {
			d.Text += u.Bodies.replays(ctx)
		}
		u.Bodies.noteDeclared(item.Symbol, d)
	}
	for _, h := range hoisted {
		d.Text += "\n\n" + h // R13: a generic type's nested types, hoisted out of its template
	}
	mergeNested(item, d, scope.Used)
	if item.Outer == nil {
		d.Text += d.replays
		d.replays = ""
	}
	d.Name = name
	d.Imports = scope.Used.clone()
	return d, nil
}

// lined is a member's text and its Java line (-1 is None), for source order.
type lined struct {
	line int
	text string
}

// ---- small caches ----

var reCache sync.Map

// cachedRe compiles a Python pattern once.
func cachedRe(pattern string) *regexp.Regexp {
	if re, ok := reCache.Load(pattern); ok {
		return re.(*regexp.Regexp)
	}
	re := py.Re(pattern)
	reCache.Store(pattern, re)
	return re
}

// javaDefault is the initializer that gives a field Java's default value where D's .init differs: floating point is
// NaN and wchar is 0xFFFF in D, 0 in Java (JLS 4.12.5). Other types' .init already match (0, false, null), except
// D enums and structs, which Java would default to null and D can't.
func javaDefault(dtype string) string {
	switch dtype {
	case "float":
		return " = 0.0f"
	case "double":
		return " = 0.0"
	case "wchar":
		return " = 0"
	}
	return ""
}
