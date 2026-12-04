package porter

import (
	"strings"

	"flint/tools/porter/internal/ir"
)

// javaClassNames is CL70: every compiled class answers Java's getClass().getName() with the binary name javac gave
// it, as a `javaClassName_()` returning the literal: a keyword-escaped D name (Error_, Object_, Long_), C7's prefix
// map, a member class's `$` (CryptoPolicyParser$ParsingException) and a local or anonymous class's `$1` all come out
// as Java's, which no derivation from the D module and type name gives (oracle round 4: `new Error("m").toString()`
// printed java.lang.error.Error_). The root class Object_ declares it, a throwable over druntime's implements
// ThrowableMembers' (the runtime's JavaNamed), every other class overrides its base's. The runtime's javaNameOf reads
// it; a class the tree doesn't compile keeps the derivation. C14: the literal is the declaring class's only, so a
// subclass that doesn't override the member (a hand-written D class over a compiled one) answers null, and javaNameOf
// derives its name from its own D type. It returns the classes named.
func (l *library) javaClassNames() int {
	n := 0
	name := func(t *ir.Node) {
		if t.K != "Type" || t.DKind != "class" || t.JavaKind == "interface" || !strings.HasPrefix(t.Sym, "T:") {
			return
		}
		binary := strings.TrimPrefix(t.Sym, "T:")
		lambda := t.By == ir.DesugarName && strings.HasPrefix(t.DName, "Lambda") // B50's class (Outer$Lambda1$at)
		if lambda {
			// HotSpot's hidden class is Outer$$Lambda/0x<address>, which no build can know: the address is left out
			if i := strings.Index(binary, "$Lambda"); i >= 0 {
				binary = binary[:i] + "$$Lambda"
			}
		}
		for _, m := range t.Members {
			if m.K == "Method" && m.Name == "javaClassName_" {
				return
			}
		}
		var mods []string
		if binary != "java.lang.Object" {
			if sup := l.typeOfSig(t.Super); sup != nil && sup.lang == "" && sup.refused == "" || t.By == ir.DesugarName {
				// a lambda's (B50) or a local or anonymous class (B49) extends the root class or an adapter (CL56)
				mods = []string{"override"}
			} else if l.declaresJavaNamed(t) {
				mods = []string{"override"} // JavaThrowable's base JavaNamed declares it (CL81)
			} else {
				return // a base the tree doesn't compile, and no JavaThrowable: nothing to override
			}
		}
		t.Members = append(t.Members, &ir.Node{K: "Method", Role: "method", Name: "javaClassName_",
			DName: "javaClassName_", DType: "string", DMods: mods, Attrs: []string{"pure", "nothrow", "@nogc"},
			Implicit: true, By: "compile-library", Element: binary + "#getClass()@name",
			Body: &ir.Node{K: "Block", Kind: "lines", Implicit: true,
				Names: javaClassNameLines(binary)}})
		l.analysis.note("CL70", binary)
		n++
	}
	eachType(l.final, func(_ *ir.Unit, t *ir.Node) {
		name(t)
		for _, m := range t.Members {
			if m.K == "Method" && m.Body != nil {
				ir.Visit(m.Body, func(x *ir.Node) bool {
					if x.K == "Type" {
						name(x) // a local or anonymous class (B49)
					}
					return true
				})
			}
		}
	})
	return n
}

// declaresJavaNamed reports a class extending the runtime's JavaThrowable (CL62, CL81), whose base JavaNamed declares
// the member.
func (l *library) declaresJavaNamed(t *ir.Node) bool {
	for _, b := range t.Bases {
		if b == "JavaThrowable" {
			return true
		}
	}
	return false
}

// javaClassNameLines is CL70's javaClassName_ body for a class of the binary name: the literal for an object of exactly
// that class, null for one of a subclass that doesn't override it (C14).
func javaClassNameLines(binary string) []string {
	return []string{
		"if (typeid(this) !is typeid(typeof(this)))",
		"    return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)",
		"return \"" + binary + "\"; // Java's getClass().getName()"}
}
