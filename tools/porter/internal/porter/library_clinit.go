// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"sort"
	"strings"

	"flint/tools/porter/internal/ir"
)

// CL75: run-time class initialization (JLS 12.4) in the whole-library compile. A class whose statics neither the
// build-time snapshot (S1/S2) nor B45's lazy getter can hold gets Java's <clinit>: its static field initializers and
// static blocks, in source order, as one private static method, `clinit_`, which the body passes lower like any other
// body. Its run-time statics are fields of one statics object per class (process-wide, as Java's statics are: D's
// statics are thread-local), each read and written through a `ref` accessor of the field's own name. The accessor runs
// the initializer once, at the class's first use, with Java's semantics (the runtime's `classinit`, JLS 12.4.2):
//
//   - once: the first thread to use the class runs `clinit_`, and every other thread waits for it to finish;
//   - in order: the initializers run in source order, the superclass's first (step 7);
//   - recursion-safe: the initializing thread's own reads during `clinit_` see the statics as they are (step 3), so a
//     cycle between two classes on one thread ends, as Java's does;
//   - failure: an exception becomes ExceptionInInitializerError (a compiled Error passes as it is, step 11), and every
//     later use throws NoClassDefFoundError "Could not initialize class C" (step 5).
//
// The use that triggers the initializer is the first read or write of a run-time static of the class (or of a
// subclass's, through step 7), where Java's also counts `new C` and a static call: the initializer may only assign
// its own class's statics (CL75 refuses one that writes another class's), so what it does is only observable through
// them, and an initializer that throws does so at that first read, not at the first `new`.
//
// Readers of a run-time static aren't `pure` (shared state) or `@nogc` (the first read allocates the statics object),
// and are `nothrow` only when the initializer is.

const clinitDName = "clinit_"

// clinitRefusable are the pending reasons a run-time static lifts: B45's (an initializer other than `new C(constants)`
// of the class's unit, a static block, a primitive or String, no initializer, a constructor that isn't pure nothrow)
// and mutable static state (a non-final static).
func clinitLifts(why string) bool {
	switch {
	case strings.Contains(why, "B45"), strings.Contains(why, "CL17"):
		return !strings.Contains(why, "an interface's field") && !strings.Contains(why, "is not mapped") &&
			!strings.Contains(why, "B45: its class ") // a DUB package without flint:conc (TypeInfo.noSlot)
	case why == "mutable static state":
		return true
	}
	return false
}

// runtimeClass is one class's CL75 state.
type runtimeClass struct {
	lt     *libType
	decl   *ir.Node
	clinit *ir.Node
	fields []*ir.Node // the run-time statics' declarations, in source order
	gone   string     // why its initializer was refused (the fields went back to pending)
	// lazy are the run-time statics that were B45's lazy statics, and their lazy declarations
	lazy map[*ir.Node]*ir.Node
}

