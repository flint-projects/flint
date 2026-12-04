package porter

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"flint/tools/porter/internal/ir"
)

// CL70 (oracle round 4): getClass().getName() is javac's binary name, never one derived from the D spelling: a
// keyword-escaped class (Error_), a member class's $, an anonymous class's $1, a lambda's $$Lambda, and a C7 module.
func TestJavaClassNamesAreJavacsBinaryNames(t *testing.T) {
	object := g9Type("Object_", "class", nil, nil)
	object.Sym = "T:java.lang.Object"
	throwable := g9Type("Throwable", "class", nil, nil)
	throwable.Sym = "T:java.lang.Throwable"
	errorT := g9Type("Error_", "class", nil, []string{"Exception", "ThrowableMembers"})
	errorT.Sym, errorT.Super = "T:java.lang.Error", "Ljava/lang/Throwable;"
	parser := g9Type("CryptoPolicyParser", "class", nil, nil)
	parser.Sym, parser.Super = "T:javax.crypto.CryptoPolicyParser", "Ljava/lang/Object;"
	nested := g9Type("ParsingException", "class", nil, []string{"GeneralSecurityException"})
	nested.Sym, nested.Super = "T:javax.crypto.CryptoPolicyParser$ParsingException", "Ljava/lang/Error;"
	parser.Members = append(parser.Members, nested)
	anonymous := &ir.Node{K: "Type", Sym: "T:java.net.URLClassLoader$6", DKind: "class", JavaKind: "class",
		DName: "Anonymous1", By: ir.DesugarName}
	lambda := &ir.Node{K: "Type", Sym: "T:javax.net.ssl.KeyManagerFactory$Lambda1$1234", DKind: "class",
		JavaKind: "class", DName: "Lambda1", By: ir.DesugarName}
	use := g9Method("CryptoPolicyParser", "use", "void")
	use.Body = &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "Expr", X: &ir.Node{K: "New", Decl: anonymous}},
		{K: "Expr", X: &ir.Node{K: "New", Decl: lambda}}}}
	parser.Members = append(parser.Members, use)
	l := g9Library(object, throwable, errorT, parser)
	l.types["java.lang.Throwable"].lang = "Throwable"
	if n := l.javaClassNames(); n != 6 || g9Noted(l, "CL70") != 6 {
		t.Fatalf("%d classes named", n)
	}
	want := map[*ir.Node][2]string{
		object:    {"java.lang.Object", ""},
		errorT:    {"java.lang.Error", ""}, // implements ThrowableMembers' JavaNamed member
		parser:    {"javax.crypto.CryptoPolicyParser", "override"},
		nested:    {"javax.crypto.CryptoPolicyParser$ParsingException", "override"},
		anonymous: {"java.net.URLClassLoader$6", "override"},
		lambda:    {"javax.net.ssl.KeyManagerFactory$$Lambda", "override"},
	}
	for t0, w := range want {
		m := t0.Members[len(t0.Members)-1]
		if m.Name != "javaClassName_" || !strings.HasPrefix(m.Body.Names[0], `return "`+w[0]+`";`) ||
			strings.Join(m.DMods, " ") != w[1] {
			t.Errorf("%s: %v %v", t0.Sym, m.Body.Names, m.DMods)
		}
	}
	if l.javaClassNames() != 0 {
		t.Fatal("named twice")
	}
}

// The runtime's javaNameOf reads a compiled class's binary name, a compiled throwable's through JavaNamed, and
// derives one for any other class, a keyword's _ stripped.
func TestJavaNameOfRunsInD(t *testing.T) {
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
	files := map[string]string{
		"t/internal/names.d": namesText("t.internal.", "t.", "t.java.lang.object", "Object_"),
		"t/java/lang/object.d": "module t.java.lang.object;\n@safe:\nclass Object_\n{\n" +
			"    string javaClassName_() pure nothrow @nogc\n    {\n        return \"java.lang.Object\";\n    }\n}\n",
		"t/java/lang/error.d": "module t.java.lang.error;\nimport t.internal.names : JavaNamed;\n@safe:\n" +
			"class Error_ : Exception, JavaNamed\n{\n    this() pure nothrow @nogc\n    {\n        super(\"m\");\n    }\n" +
			"    string javaClassName_() pure nothrow @nogc\n    {\n        return \"java.lang.Error\";\n    }\n}\n" +
			"class Parsing : Error_\n{\n    override string javaClassName_() pure nothrow @nogc\n    {\n" +
			"        return \"javax.crypto.CryptoPolicyParser$ParsingException\";\n    }\n}\n",
		"t/java/lang/long_.d": "module t.java.lang.long_;\n@safe:\nclass Long_\n{\n}\n",
		"t/use.d": "module t.use;\nimport t.internal.names : javaNameOf;\nimport t.java.lang.error : Error_, Parsing;\n" +
			"import t.java.lang.long_ : Long_;\nimport t.java.lang.object : Object_;\n@safe unittest\n{\n" +
			"    assert(javaNameOf(new Error_) == \"java.lang.Error\");\n" +
			"    assert(javaNameOf(new Parsing) == \"javax.crypto.CryptoPolicyParser$ParsingException\");\n" +
			"    assert(javaNameOf(new Object_) == \"java.lang.Object\");\n" +
			"    assert(javaNameOf(new Long_) == \"java.lang.Long\");\n}\n",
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
		cmd := exec.Command(c, "-I.", "-i", "-unittest", "-main", "-run", "t/use.d")
		cmd.Dir = dir
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Errorf("%s: %v\n%s", c, err, out)
		}
	}
}

// C12: a region the writer edits after printing (CL48's body-scoped imports) carries the gate's digest of its final
// body.
func TestRedigestRegionsMatchesTheGate(t *testing.T) {
	body := "class A\n{\n    void f()\n    {\n        return;\n    }\n}\n"
	region := Marker + LibraryGenerator + " openjdk@21 a.A sha256:" + Sha256(DigestText(body)) + "\n" + body + End + "\n"
	edited := strings.Replace(region, "    {\n        return;", "    {\n        import a.b : C;\n        return;", 1)
	fixed := RedigestRegions(edited)
	regions, err := Regions(fixed)
	if err != nil || len(regions) != 1 || Sha256(DigestText(regions[0].Body)) != regions[0].Hex || fixed == edited {
		t.Fatalf("%v %+v", err, regions)
	}
	if RedigestRegions(region) != region {
		t.Fatal("an unedited region changed")
	}
}
