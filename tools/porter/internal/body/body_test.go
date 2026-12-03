// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import (
	"math"
	"os"
	"strings"
	"testing"
)

// fakeEnv is the class of testdata/Sample.java.
type fakeEnv struct{}

func (fakeEnv) Field(name string) (*Var, error) {
	switch name {
	case "count":
		return &Var{D: "count", Type: TInt, Member: "p.Sample#count"}, nil
	case "LIMIT":
		return &Var{D: "LIMIT", Type: TInt, Final: true, Static: true, Member: "p.Sample#LIMIT"}, nil
	case "value":
		return &Var{D: "value", Type: JType{Kind: Ref, Name: AnyName()}, Member: "p.Sample#value"}, nil
	}
	return nil, Refuse("inherited or outer field", "%s", name)
}

func (fakeEnv) StaticField(typeID, name string) (*Var, error) {
	return nil, Refuse("unknown static field", "%s.%s", typeID, name)
}

func (fakeEnv) TypeName(name string) (string, bool) {
	switch name {
	case "NullPointerException":
		return "java.lang.NullPointerException", true
	case "Sample":
		return "p.Sample", true
	}
	return "", false
}

func (fakeEnv) Type(text string) (JType, error) {
	if t, ok := ParsePrimitive(text); ok {
		return t, nil
	}
	switch text {
	case "String":
		return TString, nil
	case "Object":
		return JType{Kind: Ref, Name: "java.lang.Object"}, nil
	case "Sample":
		return JType{Kind: Ref, Name: "p.Sample"}, nil
	}
	return JType{}, Refuse("unresolved type", "%s", text)
}

func (fakeEnv) D(t JType) (string, error) {
	switch t.Kind {
	case Prim:
		return PrimD(t.Name), nil
	case Str:
		return "string", nil
	case Ref:
		if t.Name == "p.Sample" {
			return "Sample", nil
		}
	}
	return "", Refuse("type", "%s", t)
}

func (fakeEnv) Methods(typeID, name string, static bool) ([]*Callee, error) {
	if typeID == "java.lang.Object" && name == "hashCode" && !static {
		return []*Callee{{D: "hashCode", Returns: TInt, Attrs: All}}, nil
	}
	return nil, Refuse("unknown method", "%s", name)
}

func (fakeEnv) Constructors(typeID string) ([]*Callee, error) {
	if typeID != "java.lang.NullPointerException" {
		return nil, Refuse("no constructor", "%s", typeID)
	}
	return []*Callee{{D: "NullPointerException", Ctor: true, Attrs: Attrs{Pure: true, Nothrow: true}},
		{D: "NullPointerException", Ctor: true, Params: []JType{TString}, Attrs: Attrs{Pure: true, Nothrow: true}}}, nil
}

func (fakeEnv) Import(module, name string) {}

func (fakeEnv) Delegations(self bool) ([]*Callee, func([]string) ([]string, error), error) {
	return nil, nil, Refuse("no constructor", "")
}

func (fakeEnv) ValueType(typeID string) bool { return false }

func (fakeEnv) Bound(receiver, name string) ([]*Callee, error) {
	switch {
	case receiver == "U" && name == "park":
		return []*Callee{{D: "parkCurrent", Template: "parkCurrent($1, $2)", Params: []JType{TBoolean, TLong},
			Returns: TVoid, Static: true}}, nil
	case receiver == "java.lang.Object" && name == "wait":
		return []*Callee{{D: "monitorWait", Template: "monitorWait($0, $1)", Params: []JType{TLong},
			Returns: TVoid, Static: true, Element: "java.lang.Object#wait(long)"}}, nil
	case receiver == "java.lang.Object" && name == "monitorenter":
		return []*Callee{{D: "enterSynchronized", Template: "enterSynchronized($0)", Returns: TVoid, Static: true,
			Element: "java.lang.Object#monitorenter()"}}, nil
	case receiver == "java.lang.Object" && name == "monitorexit":
		return []*Callee{{D: "exitSynchronized", Template: "exitSynchronized($0)", Returns: TVoid, Static: true,
			Element: "java.lang.Object#monitorexit()"}}, nil
	case receiver == "java.lang.Object" && name == "notifyAll":
		return []*Callee{{D: "monitorNotifyAll", Template: "monitorNotifyAll($0)", Returns: TVoid, Static: true,
			Element: "java.lang.Object#notifyAll()"}}, nil
	}
	return nil, nil
}

