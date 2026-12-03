// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

// R27: generic types and generic methods as D templates, as the JDK hand ports declare them.

import (
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

func TestTypeParametersParseNamesAndFirstBounds(t *testing.T) {
	got := TypeParameters("<K extends Comparable<? super K>, V, T extends Object & Comparable<? super T>, @A E>")
	want := []TypeParameter{{"K", "Comparable<? super K>"}, {"V", ""}, {"T", "Object"}, {"E", ""}}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("%#v", got)
	}
	if got := TypeParameterNames(""); got != nil {
		t.Error(got)
	}
	if got := templateParameterList([]string{"K", "V"}); got != "(K, V)" {
		t.Error(got)
	}
	if got := templateArguments([]string{"E"}); got != "!E" {
		t.Error(got)
	}
	for args, want := range map[string]string{"K|V": "!(K, V)", "byte[]": "!(byte[])", "Map!(K, V)": "!(Map!(K, V))"} {
		if got := templateArguments(strings.Split(args, "|")); got != want {
			t.Errorf("%s: %s", args, got)
		}
	}
}

func TestDeclaredArityReadsHandTemplates(t *testing.T) {
	dir := t.TempDir()
	write := func(name, text string) Place {
		path := filepath.Join(dir, name)
		if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
		return Place{dir, path}
	}
	index := Index{
		"flint.java.util": {write("util.d", "module flint.java.util;\npublic import flint.java.util.leaf : Leaf;\n"+
			"/// class Iterator in a comment\ninterface Iterator(T)\n{\n}\nclass HashMap(K, V) : Map!(K, V) {}\n"+
			"abstract class EventListenerProxy(T = EventListener) {}\nstruct Plain {}\nalias Entry = MapEntry;\n"+
			"class Tuple(Args...) {}\n")},
		"flint.java.util.leaf": {write("leaf.d", "module flint.java.util.leaf;\nfinal class Leaf(A, B = int)\n{\n}\n")},
	}
	for name, want := range map[string][3]int{"Iterator": {1, 1, 1}, "HashMap": {2, 2, 1},
		"EventListenerProxy": {0, 1, 1}, "Plain": {0, 0, 1}, "Entry": {0, 0, 0}, "Tuple": {0, -1, 1},
		"Leaf": {1, 2, 1}, "Missing": {0, 0, 0}} {
		min, max, ok := declaredArity(index, "flint.java.util", name, 0)
		got := [3]int{min, max, 0}
		if ok {
			got[2] = 1
		}
		if got != want {
			t.Errorf("%s: %v", name, got)
		}
	}
}

const boxJava = `package java.util;

import java.util.function.Consumer;
import java.util.concurrent.Future;

/** A box of {@code E}. */
public abstract class Box<E extends Comparable<? super E>> extends AbstractThing<E> implements Iterator<E>, Holder<Box<E>> {

    protected transient int modCount;

    protected Box() { }

    public abstract E first();

    public abstract boolean addAll(Iterator<? extends E> items);

    public abstract Future<?> pending();

    public abstract Holder<?> anyHolder();

    public static <E> Box<E> of(E value) { return null; }

    public static <T, U> Box<T> pair(T t, U u) { return null; }

    public final <R> R apply(Consumer<? super E> action, R result) { return result; }

    public <R> R map(Consumer<? super E> action) { return null; }

    private static <S> S hidden(S s) { return s; }

    public abstract Comparable raw();
}
`

const storeJava = `package java.util;

public class Store<K, V> {

    private V value;

    protected K key;

    public Store() { }

    public V get() { return value; }
}
`

