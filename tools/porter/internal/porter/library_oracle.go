// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	gocontext "context"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/tables"
)

// The whole-library compile's oracle (ADR-038): every compiled body is replayed against the pinned Temurin on DMD
// and LDC. Its cases are sampled and recorded on Temurin as the emit path's oracle records them (body.JavaDriver, in
// parallel JVM shards); each module's replays are unittests appended to a scratch copy of the module, so private
// members are reachable, and a runner per module and compiler runs them against the rest of the tree (an archive of
// every module that compiles alone) and the hand-written packages the tree imports. A body passes when its replay
// passes on both compilers; anything that keeps it from being replayed is a noOracle reason the census counts.

// LibraryOracle is the census's oracle section.
type LibraryOracle struct {
	Candidates int `json:"candidates"` // compiled bodies
	Verified   int `json:"verified"`
	// VerifiedUnconstructed are the verified bodies whose constructed receiver gave no verdict, verified on an
	// object made without a constructor instead
	VerifiedUnconstructed int `json:"verifiedUnconstructed"`
	// VerifiedVoidUncompared are the verified void bodies whose effects no field comparison covers (a static body, an
	// object made without a constructor, or an object with no compared field): only their exceptions were compared
	VerifiedVoidUncompared int `json:"verifiedVoidUncompared"`
	// Evidence counts the verified bodies (both buckets) by what their replays compared: result, effects, exception
	// or construction (body.Evidence). VerifiedExceptionOnly are the ones verified only on what they threw, or on
	// their constructor not throwing (oracle.json "library" evidenceBuckets): not counted in Verified, by cause
	Evidence                map[string]int `json:"evidence"`
	VerifiedExceptionOnly   int            `json:"verifiedExceptionOnly"`
	VerifiedExceptionOnlyBy map[string]int `json:"verifiedExceptionOnlyBy"`
	Failing                 int            `json:"failing"`
	NoOracle                int            `json:"noOracle"`
	// Deviations are the bodies whose every difference from Temurin is a listed deviation (R26 on a null field),
	// counted by deviation
	Deviations   int            `json:"deviations"`
	DeviationsBy map[string]int `json:"deviationsBy"`
	// NoOracleDeclared are the noOracle bodies a declared reason covers (oracle.json "library" noOracleReasons),
	// NoOracleUndeclared the rest
	NoOracleDeclared     int            `json:"noOracleDeclared"`
	NoOracleDeclaredBy   map[string]int `json:"noOracleDeclaredBy"`
	NoOracleUndeclared   int            `json:"noOracleUndeclared"`
	NoOracleUndeclaredBy map[string]int `json:"noOracleUndeclaredBy"`
	// ByCompiler is each compiler's own verdict per body, by bucket (verified, stub, differs, r26, otherFailure,
	// noOracleDeclared, noOracleUndeclared)
	ByCompiler map[string]map[string]int `json:"byCompiler"`
	NoOracleBy map[string]int            `json:"noOracleBy"`
	FailingBy  map[string]int            `json:"failingBy"`
	Modules    int                       `json:"modules"`       // modules whose replays ran
	Unbuilt    map[string]string         `json:"unbuilt"`       // modules whose runner didn't build, with the first error
	Results    map[string]string         `json:"results"`       // element -> "" verified, "fail: ...", "deviation: ..." or "noOracle: ..."
	Seconds    map[string]int            `json:"seconds"`       // wall time by step
	Shards     int                       `json:"temurinShards"` // parallel JVM runs
}

// oracleBody is one compiled body the oracle replays.
type oracleBody struct {
	info   *oracleInfo
	module string
	target body.ReplayTarget
	cases  []body.Case
	reason string // noOracle reason
	// alt is the same instance body on an object made without a constructor, for a body whose receiver is
	// constructed (oracle.json "library" fallback): its verdict stands when the constructed one is no verdict
	alt *oracleBody
	// imports are the imports its replay needs beyond the module's (an erased instance's arguments, a concrete
	// receiver's class), and replay its unittest's text
	imports []string
	replay  string
	// concrete is the class whose object stands in for an abstract class's or an interface's (oracle.json "library"
	// concreteReceivers), abstract a minimal subclass's
	concrete  string
	abstract  bool
	inherited bool
	// fields are the object's fields compared after the body returns (oracle.json "library" effects)
	fields []body.FieldProbe
	// resultFields are an object result's fields (oracle.json "library" objectResults)
	resultFields []body.FieldProbe
	// forward is the D member a private static body is called through (oracle.json "library" privateForwarders):
	// forwarded inserts it into the module copy's class
	forward string
	// statics are the static fields a static body writes (oracle.json "library" staticEffects)
	statics []body.FieldProbe
	// prep is the Java method a prepared case's receiver calls first (oracle.json "library" advanceWith)
	prep string
}

// factoryName is a receiver maker's Java name when a static factory makes the receiver ("" for a constructor).
func factoryName(m *classMember) string {
	if m == nil || m.name == "<init>" {
		return ""
	}
	return m.name
}

// unconstructedSuffix marks the element of a body's run on an object made without a constructor.
const unconstructedSuffix = " (unconstructed)"

// jtypeOf is a FIR signature as the oracle's Java type: primitives, String, arrays and references (canonical IDs).
func jtypeOf(sig string) body.JType {
	switch sig {
	case "V":
		return body.TVoid
	case "Z":
		return body.TBoolean
	case "B":
		return body.TByte
	case "S":
		return body.TShort
	case "C":
		return body.TChar
	case "I":
		return body.JType{Kind: body.Prim, Name: "int"}
	case "J":
		return body.JType{Kind: body.Prim, Name: "long"}
	case "F":
		return body.JType{Kind: body.Prim, Name: "float"}
	case "D":
		return body.JType{Kind: body.Prim, Name: "double"}
	case "Ljava/lang/String;":
		return body.TString
	}
	if strings.HasPrefix(sig, "[") {
		e := jtypeOf(sig[1:])
		return body.JType{Kind: body.Array, Elem: &e}
	}
	if strings.HasPrefix(sig, "L") && strings.HasSuffix(sig, ";") && !strings.Contains(sig, "<") {
		return body.JType{Kind: body.Ref, Name: libCanonical(strings.ReplaceAll(sig[1:len(sig)-1], "/", "."))}
	}
	return body.JType{Kind: body.Ref, Name: body.Unknown}
}

// simple reports whether the oracle samples a parameter of this type: primitives, String and their arrays.
func simple(t body.JType) bool {
	switch t.Kind {
	case body.Prim, body.Str:
		return true
	case body.Array:
		return t.Elem != nil && (t.Elem.Kind == body.Prim || t.Elem.Kind == body.Str)
	}
	return false
}

// oracleCandidates are every compiled body of the modules that type-check clean on both compilers, with the
// oracle's call shape, or the reason it has none.
func (l *library) oracleCandidates(ix *oracleIndex) []*oracleBody {
	clean := ix.clean
	var out []*oracleBody
	for _, u := range l.final.Corpus.Units {
		if len(u.Decls) == 0 || u.Decls[0].K != "Type" || u.Decls[0].DKind == "" {
			continue
		}
		module := u.DModule
		var visit func(t *ir.Node)
		visit = func(t *ir.Node) {
			if t.DKind == "" {
				return
			}
			lt := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
			for _, m := range t.Members {
				if m.K == "Type" {
					visit(m)
				}
				if m.K != "Method" || m.Body == nil || m.Body.K != "Block" || m.Body.Kind != "" || lt == nil ||
					m.Facts[ir.ClassInitFact] != "" { // CL75's initializer: no Java method to call

					continue
				}
				out = append(out, l.oracleShape(ix, module, clean[module], t, lt, m))
			}
		}
		for _, d := range u.Decls {
			if d.K == "Type" {
				visit(d)
			}
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].info.element < out[j].info.element })
	return out
}