func (fakeEnv) NullCheck() (string, string) {
	return "flint.java.internal.nullcheck", "throwNullPointerException"
}

func sample(t *testing.T) *File {
	t.Helper()
	raw, err := os.ReadFile("testdata/Sample.bodies.json")
	if err != nil {
		t.Fatal(err)
	}
	f, err := Parse(raw)
	if err != nil {
		t.Fatal(err)
	}
	return f
}

func translate(t *testing.T, name string, m Member) (*Result, error) {
	t.Helper()
	for _, b := range sample(t).Bodies {
		if b.Name == name {
			m.This = "p.Sample"
			return Translate(fakeEnv{}, b.AST, m)
		}
	}
	t.Fatalf("no body %s", name)
	return nil, nil
}

func ints1(names ...string) []Param {
	var out []Param
	for _, n := range names {
		out = append(out, Param{Name: n, D: n, Type: TInt})
	}
	return out
}

func TestReturnsAndIfElse(t *testing.T) {
	r, err := translate(t, "clamp", Member{Params: ints1("v"), Returns: TInt, Static: true})
	if err != nil {
		t.Fatal(err)
	}
	want := "if (v < 0)\n{\n    return 0;\n}\nelse if (v > LIMIT)\n{\n    return LIMIT;\n}\nreturn v;"
	if got := strings.Join(r.Lines, "\n"); got != want {
		t.Fatalf("got\n%s\nwant\n%s", got, want)
	}
	if r.Attrs != All {
		t.Fatalf("attrs %v", r.Attrs)
	}
	if strings.Join(r.Rules, " ") != "B1 B2 B3 B5 B7" {
		t.Fatalf("rules %v", r.Rules)
	}
}

func TestShiftsMaskAndLiteralsKeepJavaValues(t *testing.T) {
	params := []Param{{Name: "x", D: "x", Type: TInt}, {Name: "y", D: "y", Type: TLong}, {Name: "s", D: "s", Type: TInt}}
	r, err := translate(t, "bits", Member{Params: params, Returns: TInt, Static: true})
	if err != nil {
		t.Fatal(err)
	}
	got := strings.Join(r.Lines, "\n")
	for _, want := range []string{"int a = x << (s & 31);", "long b = y >>> 3;", "int c = x >>> 8;",
		"return (((a + (cast(int) b)) + (c / 4)) + (-1)) + 15;"} {
		if !strings.Contains(got, want) {
			t.Fatalf("missing %q in\n%s", want, got)
		}
	}
}

func TestCharTernaryCastsToJavaResultType(t *testing.T) {
	r, err := translate(t, "upper", Member{Params: []Param{{Name: "c", D: "c", Type: TChar}}, Returns: TChar,
		Static: true})
	if err != nil {
		t.Fatal(err)
	}
	want := "return ((c >= wchar('a')) && (c <= wchar('z'))) ? (cast(wchar) (c - 32)) : c;"
	if got := strings.Join(r.Lines, "\n"); got != want {
		t.Fatalf("got\n%s\nwant\n%s", got, want)
	}
}

func TestLoops(t *testing.T) {
	r, err := translate(t, "loops", Member{Params: ints1("n"), Returns: TInt, Static: true})
	if err != nil {
		t.Fatal(err)
	}
	got := strings.Join(r.Lines, "\n")
	for _, want := range []string{"for (int i = 0; i < n; i++)", "continue;", "sum += i;", "while (sum > 100)",
		"sum -= 7;"} {
		if !strings.Contains(got, want) {
			t.Fatalf("missing %q in\n%s", want, got)
		}
	}
}

func TestSwitchFallThroughIsExplicit(t *testing.T) {
	r, err := translate(t, "sw", Member{Params: ints1("k"), Returns: TInt, Static: true})
	if err != nil {
		t.Fatal(err)
	}
	got := strings.Join(r.Lines, "\n")
	for _, want := range []string{"case 1:\n    r = 10;\n    goto case;", "case 3:\ncase 4:\n    return -1;",
		"default:\n    r = 5;\n    break;"} {
		if !strings.Contains(got, want) {
			t.Fatalf("missing %q in\n%s", want, got)
		}
	}
}