// runtimeInit declares the run-time statics and each class's initializer (CL75). It runs after the build-time
// snapshot (a class with snapshot statics keeps them: its initializer ran at build time) and before any body is
// lowered, so readers compile against the accessors.
func (l *library) runtimeInit() {
	l.runtime = map[string]*runtimeClass{}
	for _, id := range []string{"java.lang.Error", "java.lang.ExceptionInInitializerError", "java.lang.NoClassDefFoundError"} {
		if lt := l.types[id]; lt == nil || l.declaredNode(l.final, id) == nil {
			return // the runtime's classinit throws them
		}
	}
	facts := l.final.Facts()
	for _, id := range l.order {
		lt := l.types[id]
		decl := l.declaredNode(l.final, id)
		if lt == nil || lt.node == nil || decl == nil || decl.DKind != "class" || lt.refused != "" {
			continue
		}
		if why := l.runtimeRefusal(lt, decl); why != "" {
			continue
		}
		byS := map[string]*ir.Node{}
		for _, m := range decl.Members {
			if (m.K == "Field" || m.K == "Refused") && strings.HasPrefix(m.Sym, "F:") {
				byS[m.Sym] = m
			}
		}
		var stmts []*ir.Node
		var lifted, lazy []*ir.Node
		blocks, foreign := 0, ""
		top := -1
		snapshot := false
		for _, jm := range lt.node.Members {
			switch {
			case jm.K == "Field" && hasWord(jm.Mods, "static"):
				dm := byS[jm.Sym]
				if dm == nil {
					continue
				}
				switch dm.Storage {
				case "snapshot":
					snapshot = true
					continue
				case ir.StorageConstant, ir.StorageHandle, ir.StorageAtomic, "skipped":
					continue
				case ir.StorageLazy:
					// B45's: lifted too when the class has an initializer anyway, so its initializers run in order
					lazy = append(lazy, dm)
				}
				if dm.K == "Refused" && clinitLifts(dm.Why) && !hasWord(jm.Mods, "volatile") {
					lifted = append(lifted, dm)
				}
				if jm.Init != nil && jm.C == "" {
					init := ir.RenumberLocals(ir.CopyNode(jm.Init), top+1)
					lhs := &ir.Node{K: "GetStatic", Sym: jm.Sym, T: jm.Type, Implicit: true, By: "compile-library"}
					stmts = append(stmts, &ir.Node{K: "ExprStmt", Implicit: true, By: "compile-library", P: jm.Init.P,
						X: &ir.Node{K: "Assign", Lhs: lhs, Rhs: init, T: jm.Type, Implicit: true, P: jm.Init.P}})
					if n := ir.MaxLocal(init); n > top {
						top = n
					}
				}
			case jm.K == "Init" && jm.Static && jm.Body != nil:
				b := ir.RenumberLocals(ir.CopyNode(jm.Body), top+1)
				if n := ir.MaxLocal(b); n > top {
					top = n
				}
				stmts = append(stmts, b)
				blocks++
				if foreign == "" {
					foreign = foreignStaticWrite(lt.node, b)
				}
			}
		}
		if snapshot || len(lifted) == 0 && blocks == 0 {
			continue
		}
		if len(lifted) == 0 && len(lazy) == 0 {
			continue // a static block with no static to serve: it waits (no trigger would run it)
		}
		lifted = append(lifted, lazy...)
		rc := &runtimeClass{lt: lt, decl: decl}
		l.runtime[id] = rc
		if foreign != "" {
			rc.gone = "CL75: its static initializer writes another class's static " + foreign
			l.runtimeGone(rc, lifted)
			continue
		}
		for _, dm := range lifted {
			jf := javaField(lt.node, dm.Sym)
			dtype, _, r := facts.TypeD(decl, nil, jf.Type)
			if r != nil {
				continue // its type isn't declared: the field stays pending, its initializer refuses the clinit
			}
			f := &ir.Node{K: "Field", Sym: dm.Sym, Name: jf.Name, DName: facts.FieldDName(decl, jf.Name), DType: dtype,
				Type: jf.Type, Mods: jf.Mods, Storage: ir.StorageRuntime, Element: dm.Element, By: "compile-library",
				Implicit: true, Facts: jf.Facts}
			for i, m := range decl.Members {
				if m == dm {
					decl.Members[i] = f
				}
			}
			rc.fields = append(rc.fields, f)
			if dm.Storage == ir.StorageLazy {
				if rc.lazy == nil {
					rc.lazy = map[*ir.Node]*ir.Node{}
				}
				rc.lazy[f] = dm
			}
		}
		// the static blocks leave the members: their statements are the initializer's
		var kept []*ir.Node
		for _, m := range decl.Members {
			if m.K == "Init" && (m.Static || hasWord(m.Mods, "static")) {
				continue
			}
			kept = append(kept, m)
		}
		decl.Members = kept
		binary := strings.TrimPrefix(decl.Sym, "T:")
		rc.clinit = &ir.Node{K: "Method", Role: "method", Name: "<clinit>", DName: clinitDName,
			Sym: "M:" + binary + ".<clinit>()V", Element: lt.id + "#<clinit>()", Mods: []string{"private", "static"},
			DMods: []string{"private", "static"}, Static: true, Returns: "V", DType: "void", Implicit: true,
			By: "compile-library", Facts: map[string]string{ir.ClassInitFact: "1"},
			Body: &ir.Node{K: "Block", Stmts: stmts, Implicit: true, By: "compile-library"}}
		decl.Members = append(decl.Members, rc.clinit)
		addImportEntry(decl, "ProcessSlot=flint.conc.slot.ProcessSlot")
		addImportEntry(decl, "ClassInit="+l.runtimePrefix()+".classinit.ClassInit")
		addImportEntry(decl, "ClassEntry="+l.runtimePrefix()+".classinit.ClassEntry")
		l.analysis.note("CL75", lt.id)
	}
}