// oracleShape is one body's call shape.
func (l *library) oracleShape(ix *oracleIndex, module string, clean bool, t *ir.Node, lt *libType,
	m *ir.Node) *oracleBody {
	ob := &oracleBody{module: module, info: &oracleInfo{element: m.Element, typeID: lt.id, project: l.opts.Project,
		tag: l.pinTag(), name: m.Name, values: map[string]bool{}, names: map[string]string{body.TypedObjectNull: "yes"}}}
	info := ob.info
	noOracle := func(why string) *oracleBody { ob.reason = why; return ob }
	ctor := m.Role == "ctor"
	if ctor {
		info.name = "<init>"
	}
	rules := ix.rules
	scope := l.scopeOf(lt, m)
	info.static, info.ctor = hasWord(m.Mods, "static"), ctor
	for _, p := range m.Params {
		if p.Implicit && (p.Local == "F" || p.Local == "N") {
			continue // R8's file and line
		}
		info.params = append(info.params, jtypeOf(erasedSig(p.Type, scope)))
	}
	info.returns = body.TVoid
	if !ctor {
		info.returns = jtypeOf(erasedSig(m.Returns, scope))
	}
	spelled, _ := l.calls.spelled(lt)
	info.dClass, info.dMember = spelled, dNameOf(m)
	// a synthesized copy of an interface's default method (CL26) is declared by the interface on Temurin
	ob.inherited = rules.InheritedLookup && strings.Contains(m.Element, "@")
	generic := len(t.TypeParams) > 0 || l.genericOuter(lt)
	var subst map[string]string
	iface := t.DKind == "interface"
	abstract := hasWord(t.DMods, "abstract") && !iface
	switch {
	case !clean:
		return noOracle("its module doesn't type-check on both compilers")
	case generic && !rules.ErasedInstances:
		return noOracle("a member of a generic class (the oracle samples no type arguments yet)")
	case len(m.TypeParams) > 0:
		return noOracle("a generic method")
	case iface && !info.static && !rules.ConcreteReceivers:
		return noOracle("an interface's default method")
	case abstract && !info.static && !rules.ConcreteReceivers && !rules.MinimalSubclass:
		return noOracle("a member of an abstract class (no minimal subclass in compiled code yet)")
	case lt.outer != nil && !lt.hoisted && !hasWord(t.DMods, "static") && t.Nesting == "inner",
		ctor && t.Nesting == "inner":
		// a hoisted inner class's constructor still takes its outer instance on Temurin
		return noOracle("a member of an inner class (its outer instance)")
	case strings.Contains(m.Element, "@") && !strings.Contains(m.Element[strings.Index(m.Element, "@"):], "."):
		// a variant the compiler synthesizes (NullPointerException#fillInStackTrace()@unlocked, CL61) has no Java
		// method of its own name; its Java body is checked as the method it varies
		return noOracle("a compiler-synthesized variant with no Java method of its own (" +
			m.Element[strings.Index(m.Element, "@")+1:] + ")")
	case blocking(m) != "":
		return noOracle(blocking(m))
	case ix.noRunWhy(lt.id, m) != "":
		return noOracle(ix.noRunWhy(lt.id, m))
	}
	if generic {
		inst, sub, imports, why := l.erasedInstance(t, lt)
		if why != "" {
			return noOracle(why)
		}
		spelled, subst = inst, sub
		info.dClass = spelled
		ob.imports = append(ob.imports, imports...)
	}
	java := 0
	for _, p := range m.Params {
		if p.Implicit && (p.Local == "F" || p.Local == "N") {
			continue
		}
		pt := info.params[java]
		java++
		dtype := substitute(eagerSpelling(p.DType), subst) // CL66: the replay imports the type itself
		switch {
		case simple(pt):
		case pt.Kind == body.Ref && pt.Name != body.Unknown && l.types[pt.Name] != nil && dtype != "" &&
			(!strings.ContainsAny(dtype, "!(") || generic && rules.ErasedInstances) &&
			!stillGeneric(dtype, t.TypeParams) && !stillGeneric(dtype, m.TypeParams):
			info.names[pt.Name] = dtype // sampled as a typed null (the oracle's reference sample)
			// the replay imports the type it names: the module may import it only inside its bodies (CL48)
			if pl := l.types[pt.Name]; pl != nil && pl.lang == "" && pl.refused == "" {
				// a language type (druntime's Throwable) has no module of the tree's to import
				if _, imp := l.calls.spelled(pl); strings.Contains(imp, ".") {
					name, symbol, _ := strings.Cut(imp, "=")
					ob.imports = append(ob.imports, "import "+headPart(symbol)+" : "+name+";")
				}
			}
		default:
			return noOracle("a parameter the oracle doesn't sample (" + pt.String() + ")")
		}
	}
	if !ctor && info.returns.Kind != body.Void && !body.Comparable(info.returns) {
		return noOracle("a result the oracle doesn't compare (" + info.returns.String() + ")")
	}
	if info.sandbox = sandboxed(m); info.sandbox != "" {
		ob.target.Sandbox = true
	}
	switch {
	case ctor && abstract:
		// an abstract class's constructor runs as its minimal subclass's (oracle.json "library" minimalSubclass)
		if !rules.MinimalSubclass || generic || hasWord(t.Mods, "sealed") || !hasWord(m.Mods, "public") {
			return noOracle("a constructor of an abstract class (it runs only as a subclass's super call)")
		}
		ob.abstract = true
		ob.target = body.ReplayTarget{New: spelled, Abstract: true, Sandbox: ob.target.Sandbox}
	case ctor:
		ob.target = body.ReplayTarget{New: spelled, Sandbox: ob.target.Sandbox}
	case info.static:
		ob.target = body.ReplayTarget{Call: spelled + "." + info.dMember, Sandbox: ob.target.Sandbox}
		if rules.PrivateForwarders && (hasWord(m.Mods, "private") || hasWord(m.Mods, "protected")) &&
			sharesName(t, m) {
			// a call through the class's name (C.f(...)) skips an overload set's first member when it is private or
			// protected, on DMD and LDC: it fails to compile, or resolves to another overload by an implicit
			// conversion (StringConcatHelper.prepend(2L, buf, false) ran prepend(long,byte[],char)). The replay
			// calls a forwarder the module copy's class declares, resolved inside the class as its own code is
			ob.forward = forwarderPrefix + info.dMember
			ob.target.Call = spelled + "." + ob.forward
		}
	case iface || abstract:
		// a compiled concrete subclass or implementation that G2 says is instantiated stands in for the object
		// (oracle.json "library" concreteReceivers); an abstract class without one, its minimal subclass
		c, cast, why := ix.concreteFor(lt, m)
		switch {
		case c != nil:
			if _, args := templateArgsOf(cast); len(args) == len(t.TypeParams) && len(args) > 0 {
				// a typed null names its type as the concrete class instantiates the declaring type, not as the
				// erased instance does: Iterable!(Throwable)'s forEach takes Consumer!(Throwable)
				bound := map[string]string{}
				for i, tp := range t.TypeParams {
					bound[dNameOf(tp)] = args[i]
				}
				java := 0
				for _, p := range m.Params {
					if p.Implicit && (p.Local == "F" || p.Local == "N") {
						continue
					}
					if pt := info.params[java]; info.names[pt.Name] != "" {
						info.names[pt.Name] = substitute(eagerSpelling(p.DType), bound)
					}
					java++
				}
			}
			info.maker = c.maker
			ob.concrete = c.lt.binary
			if ob.concrete == "" {
				ob.concrete = c.lt.id
			}
			ob.imports = append(ob.imports, c.imports...)
			ob.target = body.ReplayTarget{New: cast, Via: c.spelled, Call: info.dMember, CtorParams: c.maker.params,
				Sandbox: ob.target.Sandbox}
		case abstract && rules.MinimalSubclass && !generic:
			maker := l.minimalMaker(t)
			if maker == nil {
				return noOracle("a member of an abstract class without a concrete receiver (" + why +
					") or a public constructor that makes its minimal subclass")
			}
			info.maker, ob.abstract = maker, true
			ob.target = body.ReplayTarget{New: spelled, Abstract: true, Call: info.dMember, CtorParams: maker.params,
				Sandbox: ob.target.Sandbox}
		case iface:
			return noOracle("an interface's default method without a concrete receiver (" + why + ")")
		default:
			return noOracle("a member of an abstract class without a concrete receiver (" + why + ")")
		}
	default:
		// an object made without a constructor, as Temurin's driver makes it (Unsafe.allocateInstance): every field
		// of the class and its bases holds zero bits on both sides (D's init image keeps the vtable and interface
		// pointers; its field values, a char's 0xFFFF or a float's NaN included, are zeroed as Java's are)
		ob.target = body.ReplayTarget{Call: "self." + info.dMember, Sandbox: ob.target.Sandbox,
			Setup:      body.UnconstructedReceiver(spelled, libReceivers().ZeroedFields),
			NullFields: libReceivers().R26Fields}
		maker := l.receiverMaker(t)
		if maker == nil && rules.ValidInputs && !generic {
			// a constructor whose reference parameters are built as object samples (oracle.json "library"
			// validInputs): a real object first, the one made without a constructor only as the fallback
			maker = ix.objectMaker(t, ob)
			if maker == nil {
				maker = ix.factoryMaker(t, lt, ob) // a static factory of the class (LocalDate.of)
			}
		}
		if libReceivers().ConstructedReceivers && maker != nil {
			// the object is made per case by a compiled constructor of the class, the same one on both sides; the
			// object made without one stays as the fallback
			alt := *ob
			altInfo := *info
			altInfo.element += unconstructedSuffix
			alt.info = &altInfo
			alt.target.Names, alt.target.Values = info.names, info.values
			if libReceivers().Fallback {
				ob.alt = &alt
			}
			info.maker = maker
			ob.target = body.ReplayTarget{New: spelled, Call: info.dMember, CtorParams: maker.params,
				Sandbox: ob.target.Sandbox, Factory: maker.dName}
		}
	}
	// the object's fields after a constructor body, or after a void body on an object made per case (oracle.json
	// "library" effects); the object made without a constructor is shared by every case, as on Temurin, but a case D
	// leaves out (R26) would leave the two objects apart, so it has none
	if rules.Effects && (ctor || info.returns.Kind == body.Void && ob.target.New != "") {
		static := t
		if ob.target.Via != "" {
			static = l.calls.nodes[lt.id]
		}
		ob.fields = l.fieldProbes(static)
		if ctor && rules.ThrowableState && l.throwable(lt) {
			// a throwable's Java state: its message, cause and class, through the compiled tree's runtime
			for _, what := range []string{"message", "cause", "class"} {
				if what == "class" && ob.abstract {
					continue // the minimal subclass is a class of its own on each side
				}
				kind := map[string]string{"message": "string", "cause": "ref", "class": "string"}[what]
				jt := body.TString
				if what == "cause" {
					jt = body.JType{Kind: body.Ref, Name: "java.lang.Throwable"}
				}
				ob.fields = append(ob.fields, body.FieldProbe{Owner: body.ThrowableState, Name: what,
					DName: l.runtimePrefix(), Type: jt, Kind: kind})
			}
		}
		ob.target.Fields = ob.fields
	}
	if rules.StaticEffects && info.static && !ctor && !generic {
		ob.statics = l.staticWrites(t, lt, m)
		ob.target.Statics = ob.statics
	}
	if rules.ArgumentEffects && !ctor {
		for _, p := range info.params {
			ob.target.ArgEffects = ob.target.ArgEffects || p.Kind == body.Array
		}
	}
	// a non-null object result of a compiled class, by its class and fields (oracle.json "library" objectResults)
	if rules.ObjectResults && !ctor && info.returns.Kind == body.Ref && unboxing(info.returns) == nil &&
		tables.ResultRow(info.returns.Name) == nil {
		if rt := l.types[info.returns.Name]; rt != nil && rt.id != "java.lang.Object" {
			if rn := l.calls.nodes[rt.id]; rn != nil && rn.DKind == "class" {
				if probes := l.fieldProbes(rn); len(probes) > 0 {
					ob.resultFields = probes
					ob.target.ResultFields, ob.target.ResultClass = probes, l.resultClass
				}
			}
		}
	}
	if !ctor {
		ob.target.Unbox = unboxing(info.returns)
		if ob.alt != nil {
			ob.alt.target.Unbox = ob.target.Unbox
		}
	}
	ob.target.LongArrays = rules.LongArrays // a long array result by its length and digest, never a literal
	ob.target.OwnMinimal, ob.target.MaskIdentity = rules.OwnMinimalSubclass, rules.IdentityHashes
	if ob.alt != nil {
		ob.alt.target.LongArrays = ob.target.LongArrays
		ob.alt.target.OwnMinimal, ob.alt.target.MaskIdentity = ob.target.OwnMinimal, ob.target.MaskIdentity
	}
	ob.target.Names, ob.target.Values = info.names, info.values
	if len(rules.AdvanceWith) > 0 && ob.target.New == spelled && !ob.target.Abstract && ob.target.Via == "" &&
		ob.target.Call != "" && info.maker != nil {
		// a receiver advanced once before the body (oracle.json "library" advanceWith), in extra cases
		if p := l.advanceMethod(t, lt, rules.AdvanceWith); p != nil {
			ob.prep, ob.target.Prep = p.Name, dNameOf(p)+"()"
			if len(javaParams(p)) == 1 {
				ob.target.Prep = dNameOf(p) + "(1)" // one int or long argument, as Temurin's call passes
			}
		}
	}
	if rules.SoleThrows && soleThrow(m) {
		// the body's sole action is throwing: its message is compared too (oracle.json "library" soleThrows)
		ob.target.MessageRuntime = l.runtimePrefix()
		if ob.alt != nil {
			ob.alt.target.MessageRuntime = ob.target.MessageRuntime
		}
	}
	if rules.ValidInputs {
		info.valid = ix.validCases(ob, m) // recorded beside the sampled inputs (oracle_inputs.go)
		if ob.alt != nil && len(info.params) > 0 {
			alt := *ob.alt
			alt.info = ob.alt.info
			ob.alt.info.valid = ix.validCases(&alt, m)
		}
	}
	return ob
}