func TestStringsAreUTF8AndLiteralConcatenationFolds(t *testing.T) {
	r, err := translate(t, "text", Member{Params: []Param{{Name: "b", D: "b", Type: TBoolean}}, Returns: TString,
		Static: true})
	if err != nil {
		t.Fatal(err)
	}
	// "no" + "\t" is one Java constant: one D literal, which dfmt can wrap
	if got := strings.Join(r.Lines, "\n"); got != "return b ? \"yes\\u00E9\" : \"no\\t\";" {
		t.Fatalf("got %s", got)
	}
	if !r.Attrs.NoGC || !r.Attrs.Pure || !r.Attrs.Nothrow {
		t.Fatalf("attrs %v", r.Attrs)
	}
	r, err = translate(t, "tagged", Member{Params: []Param{{Name: "s", D: "s", Type: TString}}, Returns: TString,
		Static: true})
	if err != nil {
		t.Fatal(err)
	}
	if got := strings.Join(r.Lines, "\n"); got != "return (s ~ \"-\") ~ \"x\";" {
		t.Fatalf("got %s", got)
	}
	if r.Attrs.NoGC {
		t.Fatalf("a concatenation with a variable allocates: attrs %v", r.Attrs)
	}
}

func TestInstanceStateIsTheReceiver(t *testing.T) {
	r, err := translate(t, "next", Member{Returns: TInt})
	if err != nil {
		t.Fatal(err)
	}
	if !r.Receiver || strings.Join(r.Refs, " ") != "p.Sample#count" {
		t.Fatalf("receiver %v refs %v", r.Receiver, r.Refs)
	}
	if _, err := translate(t, "next", Member{Returns: TInt, Static: true}); err == nil {
		t.Fatal("an instance field from a static member translated")
	}
}

func TestDivisionAndSaturatingCastsUseFlintsHelpers(t *testing.T) {
	r, err := translate(t, "divide", Member{Params: ints1("a", "b"), Returns: TInt, Static: true})
	if err != nil || strings.Join(r.Lines, "\n") != "return idiv(a, b);" || r.Attrs.Nothrow || !r.Attrs.Pure {
		t.Fatalf("division by a variable: %v %v", r, err)
	}
	r, err = translate(t, "narrow", Member{Params: []Param{{Name: "d", D: "d", Type: TDouble}}, Returns: TInt,
		Static: true})
	if err != nil || strings.Join(r.Lines, "\n") != "return d2i(d);" || r.Attrs != All {
		t.Fatalf("saturating cast: %v %v", r, err)
	}
}

func TestNullGuardOfAStringIsR26AndAssertIsDropped(t *testing.T) {
	params := []Param{{Name: "s", D: "s", Type: TString}, {Name: "o", D: "o", Type: JType{Kind: Ref,
		Name: "java.lang.Object"}}}
	r, err := translate(t, "check", Member{Params: params, Returns: TVoid, Static: true})
	if err != nil {
		t.Fatal(err)
	}
	if len(r.Lines) != 0 || strings.Join(r.Adapted, " ") != "R26" || r.Attrs != All {
		t.Fatalf("lines %v adapted %v attrs %v", r.Lines, r.Adapted, r.Attrs)
	}
}

func TestLiterals(t *testing.T) {
	for text, want := range map[string]string{"0": "0", "017": "15", "0xFFFFFFFF": "-1", "0x7fffffff": "2_147_483_647",
		"0b101": "5", "1_000_000": "1_000_000", "0x8000000000000000L": "long.min", "10L": "10L"} {
		v, long, err := integral(text)
		if err != nil {
			t.Fatal(text, err)
		}
		if got := intD(v, long); got != want {
			t.Errorf("%s: got %s want %s", text, got, want)
		}
	}
	for text, want := range map[string]string{"1.5": "1.5", "1e10": "1.0e+10", "0.1f": "0.1f", "2D": "2.0",
		"0x1.8p1": "3.0"} {
		v, isFloat, err := floating(text)
		if err != nil {
			t.Fatal(text, err)
		}
		if got := floatD(v, isFloat); got != want {
			t.Errorf("%s: got %s want %s", text, got, want)
		}
	}
	units, err := javaString("a\\u00e9\\ud83d\\ude00\\ud800\\101\\n")
	if err != nil {
		t.Fatal(err)
	}
	if got := stringD(utf8Of(units)); got != "\"a\\u00E9\\U0001F600\\uFFFDA\\n\"" {
		t.Errorf("string: %s", got)
	}
	if charD('\'') != `wchar('\'')` || charD(0xd800) != "wchar(0xD800)" {
		t.Error("char literals")
	}
}

