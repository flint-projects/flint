package porter

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"flint/tools/porter/internal/ir"
)

// M4 (CL68, CL69): Thread.currentThread()'s binding casts the engine's Object back to the compiled Thread, and the
// tree's Thread registers the factory that attaches a logical thread's object.
func TestCurrentThreadBindingAndFactory(t *testing.T) {
	ctor := func(el string) *ir.Node {
		return &ir.Node{K: "Method", Role: "ctor", Element: el, Body: &ir.Node{K: "Block"}}
	}
	thread := g9Type("Thread", "class", nil, nil, ctor(threadPlatformCtor))
	thread.Sym, thread.DName = "T:java.lang.Thread", "Thread"
	group := g9Type("ThreadGroup", "class", nil, nil, ctor(threadGroupSystem), ctor(threadGroupChild))
	group.Sym, group.DName = "T:java.lang.ThreadGroup", "ThreadGroup"
	l := g9Library(thread, group)
	b := &Binding{D: "currentJavaThread", Module: "flint.engine.reactor.javathread",
		Result: json.RawMessage(`{"cast": "java.lang.Thread", "note": "M4"}`)}
	if err := b.compile(); err != nil || b.Waits != bindingResultWaits {
		t.Fatalf("compile: %v, waits %q", err, b.Waits)
	}
	l.u = &Universe{Bindings: map[string]*Binding{"java.lang.Thread#currentThread()": b}}
	l.calls.st = l.final
	l.calls.texts = map[string]string{"flint.engine.reactor.javathread": "Object currentJavaThread()\n{\n}\n"}
	f, r := l.calls.bound(group, "java.lang.Thread#currentThread()", "()Ljava/lang/Thread;")
	if r != nil || f == nil || f.Template != "(cast(Thread) currentJavaThread())" ||
		!hasWord(f.Imports, "Thread=flint.jdk.a.thread.Thread") {
		t.Fatalf("binding: %+v %+v", f, r)
	}
	if !l.javaThreadFactory() || g9Noted(l, "CL69") != 1 {
		t.Fatal("no factory")
	}
	var register, factory, attach *ir.Node
	for _, m := range thread.Members {
		switch {
		case m.K == "Init" && m.Kind == "shared":
			register = m
		case m.Name == "attachJavaThread_":
			factory = m
		case strings.HasSuffix(m.Element, "@attach"):
			attach = m
		}
	}
	if register == nil || factory == nil || attach == nil {
		t.Fatalf("members %v %v %v", register, factory, attach)
	}
	if text, _ := (&Printer{}).member(register, thread, 4, nil); !strings.HasPrefix(text, "shared static this()") ||
		!strings.Contains(text, "registerJavaThreadFactory(&attachJavaThread_);") {
		t.Fatalf("registration:\n%s", text)
	}
	// the constructor adopts the object before Thread's platform constructor asks currentThread()
	if attach.Body.Names[1] != "adoptCurrentJavaThread(this); // HotSpot attaches the object before its constructor runs" ||
		!strings.HasPrefix(attach.Body.Names[2], "this(group, name, 0, null, 0, null);") {
		t.Fatalf("attach: %v", attach.Body.Names)
	}
	// without ThreadGroup's package constructor nothing is added
	l2 := g9Library(func() *ir.Node {
		n := g9Type("Thread", "class", nil, nil, ctor(threadPlatformCtor))
		n.Sym = "T:java.lang.Thread"
		return n
	}(), func() *ir.Node {
		n := g9Type("ThreadGroup", "class", nil, nil, ctor(threadGroupSystem))
		n.Sym = "T:java.lang.ThreadGroup"
		return n
	}())
	l2.u, l2.calls.texts, l2.calls.st = l.u, l.calls.texts, l2.final
	if l2.javaThreadFactory() {
		t.Fatal("a factory over an undeclared constructor")
	}
}

