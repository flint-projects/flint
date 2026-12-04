// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"os"
	"strings"
	"testing"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/ir"
)

// Rows as the engine workstreams wrote them (coordinator/engine-concurrency, -io, -locale, -security), against
// module texts that declare what they name.
var bindingModules = map[string]string{
	"flint.java.util.concurrent.locks.internal.parking": `module flint.java.util.concurrent.locks.internal.parking;
void parkCurrent(bool isAbsolute, long time) @trusted { }
package(flint.java) void unparkThread(Thread thread) nothrow { }
Any blockerOf(Thread thread) nothrow { return Any.init; }
`,
	"flint.engine.aot.clock": "module flint.engine.aot.clock;\nlong currentTimeMillis() nothrow @nogc @safe { return 0; }\n",
	"flint.java.util.internal.locale.provider": `module flint.java.util.internal.locale.provider;
struct LocaleId { static LocaleId of(Locale l) { return LocaleId.init; } }
bool formatAdapterIsCompat(LocaleId id) pure nothrow { return false; }
`,
	"flint.java.security.internal.getinstance": "module flint.java.security.internal.getinstance;\nService getService(ServiceType t, string a) { }\n",
	"flint.conc.parklock":                      "module flint.conc.parklock;\nvoid monitorWait(Object o, long ms) @safe { }\n",
}

func resolveRow(key string, b *Binding) (*resolvedBinding, error) {
	return resolveBinding(key, b, func(m string) string { return bindingModules[m] },
		func(name string) (string, error) {
			if name == "Thread" {
				return "Thread", nil
			}
			return "", fmt.Errorf("unmapped %s", name)
		})
}

func TestEngineBindingRowsResolveOrSayWhyNot(t *testing.T) {
	parking := "flint.java.util.concurrent.locks.internal.parking"
	for key, c := range map[string]struct {
		b    Binding
		want string
	}{
		"jdk.internal.misc.Unsafe#park(boolean,long)": {Binding{D: parking + ".parkCurrent", Module: parking,
			Args: "$1, $2"}, "parkCurrent($1, $2)"},
		"java.lang.VirtualThreads#park()": {Binding{D: parking + ".parkCurrent", Module: parking,
			Args: "false, 0L"}, "parkCurrent(false, 0L)"},
		"jdk.internal.misc.Unsafe#unpark(Object)": {Binding{D: parking + ".unparkThread", Module: parking,
			Args: "cast(Thread) $1"}, "unparkThread(cast(Thread) $1)"},
		"java.lang.Object#wait(long)": {Binding{D: "flint.conc.parklock.monitorWait", Module: "flint.conc.parklock",
			Args: "$0, $1"}, "monitorWait($0, $1)"},
		"java.lang.System#currentTimeMillis()": {Binding{D: "flint.engine.aot.clock.currentTimeMillis",
			Module: "flint.engine.aot.clock"}, "currentTimeMillis()"},
		"sun.util.locale.provider.LocaleProviderAdapter#getAdapter(Class,Locale)": {Binding{
			D:      "flint.java.util.internal.locale.provider.formatAdapterIsCompat",
			Module: "flint.java.util.internal.locale.provider", Args: "LocaleId.of($2)"},
			"formatAdapterIsCompat(LocaleId.of($2))"},
		"javax.crypto.JceSecurity#canUseProvider(Provider)": {Binding{D: "true",
			Module: "flint.java.security.internal.getinstance"}, "true"},
	} {
		r, err := resolveRow(key, &c.b)
		if err != nil || r.template != c.want {
			t.Errorf("%s: %v %v", key, r, err)
		}
	}
	r, _ := resolveRow("jdk.internal.misc.Unsafe#park(boolean,long)", &Binding{D: parking + ".parkCurrent",
		Module: parking, Args: "$1, $2"})
	if r.returns != body.TVoid || len(r.imports) != 1 || r.imports[0] != [2]string{"parkCurrent", parking + ".parkCurrent"} {
		t.Error(r)
	}
	for key, c := range map[string]struct {
		b   Binding
		why string
	}{
		"sun.security.jca.GetInstance#getInstance(String,Class,String)": {Binding{D: "getService",
			Module: "flint.java.security.internal.getinstance", Args: "(ServiceType.<type>, algorithm) -> Service"},
			"is not a machine template"},
		"java.io.FileDescriptor#sync0()": {Binding{D: "flint.os.file.syncFile", Module: "flint.os.file",
			Args: "fd"}, "module flint.os.file is not in the tree"},
		"x.Y#gone()": {Binding{D: "vanished", Module: parking}, "declares no vanished"},
		"sun.security.jca.GetInstance#getInstance(Service,Class)": {Binding{D: "new Engine<Type>Spi(service.entry)",
			Module: "flint.java.security.internal.keypairgenerators, .keyfactories"}, "is not one D module"},
	} {
		if _, err := resolveRow(key, &c.b); err == nil || !strings.Contains(err.Error(), c.why) {
			t.Errorf("%s: %v", key, err)
		}
	}
}