func TestOracleInputsAreDeterministicAndCoverEveryValue(t *testing.T) {
	a := Inputs("p.Sample#bits(int,long,int)", []JType{TInt, TLong, TInt})
	b := Inputs("p.Sample#bits(int,long,int)", []JType{TInt, TLong, TInt})
	if len(a) != MaxCases() || strings.Join(a[MaxCases()-1], ",") != strings.Join(b[MaxCases()-1], ",") {
		t.Fatalf("inputs differ or miscount: %d", len(a))
	}
	seen := map[string]bool{}
	for _, c := range a {
		seen[c[0]] = true
	}
	if len(seen) != len(Samples(TInt)) {
		t.Fatalf("not every int sampled: %d", len(seen))
	}
	if n := len(Inputs("x", []JType{TBoolean, TBoolean})); n != 4 {
		t.Fatalf("small product: %d", n)
	}
}

func TestOracleValuesRoundTrip(t *testing.T) {
	nan := doubles(math.NaN())[0]
	if d, _ := DValue(nan, TDouble); d != "double.nan" {
		t.Errorf("nan: %s", d)
	}
	if d, _ := DValue(doubles(math.Copysign(0, -1))[0], TDouble); d != "-0.0" {
		t.Errorf("-0.0: %s", d)
	}
	if d, _ := DValue("-5", TByte); d != "cast(byte) (-5)" {
		t.Errorf("byte: %s", d)
	}
	if j := JavaValue("-5", TByte); j != "(byte)-5" {
		t.Errorf("java byte: %s", j)
	}
	s := StringValue([]uint16{'a', 0xd800})
	if d, _ := DValue(s, TString); d != "\"a\\uFFFD\"" {
		t.Errorf("lone surrogate (R14): %s", d)
	}
	if j := JavaValue(s, TString); j != "\"\\u0061\\ud800\"" {
		t.Errorf("java string: %s", j)
	}
	result := "true"
	text, err := DReplay("p.Sample#f(int)", ReplayTarget{Call: "Sample.f"}, []JType{TInt}, TBoolean,
		[]Case{{Args: []Value{"1"}, Result: &result}, {Args: []Value{"2"}, Throws: "java.lang.IllegalStateException"}},
		func(string) (string, error) { return "IllegalStateException", nil })
	if err != nil {
		t.Fatal(err)
	}
	want := "@(\"port:oracle p.Sample#f(int)\")\nunittest\n{\n    import std.exception : collectException;\n\n" +
		"    static bool threw(E)(Exception e)\n    {\n        return e !is null && typeid(e) is typeid(E);\n    }\n\n" +
		"    assert(Sample.f(1));\n    assert(threw!IllegalStateException(collectException(Sample.f(2))));\n}"
	if text != want {
		t.Fatalf("replay\n%s\nwant\n%s", text, want)
	}
}

func TestStringIsEmptyAndEqualsAreR26(t *testing.T) {
	r, err := translate(t, "empty", Member{Params: []Param{{Name: "s", D: "s", Type: TString}}, Returns: TBoolean,
		Static: true})
	if err != nil {
		t.Fatal(err)
	}
	want := "int unused = 0;\nreturn (s.length == 0) || (s == \"x\");"
	if got := strings.Join(r.Lines, "\n"); got != want || strings.Join(r.Adapted, " ") != "R26" {
		t.Fatalf("got\n%s\nadapted %v", got, r.Adapted)
	}
}

func TestReferenceCallsCheckNullFirst(t *testing.T) {
	obj := JType{Kind: Ref, Name: "java.lang.Object"}
	r, err := translate(t, "hash", Member{Params: []Param{{Name: "o", D: "o", Type: obj}, {Name: "k", D: "k",
		Type: TInt}}, Returns: TInt, Static: true})
	if err != nil {
		t.Fatal(err)
	}
	want := "if (o is null)\n    throwNullPointerException();\nint n = o.hashCode();\nreturn n + k;"
	if got := strings.Join(r.Lines, "\n"); got != want || r.Attrs.Nothrow || !r.Attrs.Pure {
		t.Fatalf("got\n%s\nattrs %v", got, r.Attrs)
	}
	_, err = translate(t, "either", Member{Params: []Param{{Name: "b", D: "b", Type: TBoolean}, {Name: "o", D: "o",
		Type: obj}}, Returns: TBoolean, Static: true})
	if err == nil || !strings.Contains(err.Error(), "conditionally evaluated") {
		t.Fatalf("a check moved out of &&: %v", err)
	}
}

