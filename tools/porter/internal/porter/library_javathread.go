package porter

import (
	"flint/tools/porter/internal/ir"
)

// The Java elements M4's factory builds on.
const (
	threadPlatformCtor = "java.lang.Thread#<init>(ThreadGroup,String,int,Runnable,long,AccessControlContext)"
	threadGroupSystem  = "java.lang.ThreadGroup#<init>()"
	threadGroupChild   = "java.lang.ThreadGroup#<init>(ThreadGroup,String,int,boolean)"
)

// javaThreadFactory is CL69, M4's startup half (stub-engines' decision 2). flint:engine-reactor's javathread keeps
// each logical thread's java.lang.Thread as D's Object and makes it lazily through a factory the compiled tree
// registers at startup; the tree's Thread module registers it in a module constructor, so it runs whenever the
// program links Thread (every call site of currentThread casts to it). The factory attaches a thread as HotSpot does
// (JavaThread::allocate_threadObj): the first one is "main" in a "main" group under the "system" group, made once
// per process; later ones join that group with a generated name (Thread-N). Its constructor adopts the object as the
// calling thread's before Thread's platform constructor runs, so that constructor's currentThread() is the object
// itself (`attached = parent == this`). It needs the currentThread binding to resolve and the three constructors
// it calls to be declared; it reports whether it added the factory.
func (l *library) javaThreadFactory() bool {
	thread, group := l.types["java.lang.Thread"], l.types["java.lang.ThreadGroup"]
	if thread == nil || group == nil {
		return false
	}
	tn, gn := l.calls.nodes[thread.id], l.calls.nodes[group.id]
	if tn == nil || gn == nil || tn.DKind != "class" || gn.DKind != "class" {
		return false
	}
	if f, r := l.calls.bound(tn, "java.lang.Thread#currentThread()", "()Ljava/lang/Thread;"); f == nil || r != nil {
		return false
	}
	declared := func(t *ir.Node, el string) bool {
		for _, m := range t.Members {
			if m.K == "Method" && m.Element == el {
				return true
			}
		}
		return false
	}
	if !declared(tn, threadPlatformCtor) || !declared(gn, threadGroupSystem) || !declared(gn, threadGroupChild) {
		return false
	}
	gd, gimp := l.calls.spelledFor(tn, group)
	addForcedImport(tn, gimp)
	lines := func(ls ...string) *ir.Node { return &ir.Node{K: "Block", Kind: "lines", Names: ls, Implicit: true} }
	synth := func(m *ir.Node) *ir.Node {
		m.Implicit, m.By = true, "compile-library"
		return m
	}
	// ThreadGroup's private "system" constructor, for the Thread module (HotSpot calls it from the VM)
	gn.Members = append(gn.Members, synth(&ir.Node{K: "Method", Role: "method", Name: "newSystemGroup_",
		DName: "newSystemGroup_", DType: dNameOf(gn), DMods: []string{"package", "static"},
		Element: threadGroupSystem + "@system", Body: lines("return new " + dNameOf(gn) + "();")}))
	param := func(name, dtype string) *ir.Node {
		return &ir.Node{K: "Param", Name: name, DName: name, DType: dtype, Implicit: true}
	}
	tn.Members = append(tn.Members,
		synth(&ir.Node{K: "Method", Role: "ctor", Name: "<init>", DMods: []string{"private"},
			Element: threadPlatformCtor + "@attach",
			Params:  []*ir.Node{param("group", gd), param("name", "string"), param("attach_", "bool")},
			Body: lines("import flint.engine.reactor.javathread : adoptCurrentJavaThread;",
				"adoptCurrentJavaThread(this); // HotSpot attaches the object before its constructor runs",
				"this(group, name, 0, null, 0, null);")}),
		synth(&ir.Node{K: "Method", Role: "method", Name: "attachJavaThread_", DName: "attachJavaThread_",
			DType: "Object", DMods: []string{"private", "static"}, Element: "java.lang.Thread#currentThread()@factory",
			Body: lines("import flint.conc.slot : ProcessSlot;",
				"static shared ProcessSlot!("+gd+") mainGroup; // the process's \"main\" group, made once",
				"auto group = mainGroup.get();",
				"string name = null; // Thread-N",
				"if (group is null)",
				"{",
				"    auto made = new "+gd+"("+gd+".newSystemGroup_(), \"main\", 10, false);",
				"    group = mainGroup.setIfAbsent(made);",
				"    if (group is made)",
				"        name = \"main\";",
				"}",
				"return new "+dNameOf(tn)+"(group, name, true);")}),
		synth(&ir.Node{K: "Init", Static: true, Kind: "shared", Element: "java.lang.Thread#currentThread()@register",
			Body: lines("import flint.engine.reactor.javathread : registerJavaThreadFactory;",
				"registerJavaThreadFactory(&attachJavaThread_);")}))
	l.analysis.note("CL69", thread.id)
	return true
}
