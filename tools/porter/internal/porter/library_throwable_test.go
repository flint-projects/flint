// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"flint/tools/porter/internal/ir"
)

// CL81: an override of JavaThrowable's getMessage, getLocalizedMessage or getCause carries the root's attributes (and
// `override`: the root isn't a corpus class); one whose body may throw runs inside the nothrow bridge; one that can't
// meet another attribute is refused, with the attributes it misses, and a body javac resolved to it becomes a stub.
func TestThrowableOverridesMeetTheRootsAttributes(t *testing.T) {
	thr := g9Type("Throwable", "class", nil, nil)
	thr.Sym = "T:java.lang.Throwable"
	ok := g9Method("Fine", "getMessage", "string")
	ok.Body = &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "Return", X: &ir.Node{K: "Lit", T: "Ljava/lang/String;",
		C: ir.StringConst("m")}}}}
	fine := g9Type("Fine", "class", nil, []string{"JavaThrowable"}, ok)
	fine.Super = "Ljava/lang/Throwable;"
	bad := g9Method("Throws", "getCause", "Throwable")
	bad.Body = &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "Throw", X: &ir.Node{K: "Lit", T: "N"}}}}
	throws := g9Type("Throws", "class", nil, []string{"JavaThrowable"}, bad)
	throws.Super = "Ljava/lang/Throwable;"
	stubbed := g9Method("Stubbed", "getCause", "Throwable")
	stubbed.Body = stubBody("a refusal")
	stubT := g9Type("Stubbed", "class", nil, []string{"JavaThrowable"}, stubbed)
	stubT.Super = "Ljava/lang/Throwable;"
	call := &ir.Node{K: "Call", Sym: stubbed.Sym}
	user := g9Method("User", "use", "void")
	user.Body = &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "ExprStmt", X: call}}}
	userT := g9Type("User", "class", nil, nil, user)
	l := g9Library(thr, fine, throws, stubT, userT)
	l.types["java.lang.Throwable"].lang = "Throwable"
	for _, tm := range [][2]*ir.Node{{fine, ok}, {throws, bad}, {userT, user}} {
		l.census.compiled(tm[0], tm[1])
	}
	l.stubs[stubbed] = "a refusal"
	l.census.stubbed(stubT, stubbed, "a refusal")
	refused, bridged := l.throwableOverrides(nil)
	if len(refused) != 1 || refused[stubbed.Element] != "pure nothrow" {
		t.Fatalf("refused %v", refused)
	}
	if len(bridged) != 1 || bridged[bad.Element] != "nothrow" || bad.Facts[NothrowBridgeFact] == "" ||
		strings.Join(bad.Attrs, " ") != "pure nothrow" {
		t.Fatalf("bridged %v %v", bridged, bad.Attrs)
	}
	if strings.Join(ok.Attrs, " ") != "nothrow" || !hasWord(ok.DMods, "override") || ok.Facts[rootAttrsFact] == "" {
		t.Fatalf("accepted override: %v %v", ok.Attrs, ok.DMods)
	}
	if m := stubT.Members[0]; m.K != "Refused" || !strings.Contains(m.Why, "CL81") {
		t.Fatalf("refused override: %+v", m)
	}
	text, _ := (&Printer{Library: true}).method(bad, throws, nil)
	if !strings.Contains(text, "    try\n    {\n") || !strings.Contains(text, "catch (Exception e)\n        throw javaNothrowEscape(e);") {
		t.Fatalf("bridge:\n%s", text)
	}
	if user.Body.Kind != "stub" || !strings.Contains(l.stubs[user], "CL81") {
		t.Fatalf("its caller: %q", l.stubs[user])
	}
	if g9Noted(l, "CL81") != 2 {
		t.Fatal("no finding")
	}
}