// An unbraced else whose statement needs B22's check first gets braces: the check and the statement together are the
// branch (X509CRLSelector#setDateAndTime's `else this.x = new Date(x.getTime());` ran unconditionally without them).
func TestACheckBeforeAnUnbracedBranchKeepsItInTheBranch(t *testing.T) {
	obj := JType{Kind: Ref, Name: "java.lang.Object"}
	r, err := translate(t, "hashOr", Member{Params: []Param{{Name: "b", D: "b", Type: TBoolean}, {Name: "o", D: "o",
		Type: obj}}, Returns: TInt, Static: true})
	if err != nil {
		t.Fatal(err)
	}
	want := "int n = 0;\nif (b)\n    n = 1;\nelse\n{\n    if (o is null)\n        throwNullPointerException();\n" +
		"    n = o.hashCode();\n}\nreturn n;"
	if got := strings.Join(r.Lines, "\n"); got != want {
		t.Fatalf("got\n%s\nwant\n%s", got, want)
	}
}

func TestEqualsBindsThePatternAndReadsTheOtherField(t *testing.T) {
	r, err := translate(t, "equals", Member{Params: []Param{{Name: "obj", D: "other", Type: JType{Kind: Ref,
		Name: "java.lang.Object"}}}, Returns: TBoolean})
	if err != nil {
		t.Fatal(err)
	}
	want := "if (this is other)\n    return true;\nSample other_ = cast(Sample) other;\nif (other_ is null)\n" +
		"    return false;\nreturn count == other_.count;"
	if got := strings.Join(r.Lines, "\n"); got != want {
		t.Fatalf("got\n%s\nwant\n%s", got, want)
	}
}

func TestOracleSamplesTheBodysLiteralsAndLaneInputs(t *testing.T) {
	var ast *Node
	for _, b := range sample(t).Bodies {
		if b.Name == "sw" {
			ast = b.AST
		}
	}
	lits := Literals(ast)
	if strings.Join(lits["int"], ",") != "-1,0,1,2,9,10,11,3,19,20,21,4,5,6" {
		t.Fatalf("int literals: %v", lits["int"])
	}
	in := Inputs("p.Sample#sw(int)", []JType{TInt}, lits)
	found := false
	for _, c := range in {
		found = found || c[0] == "21"
	}
	if !found {
		t.Fatal("a body literal is not sampled")
	}
	g := &Golden{Extra: [][]Value{{"1024", "160"}}, Cases: []Case{{Ctor: []Value{"1024"}, Args: []Value{"160"}}}}
	if !g.HasExtra() {
		t.Fatal("an extra input with its case is missing")
	}
	g.Extra = append(g.Extra, []Value{"2048", "224"})
	if g.HasExtra() {
		t.Fatal("an unrecorded extra input passes")
	}
}

func TestNullIntoAnObjectFieldIsAnyInit(t *testing.T) {
	r, err := translate(t, "clearValue", Member{Returns: TVoid})
	if err != nil || strings.Join(r.Lines, "\n") != "value = Any.init;" {
		t.Fatalf("%v %v", r, err)
	}
	r, err = translate(t, "hasValue", Member{Returns: TBoolean})
	if err != nil || strings.Join(r.Lines, "\n") != "return !value.isNull();" {
		t.Fatalf("%v %v", r, err)
	}
}

func TestAFieldHiddenByAParameterKeepsThis(t *testing.T) {
	r, err := translate(t, "setCount", Member{Params: ints1("count"), Returns: TVoid})
	if err != nil || strings.Join(r.Lines, "\n") != "this.count = count + this.count;" {
		t.Fatalf("%v %v", r, err)
	}
}

func TestOracleSkipsNullStringsAndRecordsR26Once(t *testing.T) {
	for _, v := range Samples(TString) {
		if v == "null" {
			t.Error("a null String is R26's empty string: not sampled")
		}
	}
	npe, empty := "java.lang.NullPointerException", "s:"
	cases := []Case{{Args: []Value{"null"}, Throws: npe}, {Args: []Value{empty}, Result: &empty}}
	if n, threw := NullStrings(cases, []JType{TString}, nil); n != 1 || !threw {
		t.Error(n, threw)
	}
	text, err := DReplay("p.S#f(String)", ReplayTarget{Call: "S.f"}, []JType{TString}, TString, cases,
		func(string) (string, error) { return "NullPointerException", nil })
	if err != nil {
		t.Fatal(err)
	}
	if strings.Count(text, "R26") != 1 || strings.Contains(text, "collectException") ||
		!strings.Contains(text, `assert(S.f("") == "");`) {
		t.Error(text)
	}
}