// libReceivers is oracle.json's "library" row.
func libReceivers() tables.OracleLibrary { return tables.LibraryOracleRules() }

// receiverMaker is the constructor that makes the receiver of a class's instance bodies (oracle.json "library"
// constructedReceivers): one whose body compiled (or javac's mandated default constructor, which D supplies as the
// implicit one; a constructor the compiler refused is never chosen), whose parameters the
// oracle samples without a reference (a typed null would leave most receivers unmade), preferring no arrays, then the
// most parameters, as the emit path's maker does; nil when the class has none.
func (l *library) receiverMaker(t *ir.Node) *classMember {
	if t.Facts["compile-library"] == "enum" {
		return nil // an enum's objects are its constants: Java refuses to make another (CL30)
	}
	var best *classMember
	bestArrays := true
	for _, m := range t.Members {
		if m.K != "Method" || m.Role != "ctor" {
			continue
		}
		compiled := m.Body != nil && m.Body.K == "Block" && m.Body.Kind == ""
		if !compiled && m.Origin != "mandated" {
			continue
		}
		c := &classMember{element: m.Element, name: "<init>", private: hasWord(m.Mods, "private")}
		ok, arrays := true, false
		for _, p := range m.Params {
			if p.Implicit && (p.Local == "F" || p.Local == "N") {
				continue
			}
			pt := jtypeOf(p.Type)
			ok = ok && simple(pt)
			arrays = arrays || pt.Kind == body.Array
			c.params = append(c.params, pt)
		}
		if !ok {
			continue
		}
		if best == nil || bestArrays && !arrays || bestArrays == arrays && len(c.params) > len(best.params) {
			best, bestArrays = c, arrays
		}
	}
	if best != nil && best.params == nil {
		best.params = []body.JType{}
	}
	return best
}