// TestBindingsV2ItemsSpellV1Templates: v2's argument items load as the D text v1's templates were, and a row the
// porter can't translate through yet says why.
func TestBindingsV2ItemsSpellV1Templates(t *testing.T) {
	path := t.TempDir() + "/engine-bindings.json"
	text := `{"schema": "flint.engine-bindings/2", "bindings": {
  "a.B#park()": {"d": "parkCurrent", "module": "m", "args": [false, {"long": 0}]},
  "a.B#of(Locale)": {"d": "f", "module": "m", "args": [{"call": "LocaleId.of", "args": ["$1"]}, {"cast": "Thread", "of": "$0"}, null, 7, "s\"q"]},
  "a.B#none()": {"d": "true", "module": "m", "args": []},
  "a.B#fd()": {"d": "f", "module": "m", "args": [{"field": "fd"}]},
  "a.B#clamp()": {"d": "f", "module": "m", "args": [], "result": {"clamp": [0, 1]}},
  "a.B#doc()": {"d": "f", "module": "m", "status": "doc", "prose": "fd, a one-byte buffer"}}}`
	if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	b := LoadBindings(path)
	for key, want := range map[string]string{"a.B#park()": "false, 0L",
		"a.B#of(Locale)": `LocaleId.of($1), cast(Thread) $0, null, 7, "s\"q"`, "a.B#none()": ""} {
		if b[key].Args != want || b[key].Waits != "" {
			t.Errorf("%s: %q %q", key, b[key].Args, b[key].Waits)
		}
	}
	for key, why := range map[string]string{"a.B#fd()": `{"field": "fd"}`, "a.B#clamp()": "result rule",
		"a.B#doc()": "status doc): fd, a one-byte buffer"} {
		if !strings.Contains(b[key].Waits, why) {
			t.Errorf("%s: %q", key, b[key].Waits)
		}
		if _, err := resolveRow(key, b[key]); err == nil || !strings.Contains(err.Error(), why) {
			t.Errorf("%s: %v", key, err)
		}
	}
}

// TestTheEngineBindingTableLoads: the checked-in table is v2 and every row loads.
func TestTheEngineBindingTableLoads(t *testing.T) {
	b := LoadBindings("../../../../api/port-plan/engine-bindings.json")
	if len(b) == 0 || b["java.lang.Object#wait()"].Args != "$0, 0L" ||
		b["sun.util.locale.provider.LocaleProviderAdapter#getAdapter(Class,Locale)"].Args != "LocaleId.of($2)" {
		t.Error("engine-bindings.json")
	}
}