func TestBlockingCallsAreNeverMadeOnTemurin(t *testing.T) {
	for _, b := range sample(t).Bodies {
		why := Blocking(b.AST)
		if (b.Name == "parkIt" || b.Name == "parkU" || b.Name == "awaitHere") != (why != "") {
			t.Errorf("%s: %q", b.Name, why)
		}
		if b.Name == "parkIt" && !strings.Contains(why, "LockSupport.park") {
			t.Error(why)
		}
	}
}

func TestEngineBindingsResolveAsMappedCallees(t *testing.T) {
	r, err := translate(t, "parkU", Member{Params: []Param{{Name: "nanos", D: "nanos", Type: TLong}}, Returns: TVoid})
	if err != nil {
		t.Fatal(err)
	}
	// the receiver (Unsafe's U, a field with no D declaration) is never evaluated
	if got := strings.Join(r.Lines, "\n"); got != "parkCurrent(false, (nanos + 1));" || r.Receiver {
		t.Fatalf("%q receiver %v", got, r.Receiver)
	}
}

func TestEngineBindingsNameTheReceiver(t *testing.T) {
	r, err := translate(t, "awaitHere", Member{Params: []Param{{Name: "ms", D: "ms", Type: TLong}}, Returns: TVoid})
	if err != nil {
		t.Fatal(err)
	}
	// $0 is the receiver: `this` for an unqualified call of Object's wait(long)
	if got := strings.Join(r.Lines, "\n"); got != "monitorWait(this, ms);" || !r.Receiver {
		t.Fatalf("%q receiver %v", got, r.Receiver)
	}
	r, err = translate(t, "wake", Member{Params: []Param{{Name: "other", D: "other",
		Type: JType{Kind: Ref, Name: "p.Sample"}}}, Returns: TVoid, Static: true})
	if err != nil {
		t.Fatal(err)
	}
	if got := strings.Join(r.Lines, "\n"); got != "monitorNotifyAll(other);" {
		t.Fatalf("%q", got)
	}
	if _, err := translate(t, "awaitHere", Member{Params: []Param{{Name: "ms", D: "ms", Type: TLong}},
		Returns: TVoid, Static: true}); err == nil {
		t.Fatal("a static member's unqualified wait(long) has no receiver to bind")
	}
}

// dMonitorEnv is fakeEnv without the monitorenter and monitorexit bindings.
type dMonitorEnv struct{ fakeEnv }

func (e dMonitorEnv) Bound(receiver, name string) ([]*Callee, error) {
	if name == "monitorenter" || name == "monitorexit" {
		return nil, nil
	}
	return e.fakeEnv.Bound(receiver, name)
}

func TestSynchronizedEntersTheBoundMonitor(t *testing.T) {
	r, err := translate(t, "bump", Member{Returns: TInt, Synchronized: true})
	if err != nil {
		t.Fatal(err)
	}
	want := "enterSynchronized(this);\nscope (exit)\n    exitSynchronized(this);\ncount += 1;\nreturn count;"
	if got := strings.Join(r.Lines, "\n"); got != want || !r.Receiver || r.Attrs.Nothrow || r.Attrs.NoGC {
		t.Fatalf("%q receiver %v %+v", got, r.Receiver, r.Attrs)
	}
	// the lock is evaluated once, into a local the exit reads, after B22's null check
	r, err = translate(t, "bumpOther", Member{Params: []Param{{Name: "other", D: "other",
		Type: JType{Kind: Ref, Name: "p.Sample"}}}, Returns: TVoid, Static: true})
	if err != nil {
		t.Fatal(err)
	}
	got := strings.Join(r.Lines, "\n")
	if !strings.Contains(got, "{\n    auto monitor = other;\n    enterSynchronized(monitor);\n    scope (exit)\n"+
		"        exitSynchronized(monitor);\n") || !strings.Contains(got, "throwNullPointerException") ||
		strings.Contains(got, "synchronized (") {
		t.Fatalf("%q", got)
	}
	if !strings.Contains(strings.Join(r.Rules, " "), B27) {
		t.Fatal(r.Rules)
	}
	// without the rows, D's synchronized
	for _, b := range sample(t).Bodies {
		if b.Name == "bump" {
			r, err = Translate(dMonitorEnv{}, b.AST, Member{Returns: TInt, Synchronized: true, This: "p.Sample"})
		}
	}
	if err != nil || strings.Join(r.Lines, "\n") != "synchronized (this)\n{\n    count += 1;\n    return count;\n}" {
		t.Fatalf("%v %q", err, r.Lines)
	}
	if _, err := translate(t, "bump", Member{Returns: TInt, Synchronized: true, Static: true}); err == nil {
		t.Fatal("a static synchronized method locks its Class object, which has no binding")
	}
}