// genericOuter reports whether a member type sits inside a generic type (its D type needs template arguments).
func (l *library) genericOuter(lt *libType) bool {
	for t := lt.outer; t != nil; t = t.outer {
		if len(t.node.TypeParams) > 0 {
			return true
		}
	}
	return false
}

// blocking is why the oracle never calls a body on Temurin: it parks, waits or sleeps (the emit path's
// body.Blocking, read off the lowered calls).
func blocking(m *ir.Node) string {
	why := ""
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if why != "" {
			return false
		}
		text := n.Callee + " " + n.Text + " " + n.Sym
		for _, w := range []string{"parkCurrent", "objectWait", ".park(", ".sleep(", ".join(", "LockSupport", ".wait("} {
			if strings.Contains(text, w) {
				why = "it may block (" + w + ")"
			}
		}
		return why == ""
	})
	return why
}

// sandboxed is why a body's oracle runs in a private directory: it opens or changes files.
func sandboxed(m *ir.Node) string {
	why := ""
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if why == "" && strings.HasPrefix(n.Sym, "M:") && strings.Contains(n.Sym, "java.io.File") {
			why = "it touches files (" + n.Sym + ")"
		}
		return why == ""
	})
	return why
}

// LibraryOracleOptions select an oracle run.
type LibraryOracleOptions struct {
	Clean    map[string]bool // modules that type-check clean on both compilers
	Scratch  string
	Jobs     int
	Shards   int
	Compiler map[string]string // dmd, ldc2 -> binary
}

// runOracle records and replays every candidate.
func (l *library) runOracle(opts LibraryOracleOptions) *LibraryOracle {
	res := &LibraryOracle{NoOracleBy: map[string]int{}, FailingBy: map[string]int{}, DeviationsBy: map[string]int{},
		NoOracleDeclaredBy: map[string]int{}, Evidence: map[string]int{}, VerifiedExceptionOnlyBy: map[string]int{},
		NoOracleUndeclaredBy: map[string]int{}, Unbuilt: map[string]string{},
		Results: map[string]string{}, Seconds: map[string]int{}}
	clock := newClock()
	ix := l.newOracleIndex(opts.Clean)
	res.Seconds["g2"] = clock.lap()
	cands := l.oracleCandidates(ix)
	res.Candidates = len(cands)
	var live []*oracleBody
	for _, ob := range cands {
		if ob.reason == "" {
			live = append(live, ob)
			if ob.alt != nil {
				live = append(live, ob.alt)
			}
		}
	}
	// Temurin, in parallel shards (each JVM its own scratch); a crash ends only its shard's attempt
	p := &Porter{U: l.u}
	opens := l.oracleOpens()
	shards := opts.Shards
	if shards <= 0 {
		shards = 4
	}
	res.Shards = shards
	caseSets := make([]map[string][]body.Case, shards)
	whySets := make([]map[string]string, shards)
	parallel(shards, func(i int) {
		var calls []body.OracleBody
		for j := i; j < len(live); j += shards {
			calls = append(calls, javaCall(live[j]))
		}
		caseSets[i], whySets[i] = map[string][]body.Case{}, map[string]string{}
		p.javaRuns(calls, opens, filepath.Join(opts.Scratch, fmt.Sprintf("java-%02d", i)), caseSets[i], whySets[i],
			func(s string) { l.log("%s", s) })
	})
	for _, ob := range live {
		for i := range caseSets {
			if c, ok := caseSets[i][ob.info.element]; ok {
				ob.cases = c
			}
			if w := whySets[i][ob.info.element]; w != "" && ob.reason == "" && ob.cases == nil {
				ob.reason = "Temurin: " + w
			}
		}
		if ob.cases == nil && ob.reason == "" {
			ob.reason = "Temurin recorded no case"
		}
	}
	res.Seconds["temurin"] = clock.lap()
	// replays, per module
	byModule := map[string][]*oracleBody{}
	imports := map[string]map[string]bool{}
	for _, ob := range live {
		if ob.reason != "" {
			continue
		}
		modImports := map[string]bool{}
		exception := func(java string) (string, error) {
			switch java {
			case "java.lang.Throwable", "java.lang.Exception":
				return lastPart(java), nil
			}
			lt := l.types[java]
			if lt == nil || l.declaredNode(l.final, java) == nil {
				return "", fmt.Errorf("the thrown %s is not compiled", java)
			}
			spelled, imp := l.calls.spelled(lt)
			name, symbol, _ := strings.Cut(imp, "=")
			modImports["import "+headPart(symbol)+" : "+name+";"] = true
			return spelled, nil
		}
		text, err := body.DReplay(ob.info.element, ob.target, ob.info.params, ob.info.returns, ob.cases, exception)
		if err != nil {
			ob.reason = "replay: " + err.Error()
			continue
		}
		ob.replay = text
		byModule[ob.module] = append(byModule[ob.module], ob)
		if imports[ob.module] == nil {
			imports[ob.module] = map[string]bool{}
		}
		for k := range modImports {
			imports[ob.module][k] = true
		}
		for _, k := range ob.imports {
			if !strings.HasPrefix(k, "import "+ob.module+" :") { // the module's own names need none
				imports[ob.module][k] = true
			}
		}
	}
	// archives per compiler: the tree's modules that compile alone, and the hand packages it imports
	verdicts := map[string]map[string]string{} // compiler -> element -> "" or failure
	for _, compiler := range []string{"dmd", "ldc2"} {
		bin := opts.Compiler[compiler]
		dir := filepath.Join(opts.Scratch, compiler)
		jdkLib, handLib, err := l.oracleArchives(compiler, bin, dir, opts.Jobs)
		res.Seconds["archives-"+compiler] = clock.lap()
		verdicts[compiler] = map[string]string{}
		if err != nil {
			for _, obs := range byModule {
				for _, ob := range obs {
					verdicts[compiler][ob.info.element] = "archive: " + err.Error()
				}
			}
			continue
		}
		var modules []string
		for m := range byModule {
			modules = append(modules, m)
		}
		sort.Strings(modules)
		var mu sync.Mutex
		jobs := opts.Jobs
		if jobs <= 0 {
			jobs = 24
		}
		sem := make(chan struct{}, jobs)
		var wg sync.WaitGroup
		for _, m := range modules {
			wg.Add(1)
			sem <- struct{}{}
			go func(m string) {
				defer wg.Done()
				defer func() { <-sem }()
				var ims []string
				for k := range imports[m] {
					ims = append(ims, k)
				}
				sort.Strings(ims)
				out, unbuilt := l.runModule(compiler, bin, filepath.Join(dir, "run", m), m, ims, jdkLib, handLib,
					byModule[m])
				mu.Lock()
				defer mu.Unlock()
				if unbuilt != "" {
					res.Unbuilt[compiler+" "+m] = unbuilt
				}
				for el, v := range out {
					verdicts[compiler][el] = v
				}
			}(m)
		}
		wg.Wait()
		res.Seconds["replays-"+compiler] = clock.lap()
	}
	modulesRun := map[string]bool{}
	res.ByCompiler = map[string]map[string]int{"dmd": {}, "ldc2": {}}
	for _, ob := range cands {
		if ob.reason == "" {
			modulesRun[ob.module] = true
		}
		v, unconstructed := finalVerdict(ob, verdicts)
		if unconstructed && v.kind == "verified" {
			res.VerifiedUnconstructed++
		}
		if v.kind == "verified" && !ob.info.ctor && ob.info.returns.Kind == body.Void &&
			(unconstructed || len(ob.fields) == 0) {
			res.VerifiedVoidUncompared++ // only what it throws is compared: a static or shared object's effects aren't
		}
		// how strong a verified verdict is: what its replay compared (oracle.json "library" evidenceBuckets)
		evidence := func(alt bool) (string, string) {
			run := ob
			if alt && ob.alt != nil {
				run = ob.alt
			}
			return body.Evidence(run.target, run.info.params, run.info.returns, run.cases)
		}
		weak := func(kind string) bool { return kind == "exception" || kind == "construction" }
		for _, compiler := range []string{"dmd", "ldc2"} {
			one := map[string]map[string]string{"dmd": verdicts[compiler], "ldc2": verdicts[compiler]}
			cv, alt := finalVerdict(ob, one)
			bucket := cv.bucket()
			if kind, _ := evidence(alt); bucket == "verified" && weak(kind) && libReceivers().EvidenceBuckets {
				bucket = "verifiedExceptionOnly"
			}
			res.ByCompiler[compiler][bucket]++
		}
		if v.kind == "verified" {
			kind, why := evidence(unconstructed)
			res.Evidence[kind]++
			if weak(kind) && libReceivers().EvidenceBuckets {
				v = verdict{"verifiedExceptionOnly", oracleForm(why), why}
			}
		}
		el := ob.info.element
		switch v.kind {
		case "noOracle":
			res.NoOracle++
			res.NoOracleBy[v.form]++
			if r := tables.DeclaredNoOracle(v.form); r != nil {
				res.NoOracleDeclared++
				res.NoOracleDeclaredBy[r.Form]++
			} else {
				res.NoOracleUndeclared++
				res.NoOracleUndeclaredBy[v.form]++
			}
			res.Results[el] = "noOracle: " + v.text
		case "verified":
			res.Verified++
			res.Results[el] = ""
		case "verifiedExceptionOnly":
			res.VerifiedExceptionOnly++
			res.VerifiedExceptionOnlyBy[v.form]++
			res.Results[el] = "verifiedExceptionOnly: " + v.text
		case "deviation":
			res.Deviations++
			res.DeviationsBy[v.form]++
			res.Results[el] = v.text
		default:
			res.Failing++
			res.FailingBy[v.form]++
			res.Results[el] = "fail: " + v.text
		}
	}
	res.Modules = len(modulesRun)
	return res
}

