package porter

import (
	"encoding/json"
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