func TestOracleNullReferencesAreTyped(t *testing.T) {
	provider := JType{Kind: Ref, Name: "java.security.Provider"}
	if got, _ := DValue("null", provider); got != "cast(Provider) null" {
		t.Error(got)
	}
	// R23: an Object parameter is Any, whose null is Any.init (a bare null does not convert to the struct)
	if got, _ := DValue("null", JType{Kind: Ref, Name: AnyName()}); got != "Any.init" {
		t.Error(got)
	}
	object := JType{Kind: Ref, Name: "java.lang.Object"}
	service := JType{Kind: Ref, Name: "java.security.Provider.Service"}
	names := map[string]string{"java.lang.Object": "Any", service.Name: "ProviderService",
		"java.security.spec.ECGenParameterSpec": "ECGenParameterSpec"}
	sample := NewValue{Type: "java.security.spec.ECGenParameterSpec", Params: []JType{TString, TInt},
		Args: []Value{"s:61 62", "-1"}}.Value()
	got, err := dArgs([]Value{"null", "null", "s:61", sample}, []JType{object, service, object,
		{Kind: Ref, Name: "java.security.spec.AlgorithmParameterSpec"}}, names, nil)
	want := []string{"Any.init", "cast(ProviderService) null", `Any.of("a")`, `new ECGenParameterSpec("ab", (-1))`}
	if err != nil || strings.Join(got, "; ") != strings.Join(want, "; ") {
		t.Error(got, err)
	}
	if n, ok := ParseNew(sample); !ok || n.Type != "java.security.spec.ECGenParameterSpec" || len(n.Args) != 2 {
		t.Error(n, ok)
	}
	if java := JavaValue(sample, JType{Kind: Ref}); java != `built(() -> load("java.security.spec.ECGenParameterSpec")`+
		`.getConstructor(String.class, int.class).newInstance("\u0061\u0062", -1))` {
		t.Error(java)
	}
}

// TestArraysWidenToObjectInOverloadResolution: JLS 5.1.5 lets an array argument call an Object, Cloneable or
// Serializable parameter (System.arraycopy(Object,int,Object,int,int) with char[] arguments), and an array parameter
// is more specific than an Object one.
func TestArraysWidenToObjectInOverloadResolution(t *testing.T) {
	object := JType{Kind: Ref, Name: "java.lang.Object"}
	chars := JType{Kind: Array, Elem: &TChar}
	ints := JType{Kind: Array, Elem: &TInt}
	objects := JType{Kind: Array, Elem: &object}
	strings2 := JType{Kind: Array, Elem: &TString}
	for _, c := range []struct {
		a, p JType
		want bool
	}{
		{chars, object, true}, {chars, JType{Kind: Ref, Name: "java.io.Serializable"}, true},
		{chars, JType{Kind: Ref, Name: "java.lang.Cloneable"}, true}, {chars, ints, false},
		{strings2, objects, true}, {objects, strings2, false}, {object, chars, false},
		{chars, JType{Kind: Ref, Name: "java.lang.Number"}, false},
	} {
		if got := invocable(c.a, c.p); got != c.want {
			t.Errorf("invocable(%s, %s) = %v", c.a, c.p, got)
		}
	}
	copyAny := &Callee{D: "System.arraycopy", Params: []JType{object, TInt, object, TInt, TInt}, Static: true}
	tr := &translator{}
	args := []expr{{t: chars}, {t: TInt}, {t: chars}, {t: TInt}, {t: TInt}}
	if got := tr.choose(nil, "arraycopy", []*Callee{copyAny}, args); got != copyAny {
		t.Fatal(got)
	}
	copyChars := &Callee{D: "copyChars", Params: []JType{chars, TInt, chars, TInt, TInt}, Static: true}
	if got := tr.choose(nil, "arraycopy", []*Callee{copyAny, copyChars}, args); got != copyChars {
		t.Fatal("the array overload is the most specific:", got.D)
	}
	if got := tr.coerce(expr{text: "cbuf", t: chars, atom: true}, object, "argument"); got != "cbuf" {
		t.Fatal(got)
	}
}