// finalVerdict is a body's verdict over both compilers' outcomes, with the fallback: when the constructed object gave
// no verdict (its constructor or the body reaches a stub, or Temurin made no receiver), the body's run on the object
// made without a constructor stands when it gives one, or when the constructed run gave no oracle at all.
// unconstructed reports that the fallback's verdict stands.
func finalVerdict(ob *oracleBody, verdicts map[string]map[string]string) (verdict, bool) {
	v := bodyVerdict(ob, verdicts)
	if libReceivers().StubVerdictStands && v.kind == "fail" && strings.HasSuffix(v.form, ": reaches a stub") {
		// the real receiver reached a compiler stub: that is the body's verdict, never the fallback's (oracle.json
		// "library" stubVerdictStands)
		return v, false
	}
	if ob.alt != nil && !v.definitive() {
		if a := bodyVerdict(ob.alt, verdicts); a.definitive() || v.kind == "noOracle" && a.kind != "noOracle" {
			a.text += " (on an object made without a constructor)"
			return a, true
		}
	}
	return v, false
}

// verdict is one run's outcome for a body: verified, fail or noOracle, with its form (the census's key) and text.
type verdict struct{ kind, form, text string }

// bucket is the verdict's column in the per-compiler table: verified, stub, differs, r26, other failure, or noOracle
// with or without a declared reason.
func (v verdict) bucket() string {
	switch {
	case v.kind == "verified":
		return "verified"
	case v.kind == "deviation":
		return "r26"
	case v.kind == "noOracle" && tables.DeclaredNoOracle(v.form) != nil:
		return "noOracleDeclared"
	case v.kind == "noOracle":
		return "noOracleUndeclared"
	case strings.HasSuffix(v.form, ": reaches a stub"):
		return "stub"
	case strings.HasSuffix(v.form, ": a result differs from Temurin's"):
		return "differs"
	}
	return "otherFailure"
}

// definitive reports whether a verdict judges the body: verified, or a result that differs from Temurin's.
func (v verdict) definitive() bool {
	return v.kind == "verified" || v.kind == "deviation" ||
		v.kind == "fail" && strings.HasSuffix(v.form, ": a result differs from Temurin's")
}

// bodyVerdict is a body's verdict from its noOracle reason or its runners' outcomes on both compilers.
func bodyVerdict(ob *oracleBody, verdicts map[string]map[string]string) verdict {
	el := ob.info.element
	if ob.reason != "" {
		return verdict{"noOracle", oracleForm(ob.reason), ob.reason}
	}
	d, dok := verdicts["dmd"][el]
	c, cok := verdicts["ldc2"][el]
	switch {
	case !dok || !cok:
		return verdict{"noOracle", "the runner reported nothing", "the runner reported nothing"}
	case strings.HasPrefix(d, "runner: ") || strings.HasPrefix(c, "runner: "):
		why := d
		if !strings.HasPrefix(why, "runner: ") {
			why = c
		}
		return verdict{"noOracle", "the module's runner doesn't build", why}
	case strings.HasPrefix(d, "replay: ") || strings.HasPrefix(c, "replay: "):
		// the replay the compiler rejects is left out of the runner (oracle.json "library" isolateReplays)
		why, compiler := d, "dmd"
		if !strings.HasPrefix(why, "replay: ") {
			why, compiler = c, "ldc2"
		}
		if declared, ok := strings.CutPrefix(why, "replay: declared: "); ok {
			return verdict{"noOracle", oracleForm(declared), declared}
		}
		return verdict{"noOracle", "its replay doesn't compile", compiler + ": " + strings.TrimPrefix(why, "replay: ")}
	case d == "" && c == "":
		return verdict{kind: "verified"}
	case (d == "" || strings.HasPrefix(d, "deviation: ")) && (c == "" || strings.HasPrefix(c, "deviation: ")):
		why := d
		if why == "" {
			why = c
		}
		form, _, _ := strings.Cut(strings.TrimPrefix(why, "deviation: "), ":")
		return verdict{"deviation", form, why}
	}
	why := "dmd: " + d
	if d == "" {
		why = "ldc2: " + c
	}
	return verdict{"fail", failForm(why), why}
}