func newGenericFixture(t *testing.T) (*Universe, map[string]*Item) {
	helper := helperPath(t)
	types := map[string]*TypeEntry{}
	add := func(id, kind string, params ...string) {
		mt := manifestType(id, kind, headPart(id), nil)
		mt.TypeParameters = params
		types[id] = &TypeEntry{"openjdk", "21", mt}
	}
	add("java.util.Box", "class", "E extends Comparable<? super E>")
	add("java.util.Store", "class", "K", "V")
	add("java.util.AbstractThing", "class", "T")
	add("java.util.Iterator", "interface", "E")
	add("java.util.Holder", "interface", "H extends Marker")
	add("java.util.Marker", "interface")
	add("java.util.function.Consumer", "interface", "T")
	add("java.util.concurrent.Future", "interface", "V")
	add("java.lang.Comparable", "interface", "T")
	add("java.lang.Object", "class")
	rows := map[string]*Row{
		"java.util.Box":               {Status: "predicted", D: sp("flint.java.util.box.Box"), Predicted: true},
		"java.util.Store":             {Status: "predicted", D: sp("flint.java.util.store.Store"), Predicted: true},
		"java.util.AbstractThing":     {Status: "predicted", D: sp("flint.java.util.abstractthing.AbstractThing"), Predicted: true},
		"java.util.Holder":            {Status: "predicted", D: sp("flint.java.util.holder.Holder"), Predicted: true},
		"java.util.Marker":            row("flint.java.util.marker.Marker"),
		"java.util.Iterator":          row("flint.java.util.Iterator"),
		"java.util.function.Consumer": row("flint.java.util.function_.consumer.Consumer"),
		"java.util.concurrent.Future": row("flint.java.util.concurrent.future.Future"),
		"java.lang.Comparable":        row("flint.java.lang.Comparable"),
	}
	u := newFakeUniverse(types, rows, map[string]*Plan{})
	// The hand ports' templates, as the index finds them in the repository.
	u.templates.once.Do(func() {
		u.templates.cache = map[string][3]int{"flint.java.util.Iterator": {1, 1, 1},
			"flint.java.util.function_.consumer.Consumer": {1, 1, 1},
			"flint.java.util.concurrent.future.Future":    {1, 1, 1}, "flint.java.lang.Comparable": {1, 1, 1}}
	})
	dir := t.TempDir()
	items := map[string]*Item{}
	p := &Porter{U: u, Helper: NewHelper(helper)}
	for name, source := range map[string]string{"Box": boxJava, "Store": storeJava} {
		path := filepath.Join(dir, name+".java")
		if err := os.WriteFile(path, []byte(source), 0o644); err != nil {
			t.Fatal(err)
		}
		u.Sources["java.util."+name] = path
		item, err := p.Read("openjdk", "21", "java.util."+name, "class")
		if err != nil {
			t.Fatal(err)
		}
		item.DefaultPlan = DefaultPlan(item)
		items[name] = item
	}
	return u, items
}

func TestGenericTypeIsATemplateWithTemplateBasesAndMembers(t *testing.T) {
	u, items := newGenericFixture(t)
	d, err := Derive(items["Box"], u, Facts{}, nil, false)
	if err != nil {
		t.Fatal(err)
	}
	contains(t, d.Text, "abstract class Box(E) : AbstractThing!E, Iterator!E, Holder!(Box!E)\n{\n")
	contains(t, d.Text, "    abstract E first();")
	contains(t, d.Text, "    abstract bool addAll(Iterator!E items);")
	// An unbounded wildcard is the parameter's bound, or Object (R27).
	contains(t, d.Text, "    abstract Future!Object pending();")
	contains(t, d.Text, "    abstract Holder!Marker anyHolder();")
	if !reflect.DeepEqual(d.TypeParams, []string{"E"}) {
		t.Error(d.TypeParams)
	}
	for element, want := range map[string]RowStatus{
		"java.util.Box":                   {"ported", []string{}},
		"java.util.Box#first()":           {"ported", []string{}},
		"java.util.Box#pending()":         {"adapted", []string{"R27"}},
		"java.util.Box#anyHolder()":       {"adapted", []string{"R27"}},
		"java.util.Box#addAll(Iterator)":  {"ported", []string{}},
		"java.util.Box#of(E)":             {"ported", []string{}},
		"java.util.Box#apply(Consumer,R)": {"ported", []string{}},
	} {
		if got := d.Rows[element]; !reflect.DeepEqual(got, want) {
			t.Errorf("%s: %v", element, got)
		}
	}
	for _, name := range []string{"Iterator", "Future", "Marker", "Holder", "AbstractThing", "Consumer"} {
		if _, ok := d.Imports.M[name]; !ok {
			t.Errorf("no import of %s: %v", name, d.Imports.M)
		}
	}
}

func TestGenericMethodsFollowR27(t *testing.T) {
	u, items := newGenericFixture(t)
	d, err := Derive(items["Box"], u, Facts{}, nil, false)
	if err != nil {
		t.Fatal(err)
	}
	// A static method binds the parameter named like the type's; the others stay its own.
	contains(t, d.Text, "    static Box!E of(E value)\n")
	contains(t, d.Text, "    static Box!T pair(T, U)(T t, U u)\n")
	// A final generic method is a member template; a virtual one stays pending.
	contains(t, d.Text, "    final R apply(R)(Consumer!E action, R result)\n")
	if got := d.Pending["java.util.Box#map(Consumer)"]; got != "a generic virtual method (R27: D templates are not virtual)" {
		t.Error(got)
	}
	// D has no raw types.
	if got := d.Pending["java.util.Box#raw()"]; got != "raw generic type java.lang.Comparable" {
		t.Error(got)
	}
	// A private member template is derived but not probed: the probe module could not see it.
	contains(t, d.Text, "    private static S hidden(S)(S s)\n")
	if want := []probeMember{{"pair", 2}, {"apply", 1}}; !reflect.DeepEqual(d.probes, want) {
		t.Error(d.probes)
	}
}