// runtimeRefusal is why a class can't have a CL75 initializer at all ("" when it can).
func (l *library) runtimeRefusal(lt *libType, decl *ir.Node) string {
	if len(decl.TypeParams) > 0 {
		return "a generic class (D gives each instance its own statics)"
	}
	for o := lt.outer; o != nil; o = o.outer {
		if n := l.declaredNode(l.final, o.id); n != nil && len(n.TypeParams) > 0 {
			return "a member of a generic class"
		}
	}
	if lt.lang != "" || l.throwable(lt) {
		return "a language type or a throwable"
	}
	return ""
}

// foreignStaticWrite names a static of another class a static block assigns ("" when none): the class initializer
// runs at the first use of the class's own statics (CL75), so it may only change them.
func foreignStaticWrite(t *ir.Node, b *ir.Node) string {
	self := strings.TrimPrefix(t.Sym, "T:")
	found := ""
	ir.Walk(b, "", func(_ string, n *ir.Node) bool {
		target := n.Lhs
		if n.K == "IncDec" || n.K == "Unary" && (strings.Contains(n.Op, "++") || strings.Contains(n.Op, "--")) {
			target = n.X
		}
		if found == "" && target != nil && target.K == "GetStatic" && strings.HasPrefix(target.Sym, "F:") {
			owner, _, _ := strings.Cut(strings.TrimPrefix(target.Sym, "F:"), ":")
			if i := strings.LastIndex(owner, "."); i >= 0 && owner[:i] != self {
				found = owner
			}
		}
		return found == ""
	})
	return found
}

// runtimeGone puts a class's run-time statics back to pending with its initializer's refusal.
func (l *library) runtimeGone(rc *runtimeClass, decls []*ir.Node) {
	for _, d := range decls {
		if d.Storage == ir.StorageLazy {
			continue // B45's lazy static stays lazy
		}
		for i, m := range rc.decl.Members {
			if lazy := rc.lazy[m]; m == d && lazy != nil {
				rc.decl.Members[i] = lazy // back to B45's getter: its readers compile against it as they are
			} else if m == d && m.K == "Field" {
				rc.decl.Members[i] = &ir.Node{K: "Refused", Form: "member", Element: m.Element, Sym: m.Sym,
					Why: rc.gone, By: "compile-library", Implicit: true}
			} else if m == d && m.K == "Refused" {
				m.Why = rc.gone
			}
		}
	}
}

// checkRuntime takes back the initializer of a class whose `clinit_` the body passes stubbed: its statics go back to
// pending with that refusal, and every body that reads one becomes a stub, until nothing changes.
func (l *library) checkRuntime(decls ir.Decls) bool {
	if len(l.runtime) == 0 {
		return false
	}
	changed := false
	ids := make([]string, 0, len(l.runtime))
	for id := range l.runtime {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	for round := 0; round < 32; round++ {
		gone := map[string]string{}
		took := 0
		for _, id := range ids {
			rc := l.runtime[id]
			if rc.clinit == nil || rc.gone != "" || rc.clinit.Body == nil || rc.clinit.Body.Kind != "stub" {
				continue
			}
			took++
			rc.gone = "CL75: its class initializer is refused: " + l.stubs[rc.clinit]
			for _, f := range rc.fields {
				if rc.lazy[f] == nil {
					gone[f.Sym] = f.Element + ": " + rc.gone
				}
			}
			l.runtimeGone(rc, rc.fields)
			var kept []*ir.Node
			for _, m := range rc.decl.Members {
				if m != rc.clinit {
					kept = append(kept, m)
				}
			}
			rc.decl.Members = kept
			l.census.unstubbed(rc.decl, rc.clinit, l.stubs[rc.clinit])
			rc.clinit = nil
			if rc.decl.Facts["compile-library"] == "enum" {
				for _, m := range rc.decl.Members {
					if m.By == "compile-library" && m.Body != nil && m.Body.Kind == "lines" &&
						(m.Name == "values" || m.Name == "valueOf") {
						m.Body = stubBody("CL53: an enum constant of " + rc.lt.id + " is pending (" + rc.gone + ")")
						addImportEntry(rc.decl, "compilerStub="+l.stubHelper()+".compilerStub")
					}
				}
			}
		}
		if took == 0 {
			return changed
		}
		changed = true
		eachType(l.final, func(u *ir.Unit, t *ir.Node) {
			for _, m := range t.Members {
				if m.K != "Method" || m.Body == nil || m.Body.Kind == "stub" || m.Body.Kind == "lines" {
					continue
				}
				reads := ""
				ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
					if el, ok := gone[n.Sym]; ok && reads == "" {
						reads = el
					}
					return reads == ""
				})
				if reads != "" {
					l.census.uncompiled(t, m)
					l.stub(t, m, "pending field [facts]: "+reads)
				}
			}
		})
		l.inferAttrs(decls)
	}
	return changed
}