// oracleForm is a noOracle reason's form.
func oracleForm(why string) string {
	if i := strings.Index(why, " ("); i > 0 {
		why = why[:i]
	}
	if i := strings.Index(why, ": "); i > 0 && !strings.HasPrefix(why, "Temurin") {
		why = why[:i]
	}
	if len(why) > 90 {
		why = why[:90]
	}
	return why
}

// failForm is a failure's form: the compiler and the assertion or exception kind.
func failForm(why string) string {
	compiler, rest, _ := strings.Cut(why, ": ")
	switch {
	case strings.Contains(rest, "core.exception.AssertError"), strings.Contains(rest, "Assertion failure"),
		strings.Contains(rest, ": unittest failure"), strings.Contains(rest, ": oracle: field "):
		return compiler + ": a result differs from Temurin's"
	case strings.Contains(rest, "compiler: "):
		return compiler + ": reaches a stub" // a stub's UnsupportedOperationException carries "compiler: ..."
	case strings.Contains(rest, ": oracle: the message differs"):
		return compiler + ": a result differs from Temurin's"
	case strings.HasPrefix(rest, "the runner failed") && strings.Contains(rest, "a call does not return within"):
		return compiler + ": a call does not return in D"
	case strings.HasPrefix(rest, "the runner failed"):
		return compiler + ": crashes (a call into an unbuilt or native symbol, or a null dereference)"
	}
	if i := strings.Index(rest, "): "); i > 0 {
		rest = rest[i+3:]
	}
	if len(rest) > 60 {
		rest = rest[:60]
	}
	return compiler + ": " + rest
}

// javaCall is a body's Temurin call.
func javaCall(ob *oracleBody) body.OracleBody {
	info := ob.info
	// the recorded inputs carry R14's twins (oracle.json "r14"), as the emit path's do
	call := body.OracleBody{Element: info.element, Type: info.typeID, Name: info.name, Static: info.static,
		Params: info.params, Returns: info.returns, Inputs: body.RecordedInputs(info.element, info.params, info.values),
		Abstract: ob.abstract, Concrete: ob.concrete, Inherited: ob.inherited, Fields: ob.fields,
		ResultFields: ob.resultFields, Statics: ob.statics, ArgEffects: ob.target.ArgEffects,
		Messages: ob.target.MessageRuntime != ""}
	switch {
	case info.ctor:
		call.Name, call.Ctor = "<init>", info.params
		if call.Ctor == nil {
			call.Ctor = []body.JType{}
		}
		call.SkipUnmade = ob.abstract && libReceivers().SkipUnmade
	case info.maker != nil:
		call.Ctor, call.SkipUnmade = info.maker.params, libReceivers().SkipUnmade
		call.Factory = factoryName(info.maker)
		call.Inputs = body.RecordedInputs(info.element, append(append([]body.JType{}, info.maker.params...),
			info.params...), info.values)
	}
	// the valid inputs (oracle.json "library" validInputs), each once
	seen := map[string]bool{}

	for _, in := range call.Inputs {
		seen[strings.Join(in, "\x00")] = true
	}
	for _, in := range info.valid {
		if k := strings.Join(in, "\x00"); !seen[k] {
			seen[k] = true
			call.Inputs = append(call.Inputs, in)
		}
	}
	// then the prepared cases: the valid inputs, else the first sampled ones, on a receiver advanced first
	if ob.prep != "" && info.maker != nil {
		prepared := info.valid
		if len(prepared) == 0 {
			prepared = call.Inputs[:min(3, len(call.Inputs))]
		}
		call.Prep, call.PrepFrom = ob.prep, len(call.Inputs)
		call.Inputs = append(call.Inputs, prepared...)
	}
	return call
}

// oracleOpens are the Java module/package pairs the driver opens: every package of the corpus.
func (l *library) oracleOpens() []string {
	seen := map[string]bool{}
	for _, u := range l.final.Corpus.Units {
		if u.Module != "" && u.Package != "" {
			seen[u.Module+"/"+u.Package] = true
		}
	}
	var out []string
	for k := range seen {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}

// importFlags are the -I roots: the tree's packages and the repository's.
func (l *library) importFlags() []string {
	var out []string
	pk, _ := filepath.Glob(filepath.Join(l.opts.Out, "packages", "*", "source"))
	sort.Strings(pk)
	for _, d := range pk {
		out = append(out, "-I"+d)
	}
	for _, r := range NewRepo(l.root).ImportRoots() {
		out = append(out, "-I"+r)
	}
	return out
}

// oracleArchives builds a compiler's archive of every tree module that compiles alone, and one of the hand-written
// modules the tree imports (compiled once with -i, the tree excluded).
func (l *library) oracleArchives(compiler, bin, dir string, jobs int) (string, string, error) {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", "", err
	}
	flags := append([]string{"-preview=dip1000"}, l.importFlags()...)
	treeFlags := flags
	if compiler == "dmd" {
		// each tree module is compiled alone, and DMD emits a template instance only in the module it attributes the
		// instantiation to: an instance every module reaches through another's signature (Iterable!(Object_)'s
		// interface, through Collection!(Object_)) is then emitted by none of them, and every runner using it fails
		// to load. -allinst emits each instance a module instantiates (LDC's objects already carry theirs).
		treeFlags = append([]string{"-allinst"}, flags...)
	}
	var sources []string
	filepath.Walk(filepath.Join(l.opts.Out, "packages"), func(path string, info os.FileInfo, err error) error {
		if err == nil && !info.IsDir() && strings.HasSuffix(path, ".d") {
			sources = append(sources, path)
		}
		return nil
	})
	sort.Strings(sources)
	objDir := filepath.Join(dir, "jdk")
	os.MkdirAll(objDir, 0o755)
	objs := make([]string, len(sources))
	n := len(sources)
	if jobs <= 0 {
		jobs = 24
	}
	sem := make(chan struct{}, jobs)
	var wg sync.WaitGroup
	for i := 0; i < n; i++ {
		wg.Add(1)
		sem <- struct{}{}
		go func(i int) {
			defer wg.Done()
			defer func() { <-sem }()
			o := filepath.Join(objDir, fmt.Sprintf("m%04d.o", i))
			cmd := exec.Command(bin, append(append([]string{"-c", "-of=" + o}, treeFlags...), sources[i])...)
			cmd.Env = CompilerEnv()
			if cmd.Run() == nil {
				objs[i] = o
			}
		}(i)
	}
	wg.Wait()
	var built []string
	for _, o := range objs {
		if o != "" {
			built = append(built, o)
		}
	}
	jdkLib := filepath.Join(dir, "libjdk.a")
	os.Remove(jdkLib)
	if out, err := exec.Command("ar", append([]string{"rcs", jdkLib}, built...)...).CombinedOutput(); err != nil {
		return "", "", fmt.Errorf("ar: %v: %s", err, out)
	}
	// the hand-written modules the tree imports, compiled once
	external := map[string]bool{"flint.java.internal.oraclesandbox": true}
	for _, s := range sources {
		data, _ := os.ReadFile(s)
		for _, m := range importedModules(string(data)) {
			if !strings.HasPrefix(m, l.opts.Prefix+".") && !l.treeModule(m) && !strings.HasPrefix(m, "std.") &&
				!strings.HasPrefix(m, "core.") {
				external[m] = true
			}
		}
	}
	var lines []string
	for _, m := range sortedKeys(external) {
		lines = append(lines, "static import "+m+";")
	}
	dummy := filepath.Join(dir, "handroots.d")
	os.WriteFile(dummy, []byte("module flint_compile_library_handroots;\n\n"+strings.Join(lines, "\n")+"\n"), 0o644)
	// one archive for the hand-written closure (-lib: never -op with absolute paths, which writes each object beside
	// its source in the repository)
	handLib := filepath.Join(dir, "libhand.a")
	os.Remove(handLib)
	// the tree's own modules stay out of the hand archive: once a package is cut over (C7), the tree declares its
	// types under the hand names (flint.java.lang.*) and its runtime under CompiledRuntimePrefix, which the hand
	// packages also import; compiled twice, every runner's link failed on multiple definitions
	excluded := []string{"-i=-" + l.opts.Prefix, "-i=-" + l.runtimePrefix()}
	for id := range l.cutOver {
		if lt := l.types[id]; lt != nil && lt.module != "" {
			excluded = append(excluded, "-i=-"+lt.module)
		}
	}
	sort.Strings(excluded[2:])
	cmd := exec.Command(bin, append(append(append([]string{"-lib", "-of=" + handLib}, excluded...), flags...),
		dummy)...)
	cmd.Dir, cmd.Env = dir, CompilerEnv()
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	if err := cmd.Run(); err != nil {
		return "", "", fmt.Errorf("the hand packages don't compile: %s", FirstError(stderr.String()))
	}
	return jdkLib, handLib, nil
}