// boundEnv is a translator environment over the checked-in binding table, whose modules are the tree's own sources
// (flint:conc's word and slot) or the texts above.
func boundEnv(t *testing.T) (*typeEnv, *Universe) {
	t.Helper()
	root := repoRoot(t)
	u := newFakeUniverse(map[string]*TypeEntry{}, map[string]*Row{}, map[string]*Plan{})
	u.Bindings = LoadBindings(root + "/api/port-plan/engine-bindings.json")
	u.Bodies = &BodyTranslator{DeclaredKind: func(module string) string {
		if text, ok := bindingModules[module]; ok {
			return text
		}
		path := root + "/packages/conc/source/" + strings.ReplaceAll(module, ".", "/") + ".d"
		if strings.HasPrefix(module, "flint.conc.") {
			if raw, err := os.ReadFile(path); err == nil {
				return string(raw)
			}
		}
		return ""
	}}
	scope := &Scope{U: u, Package: "java.util.concurrent.locks", Used: newUsed(), TypeVariables: map[string]bool{},
		Imports: map[string]string{}}
	return &typeEnv{u: u, ctx: &context{typeID: "java.util.concurrent.locks.AbstractQueuedSynchronizer",
		decl: &TypeDecl{}, scope: scope, u: u}}, u
}

// TestBoundCalleesKeepJavasDispatch is the jtree cross-check's AbstractQueuedSynchronizer finding: U.park(false,
// nanos) binds to parkCurrent with the receiver U dropped, and javac resolves it as an instance call of Unsafe. The
// translator's callee said static, the cross-check's two "static" disagreements. A row whose receiver is dropped
// ("receiver": "ignore") or named ($0) binds an instance method; any other row a static one.
func TestBoundCalleesKeepJavasDispatch(t *testing.T) {
	env, u := boundEnv(t)
	for key, static := range map[string]bool{
		"jdk.internal.misc.Unsafe#park(boolean,long)": false, "jdk.internal.misc.Unsafe#unpark(Object)": false,
		"java.lang.VirtualThreads#park()": true, "java.lang.Object#wait(long)": false,
	} {
		if u.Bindings[key] == nil {
			t.Fatalf("no row %s", key)
		}
		if got := !u.Bindings[key].Instance(); got != static {
			t.Errorf("%s: static %v, want %v", key, got, static)
		}
	}
	owner, name := "jdk.internal.misc.Unsafe", "park"
	callees, err := env.boundOwner(owner, name)
	if err != nil || len(callees) != 1 {
		t.Fatalf("%v %v", callees, err)
	}
	if c := callees[0]; c.Static || c.Template != "parkCurrent($1, $2)" {
		t.Errorf("U.park's callee: static %v, template %q", c.Static, c.Template)
	}
	callees, err = env.boundOwner("java.lang.VirtualThreads", "park")
	if err != nil || len(callees) != 2 || !callees[0].Static || !callees[1].Static {
		t.Errorf("VirtualThreads.park: %v %v", callees, err)
	}
}

// TestAtomicBindingRows: B47's rows ("on") load, the translator refuses them (the IR's calls pass lowers them), and the
// IR's bridge reads each one's ProcessWord and ProcessSlot members from the flint:conc sources that declare them.
func TestAtomicBindingRows(t *testing.T) {
	env, u := boundEnv(t)
	d := &envDecls{env: env}
	on := 0
	for key, b := range u.Bindings {
		if b.On == nil {
			continue
		}
		on++
		if !strings.Contains(b.Waits, "B47") || !b.Instance() {
			t.Errorf("%s: waits %q, instance %v", key, b.Waits, b.Instance())
		}
		f, why, ok := d.atomic(key)
		if !ok || why != nil || f.Atomic == nil || f.Atomic.Word == "" && f.Atomic.Slot == "" {
			t.Errorf("%s: %+v %v %v", key, f, why, ok)
		}
	}
	if on < 60 {
		t.Errorf("%d B47 rows", on)
	}
	for key, want := range map[string]ir.AtomicFact{
		"jdk.internal.misc.Unsafe#compareAndSetInt(Object,long,int,int)": {Word: "compareAndSet", Storage: "$2",
			Of: "$1", Args: []string{"$3", "$4"}},
		"jdk.internal.misc.Unsafe#getAndAddInt(Object,long,int)": {Word: "getAndAddInt", Storage: "$2", Of: "$1",
			Args: []string{"$3"}},
		"jdk.internal.misc.Unsafe#weakCompareAndSetReference(Object,long,Object,Object)": {Slot: "compareAndSet",
			Storage: "$2", Of: "$1", Args: []string{"$3", "$4"}},
		"jdk.internal.misc.Unsafe#getReferenceVolatile(Object,long)": {Slot: "getVolatile", Storage: "$2", Of: "$1"},
		"java.lang.invoke.VarHandle#getVolatile(Object[])":           {Word: "get", Slot: "getVolatile", Storage: "$0"},
		"java.lang.invoke.VarHandle#getAndAdd(Object[])": {Word: "getAndAdd", Int: "getAndAddInt", Storage: "$0",
			Args: []string{"$1"}},
		"java.lang.invoke.VarHandle#compareAndExchange(Object[])": {Slot: "compareAndExchange", Storage: "$0",
			Args: []string{"$1", "$2"}},
	} {
		f, why, _ := d.atomic(key)
		if why != nil || f == nil || fmt.Sprint(*f.Atomic) != fmt.Sprint(want) ||
			strings.Join(f.Attrs, " ") != "nothrow @nogc" {
			t.Errorf("%s: %+v %v", key, f, why)
		}
	}
	// a VarHandle element spelled with varargs finds the Object[] row
	if _, why, ok := d.atomic("java.lang.invoke.VarHandle#compareAndSet(Object...)"); !ok || why != nil {
		t.Error("VarHandle#compareAndSet(Object...)", why)
	}
	// a row whose module the tree lacks is refused with the reason
	u.Bodies.DeclaredKind = func(string) string { return "" }
	if _, why, ok := d.atomic("jdk.internal.misc.Unsafe#compareAndSetInt(Object,long,int,int)"); !ok || why == nil ||
		!strings.Contains(why.Detail, "flint.conc.word is not in the tree") {
		t.Errorf("missing module: %v", why)
	}
}