func TestGenericStorageStaysErased(t *testing.T) {
	u, items := newGenericFixture(t)
	_, err := Derive(items["Store"], u, Facts{}, nil, false)
	if err == nil || err.Error() != "templated storage (jdk-port rule 3): a field over V" {
		t.Fatal(err)
	}
	// Without the private field, the protected one is pending and the type is declared.
	item := *items["Store"]
	decl := *item.Class
	decl.Fields = decl.Fields[1:]
	item.Class = &decl
	d, err := Derive(&item, u, Facts{}, nil, false)
	if err != nil {
		t.Fatal(err)
	}
	contains(t, d.Text, "class Store(K, V)\n{\n")
	if got := d.Pending["java.util.Store#key"]; got != "templated storage (jdk-port rule 3): a field over K" {
		t.Error(got)
	}
	contains(t, d.Text, "    V get()\n")
}

func TestGenericReferencesCheckTheDTemplate(t *testing.T) {
	u, items := newGenericFixture(t)
	scope := items["Box"].Scope
	scope.Used = newUsed()
	u.templates.cache["flint.java.util.concurrent.future.Future"] = [3]int{2, 2, 1}
	if _, err := DType("Future<E>", false, scope, Rules{}, false, true); err == nil ||
		err.Error() != "generic type Future<...>: flint.java.util.concurrent.future.Future takes 2 template arguments, not 1" {
		t.Error(err)
	}
	u.templates.cache["flint.java.util.concurrent.future.Future"] = [3]int{0, 0, 1}
	if _, err := DType("Future<E>", false, scope, Rules{}, false, true); err == nil ||
		err.Error() != "generic type Future<...>: flint.java.util.concurrent.future.Future is not a D template" {
		t.Error(err)
	}
	// An unknown declaration (an alias) is trusted; the compile check instantiates it.
	u.templates.cache["flint.java.util.concurrent.future.Future"] = [3]int{0, 0, 0}
	if got, err := DType("Future<E[]>", false, scope, Rules{}, false, true); err != nil || got != "Future!(E[])" {
		t.Error(got, err)
	}
	// A type variable of an enclosing type stays refused; the type's own resolves.
	scope.TypeVariables["X"] = true
	if _, err := DType("X", false, scope, Rules{}, false, true); err == nil || err.Error() != "type variable X" {
		t.Error(err)
	}
	if got, err := DType("E[]", true, scope, Rules{}, false, true); err != nil || got != "E[]" {
		t.Error(got, err)
	}
}

func TestDescriptionsOfTemplateInstances(t *testing.T) {
	u, _ := newGenericFixture(t)
	if got := describedSymbol(u, "java.util.Iterator", u.Rows["java.util.Iterator"]); got != "flint.java.util.Iterator!(Object)" {
		t.Error(got)
	}
	if got := describedSymbol(u, "java.util.Marker", u.Rows["java.util.Marker"]); got != "flint.java.util.marker.Marker" {
		t.Error(got)
	}
	text := "ArrayList base flint.java.util.AbstractList!(Object, Object).AbstractList\n" +
		"ArrayList implements flint.java.util.List!(Object)\n" +
		"ArrayList.__ctor#0 public @safe ArrayList!(Object)(int initialCapacity) @safe\n"
	want := "ArrayList base flint.java.util.AbstractList!(Object,Object)\n" +
		"ArrayList implements flint.java.util.List!(Object)\n" +
		"ArrayList.__ctor#0 public @safe ArrayList(int initialCapacity) @safe\n"
	if got := normalizeDescription("flint.java.util.ArrayList!(Object)", text); got != want {
		t.Error(got)
	}
	if got := ConstructorParameters(want, lastPart(plainSymbol("flint.java.util.ArrayList!(Object)"))); !reflect.DeepEqual(got, [][]string{{"int initialCapacity"}}) {
		t.Error(got)
	}
}

func TestCompileCheckAttributesIndirectErrors(t *testing.T) {
	diagnostics := "/hand/javaobject.d(22): Error: no property `equals` for `this` of type `C`\n" +
		"/overlay/c.d(77):        class `C` defined here\n" +
		"/overlay/c.d(79):        parent scope from here: `mixin JavaObject!()`\n" +
		"/overlay/c.d(12): Error: undefined identifier `X`\n" +
		"/overlay/c.d(90):        instantiated from here\n"
	got := indirectCulprits(diagnostics, "/overlay/c.d", func(n int) string {
		if n > 70 {
			return "java.text.C"
		}
		return ""
	})
	if want := [][2]string{{"java.text.C", "Error: no property `equals` for `this` of type `C`"}}; !reflect.DeepEqual(got, want) {
		t.Error(got)
	}
	probe := "/scratch/porter_instances_0.d"
	got = probeCulprits(probe+"(3): Error: template instance `X!(Object)` does not match\n", probe,
		map[int]string{3: "java.util.X"})
	if want := [][2]string{{"java.util.X", "Error: template instance `X!(Object)` does not match"}}; !reflect.DeepEqual(got, want) {
		t.Error(got)
	}
}