// runtimeRead is the class whose run-time static (CL75) a body reads or writes, when it reads one whose initializer
// may throw (nothrow lost), and whether it reads any.
func (l *library) runtimeRead(m *ir.Node) (any, throws bool) {
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if n.K != "GetStatic" || !strings.HasPrefix(n.Sym, "F:") {
			return true
		}
		if f := l.fieldDecl(n.Sym); f != nil && f.Storage == ir.StorageRuntime {
			any = true
			if rc := l.runtimeOwner(n.Sym); rc == nil || rc.clinit == nil || !hasWord(rc.clinit.Attrs, "nothrow") {
				throws = true
			}
		}
		return true
	})
	return any, throws
}

// runtimeOwner is the CL75 class of a field symbol.
func (l *library) runtimeOwner(sym string) *runtimeClass {
	rest := strings.TrimPrefix(sym, "F:")
	rest, _, _ = strings.Cut(rest, ":")
	dot := strings.LastIndex(rest, ".")
	if dot < 0 {
		return nil
	}
	return l.runtime[libCanonical(rest[:dot])]
}

// placeRuntime prints a unit's CL75 forms: each run-time static's accessor, and per class the statics object, its
// slot, the initialization state and the two functions that run the initializer.
func (l *library) placeRuntime(p *Printer, u *ir.Unit) {
	var visit func(t *ir.Node)
	visit = func(t *ir.Node) {
		for _, m := range t.Members {
			if m.K == "Type" {
				visit(m)
			}
		}
		rc := l.runtime[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
		if rc == nil || rc.clinit == nil || rc.decl != t {
			return
		}
		nothrow := hasWord(rc.clinit.Attrs, "nothrow")
		attrs := ""
		if nothrow {
			attrs = " nothrow"
		}
		var fields []string
		for _, f := range rc.fields {
			if !containsNode(t.Members, f) {
				continue
			}
			fields = append(fields, "    "+f.DType+" "+dNameOf(f)+";")
			vis := ""
			switch {
			case hasWord(f.Mods, "private"):
				vis = "private "
			case hasWord(f.Mods, "protected"):
				vis = "protected "
			case !hasWord(f.Mods, "public"):
				vis = "package "
			}
			p.Verbatim[f] = strings.Join(append(ddocLines(f.Doc, 4), vis+"static ref "+f.DType+" "+dNameOf(f)+
				"() @property"+attrs, "{", "    return statics_."+dNameOf(f)+";", "}"), "\n")
		}
		super := ""
		if sc := l.runtimeSuper(rc); sc != "" {
			super = sc + ".javaInitialize_();\n"
		}
		if !nothrow {
			addImportEntry(t, "javaNoClassDefFoundError="+l.runtimePrefix()+".classinit.javaNoClassDefFoundError")
			addImportEntry(t, "javaInitializerError="+l.runtimePrefix()+".classinit.javaInitializerError")
			addImportEntry(t, "javaCompilerStub="+l.runtimePrefix()+".classinit.javaCompilerStub")
		}
		text := runtimeFormText(rc, strings.Join(fields, "\n"), super, nothrow)
		n := &ir.Node{K: "Alias", Name: "class initialization", By: "compile-library", Implicit: true}
		p.Verbatim[n] = text
		t.Members = append(t.Members, n)
	}
	for _, d := range u.Decls {
		if d.K == "Type" {
			visit(d)
		}
	}
}

// runtimeFormText is a CL75 class's statics object (its fields' declarations), slot, initialization state, and the
// functions that run its initializer: super is the statement that initializes its superclass first ("" when none).
func runtimeFormText(rc *runtimeClass, fields, super string, nothrow bool) string {
	attrs := ""
	failed := "        throw javaNoClassDefFoundError(\"" + rc.lt.id + "\");\n"
	run := "    try\n        clinit_();\n    catch (Exception e)\n    {\n" +
		"        if (javaCompilerStub(e))\n        {\n" +
		"            // a compiler stub isn't Java's outcome: the class stays uninitialized, and the next use tries again\n" +
		"            classInit_.abandon();\n            throw e;\n        }\n" +
		"        classInit_.finish(false);\n        throw javaInitializerError(e);\n    }\n"
	if nothrow {
		attrs = " nothrow"
		failed = "        assert(0, \"" + rc.lt.id + "'s initializer is nothrow\");\n"
		run = "    clinit_();\n"
	}
	if super != "" {
		super = "    " + super
	}
	return "// CL75: Java's class initialization (JLS 12.4), once, at the class's first use\n" +
		"private static final class Statics_\n{\n" + fields + "\n}\n\n" +
		"private static shared ProcessSlot!(Statics_) slot_;\n\n" +
		"private static shared ClassInit classInit_;\n\n" +
		"private static Statics_ statics_() @property" + attrs + "\n{\n" +
		"    if (classInit_.ready())\n        return slot_.get();\n    return initialize_();\n}\n\n" +
		"/// Runs the class's initializer if no thread has (JLS 12.4.2).\n" +
		"static void javaInitialize_()" + attrs + "\n{\n    cast(void) statics_;\n}\n\n" +
		"private static Statics_ initialize_()" + attrs + "\n{\n" +
		"    final switch (classInit_.enter())\n    {\n" +
		"    case ClassEntry.ready:\n    case ClassEntry.recursive:\n        return slot_.get();\n" +
		"    case ClassEntry.failed:\n" + failed +
		"    case ClassEntry.run:\n        break;\n    }\n" +
		"    slot_.set(new Statics_);\n" + super + run + "    classInit_.finish(true);\n    return slot_.get();\n}"
}

// runtimeSuper is the D spelling of the nearest superclass with a CL75 initializer ("" when none): step 7 initializes
// it first.
func (l *library) runtimeSuper(rc *runtimeClass) string {
	seen := map[*libType]bool{}
	for b := l.typeOfSig(rc.decl.Super); b != nil && !seen[b]; b = l.superOf(b) {
		seen[b] = true
		if s := l.runtime[b.id]; s != nil && s.clinit != nil {
			d, imp := l.calls.spelledFor(rc.decl, b)
			if imp != "" {
				addImportEntry(rc.decl, imp)
			}
			return d
		}
	}
	return ""
}

func containsNode(list []*ir.Node, n *ir.Node) bool {
	for _, m := range list {
		if m == n {
			return true
		}
	}
	return false
}

// classInitText is the runtime's class initialization state (CL75, JLS 12.4.2): one word and its owner per class, a
// process-wide lock and condition for the slow path, and the two Java errors, made lazily (a template imports them only
// where an initializer may throw).
func classInitText(p, errorM, errorN, eiieM, eiieN, ncdfeM, ncdfeN, uoeM, uoeN string) string {
	return "/// Java's class initialization (JLS 12.4.2, CL75): once, in order, recursion-safe.\nmodule " + p +
		"classinit;\n\nimport flint.conc.parker : Parker, sectionOwner;\nimport flint.conc.parklock : ParkCondition, ParkLock;\n" +
		"import flint.conc.slot : ProcessSlot;\nimport flint.conc.word : ProcessWord;\n\n@safe:\n\n" +
		"/// What `ClassInit.enter` found.\nenum ClassEntry\n{\n    /// Initialized: read the statics.\n    ready,\n" +
		"    /// This thread is running the initializer (JLS 12.4.2 step 3): read the statics as they are.\n    recursive,\n" +
		"    /// This thread must run the initializer now, then call `finish`.\n    run,\n" +
		"    /// The initializer failed before (step 5): NoClassDefFoundError.\n    failed,\n}\n\n" +
		"/// One class's initialization state. Declare it `shared`, zero-initialized.\nstruct ClassInit\n{\n" +
		"    private ProcessWord state; // 0 new, 1 running, 2 ready, 3 failed\n" +
		"    private ProcessSlot!Parker owner;\n\n" +
		"    /// Whether the class is initialized: one load on the path every read of a static takes.\n" +
		"    bool ready() shared nothrow @nogc\n    {\n        return state.get() == 2;\n    }\n\n" +
		"    /// Steps 1-6: wait while another thread runs the initializer, then say what the caller does.\n" +
		"    ClassEntry enter() shared nothrow\n    {\n        auto self = sectionOwner();\n" +
		"        auto guard = ClassInitLock.get();\n        guard.lock.lock(self, long.max, null);\n" +
		"        scope (exit)\n            guard.lock.unlock(self);\n        for (;;)\n        {\n" +
		"            switch (state.get())\n            {\n            case 2:\n                return ClassEntry.ready;\n" +
		"            case 3:\n                return ClassEntry.failed;\n            case 1:\n" +
		"                if (owner.get() is self)\n                    return ClassEntry.recursive;\n" +
		"                guard.done.await(self, long.max, null);\n                continue;\n" +
		"            default:\n                owner.set(self);\n                state.set(1);\n" +
		"                return ClassEntry.run;\n            }\n        }\n    }\n\n" +
		"    /// Steps 10-12: the initializer finished (or threw); wake the threads waiting for it.\n" +
		"    void finish(bool initialized) shared nothrow\n    {\n        auto self = sectionOwner();\n" +
		"        auto guard = ClassInitLock.get();\n        guard.lock.lock(self, long.max, null);\n" +
		"        state.set(initialized ? 2 : 3);\n        owner.set(null);\n        guard.done.signalAll(self);\n" +
		"        guard.lock.unlock(self);\n    }\n\n" +
		"    /// The initializer reached a compiler stub: no Java outcome, so the class is left uninitialized.\n" +
		"    void abandon() shared nothrow\n    {\n        auto self = sectionOwner();\n" +
		"        auto guard = ClassInitLock.get();\n        guard.lock.lock(self, long.max, null);\n" +
		"        state.set(0);\n        owner.set(null);\n        guard.done.signalAll(self);\n" +
		"        guard.lock.unlock(self);\n    }\n}\n\n" +
		"// The one lock every class's slow path takes briefly (never while an initializer runs), and its condition.\n" +
		"private final class ClassInitLock\n{\n    ParkLock lock;\n    ParkCondition done;\n\n" +
		"    this() nothrow\n    {\n        lock = new ParkLock;\n        done = new ParkCondition(lock);\n    }\n\n" +
		"    private static shared ProcessSlot!ClassInitLock the;\n\n" +
		"    static ClassInitLock get() nothrow\n    {\n        auto have = the.get();\n" +
		"        return have !is null ? have : the.setIfAbsent(new ClassInitLock);\n    }\n}\n\n" +
		"/// Step 11: what a failed initializer throws, a compiled Error as it is, anything else in an\n" +
		"/// ExceptionInInitializerError.\nThrowable javaInitializerError()(Exception e)\n{\n" +
		"    import " + errorM + " : " + errorN + ";\n    import " + eiieM + " : " + eiieN + ";\n\n" +
		"    if (cast(" + errorN + ") e !is null)\n        return e;\n    return new " + eiieN + "(e);\n}\n\n" +
		"/// Step 5: a use of a class whose initializer failed.\nThrowable javaNoClassDefFoundError()(string name)\n{\n" +
		"    import " + ncdfeM + " : " + ncdfeN + ";\n\n    return new " + ncdfeN + "(\"Could not initialize class \" ~ name);\n}\n\n" +
		"/// Whether an exception is a compiler stub's (the tree's compilerStub: UnsupportedOperationException \"compiler: ...\").\n" +
		"bool javaCompilerStub()(Exception e)\n{\n    import " + uoeM + " : " + uoeN + ";\n\n" +
		"    enum prefix = \"compiler: \";\n" +
		"    return cast(" + uoeN + ") e !is null && e.msg.length >= prefix.length && e.msg[0 .. prefix.length] == prefix;\n}\n"
}

// ClassInitReport is the census's CL75 section: the classes initialized at run time, their statics, and the
// initializers refused (their statics stay pending), by reason.
type ClassInitReport struct {
	Classes   int            `json:"classes"`   // classes with a compiled initializer
	Statics   int            `json:"statics"`   // run-time statics they declare
	Refused   int            `json:"refused"`   // classes whose initializer was refused
	RefusedBy map[string]int `json:"refusedBy"` // by the refusal's form
	// RefusedClasses are the refused classes and why, the first refusal of their initializer
	RefusedClasses map[string]string `json:"refusedClasses"`
}

// runtimeCensus counts CL75 apart from the bodies: a compiled initializer is no body of its own.
func (l *library) runtimeCensus() {
	if l.runtime == nil {
		return
	}
	rep := &ClassInitReport{RefusedBy: map[string]int{}, RefusedClasses: map[string]string{}}
	for _, rc := range l.runtime {
		if rc.clinit != nil {
			rep.Classes++
			rep.Statics += len(rc.fields)
			l.census.uncompiled(rc.decl, rc.clinit)
			continue
		}
		rep.Refused++
		why := strings.TrimPrefix(strings.TrimPrefix(rc.gone, "CL75: its class initializer is refused: "), "CL75: ")
		rep.RefusedBy[formKey(why)]++
		rep.RefusedClasses[rc.lt.id] = why
	}
	l.census.ClassInit = rep
}

// superOf is a declared class's compiled superclass (nil at the root or outside the tree).
func (l *library) superOf(lt *libType) *libType {
	n := l.declaredNode(l.final, lt.id)
	if n == nil || n.Super == "" {
		return nil
	}
	return l.typeOfSig(n.Super)
}

// ctfeModules are the engine modules whose bound functions D's compile-time evaluation runs (their binding rows say
// so): M6 folds a static's initializer that calls only them.
var ctfeModules = map[string]bool{"flint.engine.aot.floatbits": true}

// libraryConstants is M6 (CL77): the constants pass's second round in library mode. A static final primitive or
// String whose initializer javac didn't fold, because it calls a native (Math's negativeZeroDoubleBits =
// Double.doubleToRawLongBits(-0.0d)), is lowered again with the library's call facts; when it then reads only
// literals and constants and calls only bindings D evaluates at compile time, it is a manifest constant (`enum`), as
// B33's are, and its readers keep `pure nothrow @nogc`. It runs before CL75, which would otherwise make it a run-time
// static.
func (l *library) libraryConstants() int {
	decls := l.final.Facts().WithCalls(l.calls)
	n := 0
	for _, id := range l.order {
		lt := l.types[id]
		decl := l.declaredNode(l.final, id)
		if lt == nil || lt.node == nil || decl == nil || decl.DKind == "" {
			continue
		}
		for i, m := range decl.Members {
			if m.K != "Refused" || !strings.HasPrefix(m.Sym, "F:") || !strings.Contains(m.Why, "B45") {
				continue
			}
			jf := javaField(lt.node, m.Sym)
			if jf == nil || jf.Init == nil || jf.C != "" || !hasWord(jf.Mods, "static") || !hasWord(jf.Mods, "final") ||
				!(len(jf.Type) == 1 || jf.Type == "Ljava/lang/String;") || !l.foldable(jf.Init) {
				continue
			}
			dtype, _, r := l.final.Facts().TypeD(decl, nil, jf.Type)
			if r != nil {
				continue
			}
			f := &ir.Node{K: "Field", Sym: m.Sym, Name: jf.Name, DName: l.final.Facts().FieldDName(decl, jf.Name),
				DType: dtype, Type: jf.Type, Mods: jf.Mods, Storage: ir.StorageConstant, Element: m.Element,
				Init: ir.CopyNode(jf.Init), By: "compile-library", Implicit: true}
			if v := visibilityWord(jf.Mods); v != "" {
				f.DMods = append(f.DMods, v)
			}
			f.DMods = append(f.DMods, "enum")
			imports := append([]string(nil), decl.Imports...)
			if first := ir.LowerMember(decl, f, decls); first != nil || !l.boundOnlyToCTFE(f.Init) {
				decl.Imports = imports
				continue
			}
			decl.Members[i] = f
			l.analysis.note("CL77", m.Element)
			n++
		}
	}
	return n
}

// foldable reports a Java initializer made only of literals, constants, operators and calls (which lowering then
// checks): no allocation, no lambda, no read of a static that isn't a javac constant.
func (l *library) foldable(init *ir.Node) bool {
	ok := true
	ir.Walk(init, "", func(_ string, n *ir.Node) bool {
		switch n.K {
		case "Lit", "Unary", "Binary", "Conv", "Cast", "Cond", "Call":
		case "GetStatic":
			ok = ok && n.C != ""
		default:
			ok = false
		}
		return ok
	})
	return ok
}

// boundOnlyToCTFE reports a lowered initializer whose every call is a binding into a ctfeModules module.
func (l *library) boundOnlyToCTFE(init *ir.Node) bool {
	ok, calls := true, 0
	ir.Walk(init, "", func(_ string, n *ir.Node) bool {
		if n.K == "Call" || n.K == "DCall" || n.K == "New" {
			calls++
			b := l.u.Bindings[l.calls.element(n.Sym)]
			ok = ok && b != nil && ctfeModules[b.Module]
		}
		return ok
	})
	return ok && calls > 0
}

// visibilityWord is a Java member's D visibility word ("" for public).
func visibilityWord(mods []string) string {
	switch {
	case hasWord(mods, "public"):
		return ""
	case hasWord(mods, "private"):
		return "private"
	case hasWord(mods, "protected"):
		return "protected"
	}
	return "package"
}

// rootAttrsFact marks an override of JavaThrowable's attributed members (CL81): it carries the root's attributes, which
// D gives an override anyway, so its callers see them.
const rootAttrsFact = "compile-library.rootAttrs"

// rootMemberAttrs are JavaThrowable's attributed members by Java name and descriptor (CL81).
func rootMemberAttrs(m *ir.Node) []string {
	if m.K != "Method" || m.Role != "method" || len(m.Params) > 0 && !allImplicit(m.Params) {
		return nil
	}
	switch m.Name {
	case "getMessage", "getLocalizedMessage", "getCause":
		return rootAttrs(m.Name)
	}
	return nil
}

func allImplicit(ps []*ir.Node) bool {
	for _, p := range ps {
		if !p.Implicit {
			return false
		}
	}
	return true
}

// throwableOverrides is CL81's check (G9, V4): JavaThrowable declares getMessage and getLocalizedMessage `nothrow` and
// getCause `pure nothrow` (library.json's rows: what every override in the corpus can meet), and D holds every override
// to them. An override whose body may throw keeps Java's results through the nothrow bridge (JavaNothrowEscape); one
// that can't meet another attribute is refused (pending: the root's member answers), with a finding naming it, and its
// callers that javac resolved to it become stubs. Every other override carries the root's attributes, so its callers
// keep them. It reports the refused and the bridged overrides.
func (l *library) throwableOverrides(decls ir.Decls) (refused, bridged map[string]string) {
	refused, bridged = map[string]string{}, map[string]string{}
	gone := map[string]string{}
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		lt := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
		if t.DKind != "class" || lt == nil || !l.throwable(lt) {
			return
		}
		for i, m := range t.Members {
			want := rootMemberAttrs(m)
			if want == nil || m.Body == nil || m.Body.K != "Block" || m.Body.Kind == "lines" {
				continue
			}
			var have []string
			if m.Body.Kind != "stub" {
				m.Attrs = []string{"pure", "nothrow", "@nogc"} // the body's own, not a virtual's none
				have = l.newAttrs(m, ir.VirtualBodyAttrs(t, m, decls))
				if any, throws := l.runtimeRead(m); any {
					have = removeWord(removeWord(have, "pure"), "@nogc")
					if throws {
						have = removeWord(have, "nothrow")
					}
				}
				if snapshot, lazy := l.snapshotRead(m); snapshot || lazy {
					have = removeWord(have, "pure")
					if lazy {
						have = removeWord(have, "@nogc")
					}
				}
			}
			var missing []string
			for _, a := range want {
				if !hasWord(have, a) {
					missing = append(missing, a)
				}
			}
			bridge := len(missing) == 1 && missing[0] == "nothrow" && !hasWord(want, "@nogc")
			if len(missing) == 0 || bridge {
				m.Attrs = append([]string(nil), want...)
				if !hasWord(m.DMods, "override") {
					m.DMods = append(m.DMods, "override") // JavaThrowable declares it (CL81), not a corpus class
				}
				if m.Facts == nil {
					m.Facts = map[string]string{}
				}
				m.Facts[rootAttrsFact] = "1"
				if bridge {
					// its body may throw where Java's would: the exception reaches the caller inside the runtime's
					// JavaNothrowEscape (a D Error), so the root's nothrow holds and every other result is Java's
					m.Facts[NothrowBridgeFact] = "1"
					addForcedImport(t, "javaNothrowEscape="+l.runtimePrefix()+".throwables.javaNothrowEscape")
					bridged[m.Element] = "nothrow"
					l.analysis.note("CL81", m.Element)
				}
				continue
			}
			why := "CL81: the root's " + m.Name + " is " + strings.Join(want, " ") + "; this override isn't " +
				strings.Join(missing, " ")
			if m.Body.Kind == "stub" {
				why += " (its body is a stub: " + l.stubs[m] + ")"
				l.census.unstubbed(t, m, l.stubs[m])
			} else {
				l.census.uncompiled(t, m)
			}
			t.Members[i] = &ir.Node{K: "Refused", Form: "member", Element: m.Element, Sym: m.Sym, Name: m.Name,
				Mods: ir.PendingMods(m), Why: why, By: "compile-library", Implicit: true}
			refused[m.Element] = strings.Join(missing, " ")
			gone[m.Sym] = m.Element + ": " + why
			l.analysis.note("CL81", m.Element)
		}
	})
	if len(gone) == 0 {
		return refused, bridged
	}
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		for _, m := range t.Members {
			if m.K != "Method" || m.Body == nil || m.Body.Kind == "stub" || m.Body.Kind == "lines" {
				continue
			}
			reads := ""
			ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
				if el, ok := gone[n.Sym]; ok && reads == "" && n.K != "GetStatic" {
					reads = el
				}
				return reads == ""
			})
			if reads != "" {
				l.census.uncompiled(t, m)
				l.stub(t, m, "calls a pending member [facts]: "+reads)
			}
		}
	})
	return refused, bridged
}
