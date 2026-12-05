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
	errorT := g9Type("Error_", "class", nil, []string{"JavaThrowable"})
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
		errorT:    {"java.lang.Error", "override"}, // JavaThrowable's base JavaNamed declares it (CL81)
		parser:    {"javax.crypto.CryptoPolicyParser", "override"},
		nested:    {"javax.crypto.CryptoPolicyParser$ParsingException", "override"},
		anonymous: {"java.net.URLClassLoader$6", "override"},
		lambda:    {"javax.net.ssl.KeyManagerFactory$$Lambda", "override"},
	}
	for t0, w := range want {
		m := t0.Members[len(t0.Members)-1]
		if m.Name != "javaClassName_" || len(m.Body.Names) != 3 || !strings.HasPrefix(m.Body.Names[2], `return "`+w[0]+`";`) ||
			m.Body.Names[0] != "if (typeid(this) !is typeid(typeof(this)))" ||
			strings.Join(m.DMods, " ") != w[1] {
			t.Errorf("%s: %v %v", t0.Sym, m.Body.Names, m.DMods)
		}
	}
	if l.javaClassNames() != 0 {
		t.Fatal("named twice")
	}
}

// The runtime's javaNameOf reads a compiled class's binary name, a compiled throwable's through JavaNamed, and
// derives one for any other class, a keyword's _ stripped. C14: a hand-written subclass of a compiled class (a
// throwable, a nested throwable, the root class) that doesn't override javaClassName_ gets its own name, not its base's.
func TestJavaNameOfRunsInD(t *testing.T) {
	// CL90 (Q14): a hand class's name maps its D root back by R1 (library.json's javaRoots), so a hand Spring
	// exception over a compiled one prints org.springframework..., Flint's own runtime keeps its D name, and D's roots
	// are java.lang's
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
	member := func(override, binary string) string {
		text := "    " + override + "string javaClassName_() pure nothrow @nogc\n    {\n"
		for _, line := range javaClassNameLines(binary) {
			text += "        " + line + "\n"
		}
		return text + "    }\n"
	}
	files := map[string]string{
		"t/internal/names.d": namesText("t.internal.", "t.", "t.java.lang.object", "Object_"),
		"t/java/lang/object.d": "module t.java.lang.object;\n@safe:\nclass Object_\n{\n" +
			member("", "java.lang.Object") + "}\n",
		"t/java/lang/error.d": "module t.java.lang.error;\nimport t.internal.names : JavaNamed;\n@safe:\n" +
			"class Error_ : JavaNamed\n{\n    this() pure nothrow @nogc\n    {\n        super(\"m\");\n    }\n" +
			member("override ", "java.lang.Error") + "}\n" +
			"class Parsing : Error_\n{\n" + member("override ", "javax.crypto.CryptoPolicyParser$ParsingException") +
			"}\n",
		"t/java/lang/long_.d": "module t.java.lang.long_;\n@safe:\nclass Long_\n{\n}\n",
		// C14: hand-written D classes over compiled ones, which don't override javaClassName_: a subclass of a compiled
		// throwable, of a compiled nested throwable, and a hand nested class; and a hand subclass of the root class
		"flint/java/util/nosuchelementexception.d": "module flint.java.util.nosuchelementexception;\n" +
			"import t.java.lang.error : Error_;\n@safe:\nclass NoSuchElementException : Error_\n{\n}\n",
		"flint/java/util/outer.d": "module flint.java.util.outer;\nimport t.java.lang.error : Parsing;\n@safe:\n" +
			"class Outer\n{\n    static class Broken : Parsing\n    {\n    }\n}\n",
		"flint/java/util/concurrent/cancellationexception.d": "module flint.java.util.concurrent.cancellationexception;\n" +
			"import t.java.lang.error : Parsing;\n@safe:\nclass CancellationException : Parsing\n{\n}\n",
		"flint/java/util/optional.d": "module flint.java.util.optional;\nimport t.java.lang.object : Object_;\n@safe:\n" +
			"class Optional : Object_\n{\n}\n",
		"t/use.d": "module t.use;\nimport t.internal.names : javaClassName, javaNameOf;\nimport t.java.lang.error : Error_, Parsing;\n" +
			"import t.java.lang.long_ : Long_;\nimport t.java.lang.object : Object_;\n" +
			"import flint.java.util.nosuchelementexception : NoSuchElementException;\n" +
			"import flint.java.util.outer : Outer;\n" +
			"import flint.java.util.concurrent.cancellationexception : CancellationException;\n" +
			"import flint.java.util.optional : Optional;\nimport flint.web.servlet.resource : NoResourceFoundException;\n" +
			"@safe unittest\n{\n" +
			"    assert(javaNameOf(new Error_) == \"java.lang.Error\");\n" +
			"    assert(javaNameOf(new Parsing) == \"javax.crypto.CryptoPolicyParser$ParsingException\");\n" +
			"    assert(javaNameOf(new Object_) == \"java.lang.Object\");\n" +
			"    assert(javaNameOf(new Long_) == \"java.lang.Long\");\n" +
			"    assert(javaNameOf(new NoSuchElementException) == \"java.util.NoSuchElementException\");\n" +
			"    assert(javaNameOf(new CancellationException) == \"java.util.concurrent.CancellationException\");\n" +
			"    // a hand nested class: Java's binary name derived from its D name (its own, never its compiled base's)\n" +
			"    assert(javaNameOf(new Outer.Broken) == \"java.util.Outer$Broken\");\n" +
			"    assert(javaNameOf(new Optional) == \"java.util.Optional\");\n" +
			"    // the compiled member answers only for its own class\n" +
			"    assert((new NoSuchElementException).javaClassName_() is null);\n" +
			"    assert((new Error_).javaClassName_() == \"java.lang.Error\");\n" +
			"    assert(javaNameOf(new NoResourceFoundException) ==\n" +
			"        \"org.springframework.web.servlet.resource.NoResourceFoundException\");\n" +
			"    assert(javaClassName(\"flint.jackson.databind.exc.InvalidFormatException\") ==\n" +
			"        \"com.fasterxml.jackson.databind.exc.InvalidFormatException\");\n" +
			"    assert(javaClassName(\"flint.slf4j.helpers.Reporter\") == \"org.slf4j.helpers.Reporter\");\n" +
			"    assert(javaClassName(\"flint.jakarta.servlet.ServletException\") == \"jakarta.servlet.ServletException\");\n" +
			"    assert(javaClassName(\"flint.transaction.interceptor.Outer.NestedException\") ==\n" +
			"        \"org.springframework.transaction.interceptor.Outer$NestedException\");\n" +
			"    assert(javaClassName(\"flint.engine.servlet.ServletEngineException\") ==\n" +
			"        \"flint.engine.servlet.ServletEngineException\");\n" +
			"    assert(javaClassName(\"com.example.restservice.GreetingController\") ==\n" +
			"        \"com.example.restservice.GreetingController\");\n" +
			"    assert(javaClassName(\"object.Exception\") == \"java.lang.Exception\");\n" +
			"    // compile-names4: slf4j-api's and java-nio-charset's tests print a druntime Exception as Java does\n" +
			"    assert(javaNameOf(new Exception(\"io\")) == \"java.lang.Exception\");\n" +
			"    assert(javaClassName(\"flint.slf4j.helpers.messageformatter.MessageFormatter\") ==\n" +
			"        \"org.slf4j.helpers.MessageFormatter\");\n" +
			"    assert(javaClassName(\"flint.java.nio.charset.codermalfunctionerror.CoderMalfunctionError\") ==\n" +
			"        \"java.nio.charset.CoderMalfunctionError\");\n" +
			"    assert(javaClassName(\"t.java.io.ioexception.IOException\") == \"java.io.IOException\");\n}\n",
		"flint/web/servlet/resource/package.d": "module flint.web.servlet.resource;\nimport t.java.lang.error : Error_;\n" +
			"@safe:\nclass NoResourceFoundException : Error_\n{\n}\n",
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