// TestValueTypesAreSampledWithoutNull: a D value type (Locale, a struct) has no null, so its pool is the constants and
// factory calls it is given, spelled through the type in Java and in D, and a sampled object of it is built without
// new.
func TestValueTypesAreSampledWithoutNull(t *testing.T) {
	locale := JType{Kind: Ref, Name: "java.util.Locale"}
	us, fr := StaticValue(locale.Name, "US"), StaticValue(locale.Name, "FRANCE")
	values := map[string]bool{locale.Name: true}
	in := InputsOf("p.C#f(Locale,int)", []JType{locale, TInt}, values, map[string][]Value{locale.Name: {us, fr}})
	for _, c := range in {
		if c[0] == "null" {
			t.Fatal("a value type is sampled with null")
		}
	}
	if len(in) == 0 || len(InputsOf("p.C#g(Locale)", []JType{locale}, values)) != 0 {
		t.Fatal("a value type without samples has no inputs, one with samples has some")
	}
	if j := JavaValue(us, locale); j != `built(() -> load("java.util.Locale").getField("US").get(null))` {
		t.Error(j)
	}
	usd := CallValue("java.util.Currency", `getInstance("USD")`)
	if j := JavaValue(usd, JType{Kind: Ref}); j != `built(() -> java.util.Currency.getInstance("USD"))` {
		t.Error(j)
	}
	for _, bad := range []string{`getInstance("a\"b")`, `getInstance(x)`, `getInstance("é")`, `a.b()`} {
		if CallValue("java.util.Currency", bad) != "" {
			t.Error("not a literal factory call:", bad)
		}
	}
	names := map[string]string{locale.Name: "Locale", "java.util.Currency": "Currency"}
	built := NewValue{Type: locale.Name, Params: []JType{TString}, Args: []Value{"s:66 72"}}.Value()
	got, err := dArgs([]Value{us, usd, built}, []JType{locale, {Kind: Ref, Name: "java.util.Currency"}, locale},
		names, map[string]bool{locale.Name: true, "java.util.Currency": true})
	if want := `Locale.US; Currency.getInstance("USD"); Locale("fr")`; err != nil || strings.Join(got, "; ") != want {
		t.Error(got, err)
	}
	if _, err := dArgs([]Value{"null"}, []JType{locale}, names, values); err == nil {
		t.Error("a null value type is replayed")
	}
}

// TestJavaStringsEscapeWhatJavacUnescapesFirst: javac replaces \u escapes before it reads a literal, so a quote,
// backslash, LF or CR sample is written with its ordinary escape (a recorded "LDAP\"" once ended the driver's
// string early and the JVM refused the whole driver).
func TestJavaStringsEscapeWhatJavacUnescapesFirst(t *testing.T) {
	v := StringValue([]uint16{'a', '"', '\\', '\n', '\r', 0xe9})
	if j, u := JavaValue(v, TString), `\u`; j != `"`+u+`0061\"\\\n\r`+u+`00e9"` {
		t.Error(j)
	}
}

// valueEnv is fakeEnv where java.util.Locale is a D value type.
type valueEnv struct{ fakeEnv }

func (valueEnv) ValueType(typeID string) bool { return typeID == "java.util.Locale" }

// TestANullTestOfAValueTypeIsRefused: a D struct or enum (Locale, an R15 enum) is never null, so Java's `x == null`
// has no D counterpart and the body is refused by name instead of failing the compile check; two values still
// compare.
func TestANullTestOfAValueTypeIsRefused(t *testing.T) {
	locale := expr{text: "locale", t: JType{Kind: Ref, Name: "java.util.Locale"}}
	null := expr{text: "null", t: TNull}
	refusal := func(l, r expr) (refused *Refusal) {
		defer func() {
			if p := recover(); p != nil {
				refused = p.(*Refusal)
			}
		}()
		tr := &translator{env: valueEnv{}, adapted: map[string]bool{}, rules: map[string]bool{}}
		tr.equality("==", l, r)
		return nil
	}
	if r := refusal(locale, null); r == nil || r.Form != "null test of a D value type" {
		t.Error("locale == null:", r)
	}
	if r := refusal(null, locale); r == nil {
		t.Error("null == locale is translated")
	}
	if r := refusal(locale, locale); r != nil {
		t.Error("two values do not compare:", r)
	}
}