// runnerTimeout and runnerBodyTimeout bound an oracle runner: every replay of a module, and one replay run alone (a
// replay case calls with Temurin's own 5 s budget, so a D call past these never returns).
const (
	runnerTimeout     = 180 * time.Second
	runnerBodyTimeout = 30 * time.Second
)

// libraryRunner is the oracle's runner: it runs the replays of one module, or one replay by its element.
func libraryRunner(module string) string {
	return `module flint_compile_library_oracle_runner;

import core.runtime : Runtime, UnitTestResult;
static import target = ` + module + `;

shared static this()
{
    Runtime.extendedModuleUnitTester = () => UnitTestResult(0, 0, true, false);
}

void main(string[] args) @system
{
    import core.stdc.stdio : printf;

    static foreach (test; __traits(getUnitTests, target))
    {{
        static foreach (uda; __traits(getAttributes, test))
        {
            static if (is(typeof(uda) == string) && uda.length > 12 && uda[0 .. 12] == "port:oracle ")
            if (args.length < 2 || args[1] == uda[12 .. $])
            {
                try
                {
                    test();
                    printf("PASS\t%.*s\n", cast(int) uda.length - 12, uda.ptr + 12);
                }
                catch (Throwable e)
                {
                    printf("FAIL\t%.*s\t%.*s(%d): %.*s\n", cast(int) uda.length - 12, uda.ptr + 12,
                        cast(int) e.file.length, e.file.ptr, cast(int) e.line, cast(int) e.msg.length, e.msg.ptr);
                }
            }
        }
    }}
}
`
}

// runModule builds one module's runner (its scratch copy with the replays, linked before the archives so its
// definitions win) and runs it; a crash reruns each replay alone. With isolateReplays, a replay the compiler rejects
// is dropped with the error as its verdict and the runner is built again with the rest.
func (l *library) runModule(compiler, bin, dir, module string, imports []string, jdkLib, handLib string,
	obs []*oracleBody) (map[string]string, string) {
	out := map[string]string{}
	os.RemoveAll(dir)
	os.MkdirAll(dir, 0o755)
	var source string
	filepath.Walk(filepath.Join(l.opts.Out, "packages"), func(path string, info os.FileInfo, err error) error {
		if err == nil && strings.HasSuffix(path, "/"+strings.ReplaceAll(module, ".", "/")+".d") {
			source = path
		}
		return nil
	})
	text, err := os.ReadFile(source)
	if err != nil {
		return out, "no source"
	}
	copyPath := filepath.Join(dir, "module.d")
	runner := filepath.Join(dir, "runner.d")
	os.WriteFile(runner, []byte(libraryRunner(module)), 0o644)
	exe := filepath.Join(dir, "runner")
	// the runners are about 17 MB each, two per module and compiler: only their sources stay (the disk filled on
	// 2026-12-04 while several whole-library oracles ran)
	defer func() {
		for _, f := range []string{exe, filepath.Join(dir, "runner.o"), filepath.Join(dir, "record", "runner"),
			filepath.Join(dir, "record", "runner.o")} {
			os.Remove(f)
		}
	}()
	// as the archive's objects are (oracleArchives): without its own template instances the runner pulls the module's
	// archive object in for one, and that object defines the module's symbols a second time. LDC too: its archive
	// object of a module carries an instance (AbstractCollection!(Runnable), Executors' after CL75) the runner's copy
	// of that module doesn't emit
	args := append([]string{"-allinst", "-unittest", "-preview=dip1000", "-of=" + exe}, l.importFlags()...)
	args = append(args, copyPath, runner, jdkLib, handLib, "-L--unresolved-symbols=ignore-all")
	for round := 0; ; round++ {
		copyText, spans := moduleCopy(string(text), imports, obs)
		os.WriteFile(copyPath, []byte(copyText), 0o644)
		cmd := limitedCommand(bin, args...)
		cmd.Dir, cmd.Env = dir, CompilerEnv()
		var stderr bytes.Buffer
		cmd.Stderr = &stderr
		err := cmd.Run()
		if err == nil {
			break
		}
		why := "runner: " + FirstError(stderr.String())
		bad, ok := culprits(runnerErrors(stderr.String(), copyPath), spans)
		if !libReceivers().IsolateReplays || !ok || round >= 12 {
			for _, ob := range obs {
				out[ob.info.element] = why
			}
			return out, why
		}
		var kept []*oracleBody
		for _, ob := range obs {
			if e, dropped := bad[ob]; dropped {
				out[ob.info.element] = "replay: its replay doesn't compile: " + head(e, 200)
				if i := strings.Index(e, "oracle: "); i >= 0 {
					// the oracle's own static assert names why the replay can't be built
					out[ob.info.element] = "replay: declared: " + strings.TrimRight(head(e[i+len("oracle: "):], 200), "\"`")
				}
				continue
			}
			kept = append(kept, ob)
		}
		obs = kept
		if len(obs) == 0 {
			return out, ""
		}
	}
	runOnce := func(only ...string) (string, string, error) {
		// a replay that doesn't return (round 11: GZIPInputStream#skipBytes on an object made without a constructor
		// loops on its null buffer, empty in D, where Java throws NullPointerException) is stopped: the whole module
		// gets runnerTimeout, a single body runnerBodyTimeout
		limit := runnerTimeout
		if len(only) > 0 {
			limit = runnerBodyTimeout
		}
		ctx, cancel := gocontext.WithTimeout(gocontext.Background(), limit)
		defer cancel()
		run := exec.CommandContext(ctx, exe, only...)
		// a body's temporary files go in the runner's own directory, never the system's
		run.Dir, run.Env = dir, append(os.Environ(), "TMPDIR="+dir)
		var so, se bytes.Buffer
		run.Stdout, run.Stderr = &so, &se
		err := run.Run()
		if ctx.Err() == gocontext.DeadlineExceeded {
			return so.String(), fmt.Sprintf("%s (a call does not return within %s in D)", se.String(), limit), ctx.Err()
		}
		return so.String(), se.String(), err
	}
	read := func(stdout string) {
		for _, line := range strings.Split(stdout, "\n") {
			parts := strings.SplitN(line, "\t", 3)
			switch {
			case len(parts) >= 2 && parts[0] == "PASS":
				out[parts[1]] = ""
			case len(parts) == 3 && parts[0] == "FAIL":
				out[parts[1]] = parts[2]
			}
		}
	}
	stdout, _, err := runOnce()
	if err == nil {
		read(stdout)
	} else {
		for _, ob := range obs {
			so, se, err := runOnce(ob.info.element)
			if err != nil {
				out[ob.info.element] = "the runner failed: " + tail(se, 200)
				continue
			}
			read(so)
		}
	}
	l.explainDifferences(compiler, bin, dir, module, string(text)+"\n"+strings.Join(newImports(string(text), imports), "\n")+"\n", jdkLib,
		handLib, obs, out)
	return out, ""
}