// TestLibraryBindingsTypePrimitivesAndCarryAttrs: in the whole-library compile a binding's primitive parameter is its
// JVM letter, so an int or double argument passes (it used to be "?", which refuses every primitive argument), a
// reference stays "?" for the engine's D signature to check, and the row's "attrs" are the callee's, so a caller
// keeps pure nothrow @nogc through a binding.
func TestLibraryBindingsTypePrimitivesAndCarryAttrs(t *testing.T) {
	for key, want := range map[string]string{
		"java.lang.Double#doubleToRawLongBits(double)":                              "D",
		"sun.util.calendar.CalendarUtils#floorDivide(int,int,int[])":                "I I ?",
		"jdk.internal.util.ArraysSupport#mismatch(boolean[],int,boolean[],int,int)": "? I ? I I",
		"jdk.internal.misc.Blocker#end(long)":                                       "J",
		"jdk.internal.misc.Blocker#begin(boolean)":                                  "Z",
		"x.Y#f(char,byte,short,float,String,Object)":                                "C B S F ? ?",
		"jdk.internal.misc.VM#isBooted()":                                           "",
	} {
		if got := strings.Join(libraryBindingParams(key), " "); got != want {
			t.Errorf("%s: %q, want %q", key, got, want)
		}
	}
	l := g9Library()
	l.u = &Universe{Bindings: map[string]*Binding{"java.lang.Double#doubleToRawLongBits(double)": {
		D: "doubleToRawLongBits", Module: "flint.engine.aot.floatbits", Args: "$1",
		Attrs: []string{"pure", "nothrow", "@nogc"}}}}
	l.calls.texts = map[string]string{"flint.engine.aot.floatbits": "module flint.engine.aot.floatbits;\n@safe:\n" +
		"long doubleToRawLongBits(double value) pure nothrow @nogc\n{\n    return 0;\n}\n"}
	l.calls.elements = map[string]string{"M:java.lang.Double.doubleToRawLongBits(D)J": "java.lang.Double#doubleToRawLongBits(double)"}
	f, r := l.calls.Callee(&ir.Node{K: "Type", Sym: "T:java.lang.Math"}, "M:java.lang.Double.doubleToRawLongBits(D)J", "")
	if r != nil || f == nil || f.Template != "doubleToRawLongBits($1)" || strings.Join(f.Params, " ") != "D" ||
		strings.Join(f.Attrs, " ") != "pure nothrow @nogc" || !f.Static {
		t.Fatalf("bound callee: %+v %+v", f, r)
	}
}
