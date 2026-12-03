// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/py"
)

// The trivial lowering (ADR-037 Phase B, B8's measurement bridge). Until B1 loads the whole corpus from jtree and B3
// lowers its declarations, the printer and settle have no stage-L corpus of the JDK's size to run on. TrivialLower
// gives them one from the porter's own reading of a type (Item): the declarations' D names and types through the
// existing rule functions (DType, BaseName), Java's visibility, and every body as an unwritten `port:body` region.
// It applies none of R3's defaults, R8, R11, R24, R27's member templates, B33 or the body translator, and it reads no
// base facts, so it is not the emitter's output: it is the emitter's shape at the emitter's scale, for timing. B3's
// `members` pass replaces it.

// BridgePass is the pass name the trivial lowering stamps on its nodes.
const BridgePass = "bridge"

// TrivialLower lowers a batch item's declarations to stage L.
func (p *Porter) TrivialLower(item *Item) (*ir.Unit, error) {
	decl, scope := item.Class, item.Scope
	if decl == nil || (decl.Kind != "class" && decl.Kind != "interface") {
		return nil, Unsupportedf("a Java %s", item.Kind)
	}
	scope.Used = newUsed()
	iface := decl.Kind == "interface"
	t := &ir.Node{K: "Type", Sym: "T:" + item.Type, JavaKind: decl.Kind, Nesting: "top", By: BridgePass,
		Implicit: true, Element: item.Type, DName: DName(decl.Name), DKind: "class",
		Doc: ddocText(decl.Javadoc)}
	if iface {
		t.DKind = "interface"
	}
	for _, m := range []string{"abstract", "final"} {
		if has(decl.Modifiers, m) && !iface {
			t.DMods = append(t.DMods, m)
		}
	}
	for _, name := range TypeParameterNames(str(decl.TypeParameters)) {
		t.TypeParams = append(t.TypeParams, &ir.Node{K: "TypeParam", Sym: "V:T:" + item.Type + "/" + name, Name: name})
	}
	rules := Rules{}
	base := func(java string) (string, error) {
		if stripped, _ := StripAnnotations(java); strings.Contains(stripped, "<") {
			return GenericBaseName(stripped, scope, rules)
		}
		return BaseName(java, scope)
	}
	if str(decl.Superclass) != "" {
		b, err := base(*decl.Superclass)
		if err != nil {
			return nil, err
		}
		t.Bases = append(t.Bases, b)
	}
	for _, i := range JavaInterfaces(decl, scope) {
		b, err := base(i)
		if err != nil {
			return nil, err
		}
		t.Bases = append(t.Bases, b)
	}
	refuse := func(element string, err error) error {
		if AsUnsupported(err) == nil {
			return err
		}
		t.Members = append(t.Members, &ir.Node{K: "Refused", Form: "member", Element: element, Why: err.Error()})
		return nil
	}
	for _, f := range decl.Fields {
		for _, d := range f.Declarators {
			element := item.Type + "#" + d.Name
			dtype, err := DType(str(f.Type)+str(d.Dimensions), false, scope, Rules{}, false, true)
			if err != nil {
				if err := refuse(element, err); err != nil {
					return nil, err
				}
				continue
			}
			field := &ir.Node{K: "Field", Sym: "F:" + item.Type + "." + d.Name, Type: "?", DName: DName(d.Name),
				DType: dtype, DMods: bridgeMods(f.Modifiers, iface)}
			if !has(f.Modifiers, "private") {
				field.Element, field.Doc = element, ddocText(f.Javadoc)
			}
			t.Members = append(t.Members, field)
		}
	}
	callable := func(c *Callable, ctor bool) error {
		sig := Signature(c)
		if ctor {
			sig = ctorSignature(c)
		}
		element := item.Type + "#" + sig
		if has(c.Modifiers, "native") {
			return refuse(element, Unsupportedf("a native method"))
		}
		params, err := parametersOf(c, scope, Rules{}, false)
		if err != nil {
			return refuse(element, err)
		}
		m := &ir.Node{K: "Method", Sym: "M:" + item.Type + "." + sig, Role: "method", Element: element,
			Doc: ddocText(c.Javadoc), DMods: bridgeMods(c.Modifiers, iface), Mods: c.Modifiers}
		if ctor {
			m.Role, m.DMods = "ctor", bridgeMods(c.Modifiers, false)
		} else {
			m.DName, m.DType = DName(c.Name), "void"
			if str(c.Type) != "void" {
				if m.DType, err = DType(str(c.Type)+str(c.Dimensions), false, scope, Rules{}, false, true); err != nil {
					return refuse(element, err)
				}
			}
			if has(c.Modifiers, "abstract") && !iface {
				m.DMods = append(m.DMods, "abstract")
			}
		}
		for i, text := range params {
			cut := strings.LastIndex(text, " ")
			m.Params = append(m.Params, &ir.Node{K: "Param", Local: "L" + strconv.Itoa(i+1), Name: text[cut+1:],
				Type: "?", DType: text[:cut], DName: text[cut+1:]})
		}
		if str(c.Body) != "" {
			text := PlaceholderStatement(element)
			m.Body = &ir.Node{K: "HandBlock", Kind: "body", Text: text, Digest: Sha256(text)}
		}
		t.Members = append(t.Members, m)
		return nil
	}
	for _, c := range decl.Constructors {
		if err := callable(c, true); err != nil {
			return nil, err
		}
	}
	for _, m := range decl.Methods {
		if err := callable(m, false); err != nil {
			return nil, err
		}
	}
	for _, nested := range decl.Types {
		t.Members = append(t.Members, &ir.Node{K: "Refused", Form: "type", Element: item.Type + "." + nested.Name,
			Why: "a nested " + nested.Kind + " (R13)"})
	}
	for _, name := range scope.Used.Keys {
		t.Imports = append(t.Imports, name+"="+scope.Used.M[name])
	}
	sort.Strings(t.Imports)
	u := &ir.Unit{Schema: ir.Schema, Name: item.Type, Source: str(p.U.Types[item.Type].T.File),
		Package: item.Package, Decls: []*ir.Node{t}, DModule: item.Module, Upstream: item.Project + "@" + item.Tag,
		Leaf: item.JDK}
	if entry, err := p.LicenceOf(item.Project, item.Tag); err == nil {
		u.LicenceLine, _ = LicenceLine(entry)
	}
	if source, _, err := p.U.Source(item.Project, item.Tag, item.Type); err == nil {
		if java, err := py.ReadText(source); err == nil {
			u.Licence = LicenceHeader(java)
		}
	}
	return u, nil
}

// bridgeMods are a member's D words from its Java modifiers: the visibility D needs written, and static.
func bridgeMods(modifiers []string, iface bool) []string {
	var out []string
	if v := visibilityOf(modifiers, iface); v != "public" {
		out = append(out, v)
	}
	if has(modifiers, "static") {
		out = append(out, "static")
	}
	return out
}

// ddocText is a Javadoc comment as the text ddoc wraps.
func ddocText(javadoc *string) string {
	return ddocTagRe.ReplaceAllString(DocText(javadoc), "")
}