// CL81's runtime runs on DMD and LDC: JavaThrowable's members are ordinary virtuals (no interface), its cause and
// suppressed list follow Java's (initCause once; a null cause given counts as given; suppression off), a druntime
// throwable answers the dispatch from its msg, and the attributed members are callable from pure nothrow code. The
// object is Exception's plus two references (CL82's throw-site size).
func TestJavaThrowableRunsInD(t *testing.T) {
	var compilers []string
	for _, c := range []string{"dmd", "ldc2"} {
		if _, err := exec.LookPath(c); err == nil {
			compilers = append(compilers, c)
		}
	}
	if len(compilers) == 0 {
		t.Skip("neither dmd nor ldc2 is on PATH")
	}
	dir := t.TempDir()
	exc := func(name string) string {
		return "module t.java.lang." + strings.ToLower(name) + ";\nimport t.internal.throwables : JavaThrowable;\n@safe:\n" +
			"class " + name + " : JavaThrowable\n{\n    this(string m, Throwable cause = null) pure nothrow @nogc\n    {\n" +
			"        super(m);\n    }\n}\n"
	}
	files := map[string]string{
		"t/internal/names.d":   namesText("t.internal.", "t.", "t.java.lang.object", "Object_"),
		"t/java/lang/object.d": "module t.java.lang.object;\n@safe:\nclass Object_\n{\n    string javaClassName_() pure nothrow @nogc\n    {\n        return null;\n    }\n}\n",
		"t/internal/throwables.d": throwablesText("t.internal.") + throwableMembersText(
			[2]string{"t.java.lang.illegalstateexception", "IllegalStateException"},
			[2]string{"t.java.lang.illegalargumentexception", "IllegalArgumentException"},
			[2]string{"t.java.lang.nullpointerexception", "NullPointerException"}),
		"t/java/lang/illegalstateexception.d":    exc("IllegalStateException"),
		"t/java/lang/illegalargumentexception.d": exc("IllegalArgumentException"),
		"t/java/lang/nullpointerexception.d":     exc("NullPointerException"),
		"t/use.d": "module t.use;\nimport t.internal.throwables;\nimport t.java.lang.illegalstateexception;\n@safe:\n" +
			"class Root : JavaThrowable\n{\n    this(string m) pure nothrow @nogc\n    {\n        super(m);\n    }\n\n" +
			"    this(string m, Throwable cause) pure nothrow @nogc\n    {\n        super(m, null, 0, cause);\n" +
			"        takeCause_();\n    }\n\n    this(bool suppress) pure nothrow\n    {\n        super(null);\n" +
			"        setSuppression_(suppress, true);\n    }\n}\n\n" +
			"string message(Throwable t) nothrow\n{\n    return javaGetMessage(t);\n}\n\n" +
			"Throwable cause(Throwable t) pure nothrow\n{\n    return javaGetCause(t);\n}\n\n" +
			"class Bridged : JavaThrowable\n{\n    this() pure nothrow @nogc\n    {\n        super(null);\n    }\n\n" +
			"    override string getMessage()\n    {\n        try\n        {\n            throw new Exception(\"java\");\n        }\n" +
			"        catch (Exception e)\n            throw javaNothrowEscape(e);\n    }\n}\n\n" +
			"unittest\n{\n    auto a = new Root(\"a\");\n    assert(message(a) == \"a\" && cause(a) is null);\n" +
			"    auto c = new Root(\"c\");\n    assert(a.initCause(c) is a && a.getCause() is c);\n" +
			"    try\n    {\n        a.initCause(null);\n        assert(0);\n    }\n    catch (IllegalStateException)\n    {\n    }\n" +
			"    auto n = new Root(\"n\", null);\n    assert(n.getCause() is null);\n" +
			"    try\n    {\n        n.initCause(c);\n        assert(0);\n    }\n    catch (IllegalStateException)\n    {\n    }\n" +
			"    auto w = new Root(\"w\", c);\n    assert(w.getCause() is c && (cast(Throwable) w).next is null);\n" +
			"    assert(a.getSuppressed() is null);\n    a.addSuppressed(c);\n    a.addSuppressed(c);\n" +
			"    assert(a.getSuppressed().length == 2);\n    auto off = new Root(false);\n    off.addSuppressed(c);\n" +
			"    assert(off.getSuppressed().length == 0);\n    auto d = new Exception(\"druntime\");\n" +
			"    assert(message(d) == \"druntime\" && cause(d) is null);\n" +

			"    enum base = (__traits(classInstanceSize, Exception) + 7) / 8 * 8;\n" +
			"    static assert(__traits(classInstanceSize, JavaThrowable) == base + 16);\n" +
			"    static assert(!is(JavaThrowable == interface) && __traits(getVirtualMethods, JavaThrowable, \"getMessage\").length == 1);\n}\n\n" +
			"@system unittest\n{\n    // a bridged override's exception reaches the caller inside JavaNothrowEscape, a D Error\n" +
			"    try\n    {\n        message(new Bridged);\n        assert(0);\n    }\n" +
			"    catch (JavaNothrowEscape e)\n        assert(e.thrown.msg == \"java\" && e.msg == \"java\");\n}\n",
	}
	for path, text := range files {
		if err := os.MkdirAll(filepath.Join(dir, filepath.Dir(path)), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, path), []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	for _, c := range compilers {
		cmd := exec.Command(c, "-I.", "-i", "-preview=dip1000", "-unittest", "-main", "-run", "t/use.d")
		cmd.Dir = dir
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Errorf("%s: %v\n%s", c, err, out)
		}
	}
}