// explainDifferences names, for every body whose replay found a result or exception different from Temurin's, the
// first case that differs and what each side gave: the bodies' record unittests (body.DRecord, the translation
// validator's record mode) run in a second runner, and each record is compared with the case's recorded outcome.
func (l *library) explainDifferences(compiler, bin, dir, module, text, jdkLib, handLib string, obs []*oracleBody,
	out map[string]string) {
	if !libReceivers().RecordDifferences {
		return
	}
	var differing []*oracleBody
	var records []string
	for _, ob := range obs {
		if _, ok := replayAssertion(out[ob.info.element]); !ok {
			continue
		}
		rec, err := body.DRecord(ob.info.element, ob.target, ob.info.params, ob.cases)
		if err != nil {
			continue
		}
		differing = append(differing, ob)
		records = append(records, rec)
	}
	if len(differing) == 0 {
		return
	}
	rdir := filepath.Join(dir, "record")
	os.MkdirAll(rdir, 0o755)
	copyPath := filepath.Join(rdir, "module.d")
	// the records call the bodies as the replays do: through the module copy's forwarders, on the oracle's minimal
	// subclass
	base, unplaced := oracleBase(text, differing)
	for i, ob := range differing {
		records[i] = unforwarded(records[i], ob, unplaced)
	}
	os.WriteFile(copyPath, []byte(base+"\n"+strings.Join(records, "\n")+"\n"), 0o644)
	runner := filepath.Join(rdir, "runner.d")
	os.WriteFile(runner, []byte(strings.ReplaceAll(strings.ReplaceAll(libraryRunner(module), "port:oracle ",
		"port:record "), "flint_compile_library_oracle_runner", "flint_compile_library_record_runner")), 0o644)
	recMod := filepath.Join(rdir, body.RecordModule+".d")
	os.WriteFile(recMod, []byte(body.RecordModuleText), 0o644)
	exe := filepath.Join(rdir, "runner")
	args := append([]string{"-unittest", "-preview=dip1000", "-of=" + exe}, l.importFlags()...)
	args = append([]string{"-allinst"}, args...) // as the replay runner (runModule)
	args = append(args, copyPath, runner, recMod, jdkLib, handLib, "-L--unresolved-symbols=ignore-all")
	cmd := limitedCommand(bin, args...)
	cmd.Dir, cmd.Env = rdir, CompilerEnv()
	if cmd.Run() != nil {
		return
	}
	for _, ob := range differing {
		run := exec.Command(exe, ob.info.element)
		run.Dir, run.Env = rdir, append(os.Environ(), "TMPDIR="+rdir)
		var so bytes.Buffer
		run.Stdout = &so
		run.Run()
		out[ob.info.element] = recordVerdict(out[ob.info.element], ob,
			body.ParseRecords(so.String())[ob.info.element])
	}
}

// replayAssertion reports whether a runner's verdict is a replay assertion that failed (DMD says "unittest failure",
// LDC "Assertion failure"), and the file and line it names.
func replayAssertion(verdict string) (string, bool) {
	for _, msg := range []string{": unittest failure", ": Assertion failure"} {
		if file, ok := strings.CutSuffix(verdict, msg); ok {
			return file, true
		}
	}
	return verdict, false
}

// recordVerdict is a differing body's verdict with its records: the first case whose record differs from Temurin's
// outcome; when no case differs but for listed deviations, the deviation (R26 on the object's null fields,
// body.R26FieldCase, prefixed "deviation: "); when the rest differ only where D reaches a compiler stub, the stub (the
// body reaches a stub, as one that fails outside an assertion does). A case the replay leaves out is left out here
// too.
func recordVerdict(verdict string, ob *oracleBody, got map[string]string) string {
	differs, stub, r26 := "", "", ""
	instance := ob.target.Call != "" && (ob.target.New != "" || strings.HasPrefix(ob.target.Call, "self."))
	for i, c := range ob.cases {
		if !body.Replayed(c, ob.cases, ob.info.params, ob.target.CtorParams) {
			continue
		}
		d, ok := got[fmt.Sprint(i)]
		if !ok {
			d = "(no record: the runner stopped)"
		} else if body.RecordAgrees(c, d) {
			continue
		} else if alt, ok := ob.target.NullText(c, ob.info.returns); ok && d == string(alt) {
			continue
		}
		in := strings.Join(c.Args, ", ")
		if len(c.Ctor) > 0 {
			in = "new(" + strings.Join(c.Ctor, ", ") + ")." + in
		}
		at := fmt.Sprintf("case %d (%s): Temurin %s, D %s", i, head(in, 120), head(body.Outcome(c), 160), head(d, 200))
		switch _, msg, isStub := strings.Cut(d, ":compiler: "); {
		case isStub && strings.HasPrefix(d, "!"):
			if stub == "" {
				stub = fmt.Sprintf("compiler: %s (case %d (%s), where Temurin gave %s)", head(msg, 200), i,
					head(in, 120), head(body.Outcome(c), 160))
			}
		case instance && libReceivers().R26Fields && body.R26FieldCase(c, ob.info.params, ob.target.CtorParams, d):
			if r26 == "" {
				r26 = at
			}
		case differs == "":
			differs = "; " + at
		}
	}
	file, _ := replayAssertion(verdict)
	switch {
	case differs != "":
		return verdict + differs
	case r26 != "":
		return "deviation: R26: a null array or String field of the object is empty in D, where Temurin throws " +
			"NullPointerException (" + r26 + "; " + file + ")"
	case stub != "":
		return file + ": " + stub
	}
	// every compared case agrees in record mode: the difference is in what a record can't see (identity, accessors)
	return verdict + "; no case differs in record mode"
}

// clock measures the oracle's steps.
type clock struct{ last int64 }

func newClock() *clock { return &clock{last: nowSeconds()} }

func (c *clock) lap() int {
	now := nowSeconds()
	d := now - c.last
	c.last = now
	return int(d)
}

// writeOracle writes the oracle results beside the census.
func (l *library) writeOracle(res *LibraryOracle) error {
	data, err := json.MarshalIndent(res, "", " ")
	if err != nil {
		return err
	}
	return writeLibFile(filepath.Join(l.opts.Out, "oracle.json"), string(data)+"\n")
}

func nowSeconds() int64 { return time.Now().Unix() }