// M3: library.json's engine type spells jdk.internal.misc.InternalLock as the runtime locks module's class, which
// is never made; its members on the null field throw Java's NullPointerException.
func TestInternalLockIsTheRuntimesNeverMadeLock(t *testing.T) {
	l := g9Library(g9Type("Object_", "class", nil, nil))
	in := &libraryInputs{l: l, cache: map[string]*ir.TypeInfo{}}
	if info := in.Type("jdk.internal.misc.InternalLock"); info == nil || info.D != "flint.jdk.internal.locks.InternalLock" {
		t.Fatalf("type info %+v", info)
	}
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
		"t/internal/locks.d": locksText("t.internal.", "t.object", "Object_"),
		"t/object.d":         "module t.object;\n@safe:\nclass Object_\n{\n}\n",
		"t/internal/nullcheck.d": "module t.internal.nullcheck;\n@safe:\nclass NPE : Exception\n{\n    this() pure nothrow " +
			"@nogc\n    {\n        super(\"npe\");\n    }\n}\nnoreturn throwNullPointerException() pure\n{\n    throw new NPE();\n}\n",
		"t/use.d": "module t.use;\nimport t.internal.locks;\nimport t.object : Object_;\nimport t.internal.nullcheck : NPE;\n" +
			"@safe unittest\n{\n    InternalLock lock = newLockOrNull();\n    auto o = new Object_;\n    assert(lock is null);\n" +
			"    assert(newLockOr(o) is o);\n    assert(cast(InternalLock) o is null);\n    bool threw;\n" +
			"    try\n        internalLockLock(lock);\n    catch (NPE)\n        threw = true;\n    assert(threw);\n}\n",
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

// CL71 (engines-6): a file native's row reads the receiver's fd.fd (JNI's GET_FD: a null descriptor object is -1)
// and open0's stores into it; FileDescriptor.fd, private to its module, prints package for FileInputStream's.
func TestFileNativeFieldPaths(t *testing.T) {
	fdField := &ir.Node{K: "Field", Name: "fd", DName: "fd", DType: "int", Type: "I", DMods: []string{"private"}}
	descriptor := g9Type("FileDescriptor", "class", nil, nil, fdField)
	descriptor.Sym = "T:java.io.FileDescriptor"
	streamFD := &ir.Node{K: "Field", Name: "fd", DName: "fd", DType: "FileDescriptor", Type: "Ljava/io/FileDescriptor;",
		DMods: []string{"private"}}
	stream := g9Type("FileInputStream", "class", nil, nil, streamFD)
	stream.Sym = "T:java.io.FileInputStream"
	l := g9Library(descriptor, stream)
	text := "int javaFileRead(int fd)\n{\n}\nint javaFileOpen(string path, FileOpenMode mode)\n{\n}\n" +
		"import flint.os.file : closeFile, FileOpenMode;\n"
	l.calls.texts = map[string]string{"flint.java.internal.filenatives": text}
	l.calls.st = l.final
	row := func(js string) *Binding {
		var b Binding
		if err := json.Unmarshal([]byte(js), &b); err != nil {
			t.Fatal(err)
		}
		if err := b.compile(); err != nil {
			t.Fatal(err)
		}
		return &b
	}
	l.u = &Universe{Bindings: map[string]*Binding{
		"java.io.FileInputStream#read0()": row(`{"d": "javaFileRead", "module": "flint.java.internal.filenatives",
			"args": [{"field": "fd.fd"}], "note": "n"}`),
		"java.io.FileInputStream#open0(String)": row(`{"d": "javaFileOpen", "module": "flint.java.internal.filenatives",
			"args": ["$1", {"name": "FileOpenMode.read"}], "result": {"field": "fd.fd", "note": "n"}, "note": "n"}`)}}
	f, r := l.calls.bound(stream, "java.io.FileInputStream#read0()", "()I")
	if r != nil || f == nil || f.Template != "javaFileRead(($0.fd is null ? -1 : $0.fd.fd))" {
		t.Fatalf("read0: %+v %+v", f, r)
	}
	if !hasWord(fdField.DMods, "package") || hasWord(fdField.DMods, "private") || !hasWord(streamFD.DMods, "private") {
		t.Fatalf("visibility: descriptor's %v, the stream's own %v", fdField.DMods, streamFD.DMods)
	}
	f, r = l.calls.bound(stream, "java.io.FileInputStream#open0(String)", "(Ljava/lang/String;)V")
	if r != nil || f == nil || f.Template != "$0.fd.fd = javaFileOpen($1, FileOpenMode.read)" ||
		!hasWord(f.Imports, "FileOpenMode=flint.os.file.FileOpenMode") || g9Noted(l, "CL71") != 2 {
		t.Fatalf("open0: %+v %+v", f, r)
	}
}