func TestATypeTheBatchDerivesMapsItself(t *testing.T) {
	u, items := newGenericFixture(t)
	delete(u.Rows, "java.util.Box") // not (or no longer) in the batch's predictions
	scope := items["Box"].Scope
	scope.Used = newUsed()
	if _, err := DType("Box<E>", false, scope, Rules{}, false, true); err == nil {
		t.Fatal("an unmapped type resolved")
	}
	symbol := "flint.java.util.box.Box"
	scope.SelfRow = &Row{Status: "predicted", D: &symbol, Predicted: true}
	defer func() { scope.SelfRow = nil }()
	if got, err := DType("Box<E>", false, scope, Rules{}, false, true); err != nil || got != "Box!E" {
		t.Error(got, err)
	}
	// The rulebook import pass imports Set and List itself; the scope doesn't record them twice.
	useSymbol(scope, "Set", "flint.java.util.Set")
	useSymbol(scope, "Set", "flint.example.Set")
	if got := scope.Used.M["Set"]; got != "flint.example.Set" {
		t.Error(scope.Used.M)
	}
}

func TestStrippedJavaObjectNeedsEqualsAndHashCode(t *testing.T) {
	f := newSkeletonFixture(t)
	hash := "org.springframework.example.Counter#hashCode()"
	filled := map[string][]string{hash: {"return this.count;"}}
	// equals(Object) is stripped, hashCode written: R11's mixin would call a missing equals.
	d := f.derive(t, "Counter", Facts{}, filled, true)
	contains(t, d.Text, "    int hashCode()\n")
	lacks(t, d.Text, "mixin JavaObject;")
	d = f.derive(t, "Counter", Facts{Members: map[string]bool{"equals": true}}, filled, true)
	contains(t, d.Text, "mixin JavaObject;")
	// Without --strip-pending both are declared, as before.
	contains(t, f.derive(t, "Counter", Facts{}, nil, false).Text, "mixin JavaObject;")
}

// A member whose signature names a type the owning DUB package cannot reach stays pending, and the type still
// derives; nothing it would import from that package is recorded (Spring's Cache#retrieve and CompletableFuture).
func TestUnreachableSignatureTypeLeavesTheMemberPending(t *testing.T) {
	u, items := newGenericFixture(t)
	item := items["Box"]
	asked := map[string]bool{}
	item.Scope.Unreachable = func(module string) string {
		asked[module] = true
		if module == "flint.java.util.concurrent.future" {
			return "java-concurrent-exec"
		}
		return ""
	}
	d, err := Derive(item, u, Facts{}, nil, false)
	if err != nil {
		t.Fatal(err)
	}
	if got := d.Pending["java.util.Box#pending()"]; got != "type in an unreachable package: java-concurrent-exec" {
		t.Errorf("pending(): %q", got)
	}
	if strings.Contains(d.Text, "pending();") {
		t.Error("the unreachable member is declared")
	}
	if _, ok := d.Imports.M["Future"]; ok {
		t.Errorf("Future is imported: %v", d.Imports.M)
	}
	contains(t, d.Text, "    abstract E first();")
	contains(t, d.Text, "    abstract Holder!Marker anyHolder();")
	if !asked["flint.java.util.concurrent.future"] {
		t.Errorf("the guard was not consulted: %v", asked)
	}
	// Only that member moved: a reachable or unknown module changes nothing, and the type itself is exempt.
	item.Scope.Unreachable = nil
	base, err := Derive(item, u, Facts{}, nil, false)
	if err != nil {
		t.Fatal(err)
	}
	if len(d.Pending) != len(base.Pending)+1 || base.Pending["java.util.Box#pending()"] != "" {
		t.Errorf("guarded %v, unguarded %v", d.Pending, base.Pending)
	}
	item.Scope.Unreachable = func(string) string { return "" }
	d, err = Derive(item, u, Facts{}, nil, false)
	if err != nil || !reflect.DeepEqual(d.Pending, base.Pending) || d.Text != base.Text {
		t.Fatal(err, d.Pending)
	}
	contains(t, d.Text, "    abstract Future!Object pending();")
	item.Scope.Unreachable = func(string) string { return "everything" }
	if err := reachGuard(item.Scope, item.Scope.Self, "flint.java.util.box.Box"); err != nil {
		t.Error(err)
	}
	if err := reachGuard(&Scope{}, "java.util.X", "flint.x.X"); err != nil {
		t.Error(err)
	}
}
