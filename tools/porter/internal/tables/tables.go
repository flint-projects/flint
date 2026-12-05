// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

// Package tables reads the porter's rule tables: the api/compiler/*.json files (ADR-037 Phase B, B2;
// docs/spring/phase2/compiler-ir.md section 3), each under its schema in api/compiler/schema. The tables are policy,
// so they are data; the rules of Java and D themselves stay Go.
//
// The checkout is FLINT_ROOT when set, else the nearest parent of the executable, then of the working directory,
// that holds api/compiler. The tables load once, on first use; a missing or malformed table is a fatal error.
package tables

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
)

// Tables are every api/compiler table, loaded.
type Tables struct {
	Identifiers Identifiers
	Annotations Annotations
	TypeMap     TypeMap
	Areas       Areas
	Helpers     Helpers
	JavaObject  JavaObject
	Oracle      Oracle
	CFE         ControlFlowExceptions
	Rules       RuleTable
	Extension   ExtensionPolicy
	Validation  Validation
	Facades     FacadeTable
	Library     LibraryTable

	reserved    map[string]bool
	annotations map[string]*Annotation
	types       map[string]*TypeRow
	valueKinds  map[string]bool
	sets        map[string]map[string]bool
}

// Files are the tables by file name, with the schema each declares.
var Files = map[string]string{
	"identifiers.json":             "flint.compiler.identifiers/1",
	"annotations.json":             "flint.compiler.annotations/1",
	"type-map.json":                "flint.compiler.type-map/1",
	"areas.json":                   "flint.compiler.areas/1",
	"helpers.json":                 "flint.compiler.helpers/1",
	"java-object.json":             "flint.compiler.java-object/1",
	"oracle.json":                  "flint.compiler.oracle/1",
	"control-flow-exceptions.json": "flint.compiler.cfe/1",
	"rules.json":                   "flint.compiler.rules/1",
	"extension-policy.json":        "flint.compiler.extension-policy/1",
	"validation.json":              "flint.compiler.validation/1",
	"facades.json":                 "flint.compiler.facades/1",
	"library.json":                 "flint.compiler.library/1",
}

// FacadeTable is facades.json: the hand-written generic façades and their O4 choices (compiler-ir.md 4.4).
type FacadeTable struct {
	Schema      string   `json:"schema"`
	Description string   `json:"description"`
	Facades     []Facade `json:"facades"`
}

// Facade is one hand-written generic façade: its module, the members O4's façade rule F1 made ()-templates, the
// non-virtual members with bodies that stay functions (with the reason), its engine and the cap on its naming cost.
type Facade struct {
	Java      string            `json:"java"`
	Module    string            `json:"module"`
	D         string            `json:"d"`
	Arity     int               `json:"arity"`
	Naming    int               `json:"naming"`
	Engine    string            `json:"engine,omitempty"`
	Lazy      []string          `json:"lazy,omitempty"`
	Functions map[string]string `json:"functions,omitempty"`
	Reason    string            `json:"reason,omitempty"`
}

// Names is a documented list of names.
type Names struct {
	Names  []string `json:"names"`
	Reason string   `json:"reason"`
}

// Identifiers is identifiers.json: Java names in D (R19) and digit grouping (B2).
type Identifiers struct {
	Schema      string `json:"schema"`
	Description string `json:"description"`
	Replace     []struct {
		Java   string `json:"java"`
		D      string `json:"d"`
		Rule   string `json:"rule"`
		Reason string `json:"reason"`
	} `json:"replace"`
	Reserved struct {
		Rule   string   `json:"rule"`
		Suffix string   `json:"suffix"`
		Reason string   `json:"reason"`
		Words  []string `json:"words"`
	} `json:"reserved"`
	DigitGrouping struct {
		Rule      string `json:"rule"`
		MinDigits int    `json:"minDigits"`
		Group     int    `json:"group"`
		Separator string `json:"separator"`
		Reason    string `json:"reason"`
	} `json:"digitGrouping"`
}

// Annotation is one annotations.json row.
type Annotation struct {
	Name   string   `json:"name"`
	Java   []string `json:"java"`
	Effect string   `json:"effect"` // ignore, nullable, deprecated or pragma
	Pragma string   `json:"pragma"`
	Local  bool     `json:"local"`
	Rules  []string `json:"rules"`
	Reason string   `json:"reason"`
}

// Annotations is annotations.json.
type Annotations struct {
	Schema      string        `json:"schema"`
	Description string        `json:"description"`
	Annotations []*Annotation `json:"annotations"`
}

// Spelling is a type's D spelling with the rules it adds to the declaration's row.
type Spelling struct {
	D     string   `json:"d"`
	Rules []string `json:"rules"`
}

// TypeRow is one type-map.json row.
type TypeRow struct {
	Java          string    `json:"java"`
	Primitive     bool      `json:"primitive"`
	D             string    `json:"d"`
	Rules         []string  `json:"rules"`
	Rule          string    `json:"rule"`
	Element       *Spelling `json:"element"`
	Nullable      *Spelling `json:"nullable"`
	Scope         []string  `json:"scope"`
	Outside       string    `json:"outside"`
	Spelled       string    `json:"spelled"`
	Symbol        string    `json:"symbol"`
	Import        []string  `json:"import"`
	Arity         int       `json:"arity"`
	Raw           string    `json:"raw"`
	Druntime      string    `json:"druntime"`
	ThrowableRoot bool      `json:"throwableRoot"`
	Plan          []string  `json:"plan"`
	Refuse        string    `json:"refuse"`
	Base          string    `json:"base"`
	Reason        string    `json:"reason"`
}

// TypeMap is type-map.json.
type TypeMap struct {
	Schema      string     `json:"schema"`
	Description string     `json:"description"`
	Types       []*TypeRow `json:"types"`
	ValueKinds  struct {
		Kinds    []string `json:"kinds"`
		Nullable string   `json:"nullable"`
		Rules    []string `json:"rules"`
		Reason   string   `json:"reason"`
	} `json:"valueKinds"`
	Imports [][2]string `json:"imports"`
}

// Areas is areas.json.
type Areas struct {
	Schema      string `json:"schema"`
	Description string `json:"description"`
	Areas       []struct {
		Prefix  string `json:"prefix"`
		Package string `json:"package"`
	} `json:"areas"`
	Default struct {
		Components int    `json:"components"`
		Package    string `json:"package"`
		Reason     string `json:"reason"`
	} `json:"default"`
	LicenceSibling struct {
		Package string `json:"package"`
		Reason  string `json:"reason"`
	} `json:"licenceSibling"`
}

// LibraryTable is library.json: the whole-library compile's element rules (ADR-038).
type LibraryTable struct {
	Schema          string                         `json:"schema"`
	Description     string                         `json:"description"`
	Intrinsics      map[string]*LibraryIntrinsic   `json:"intrinsics"`
	CallerClassNull map[string]string              `json:"callerClassNull"`
	Constants       map[string]*LibraryConstantRow `json:"constants"`
	EngineTypes     map[string]*LibraryEngineType  `json:"engineTypes"`
	JavaRoots       LibraryJavaRoots               `json:"javaRoots"`
}

// LibraryJavaRoots is R1's map of a D root under `flint.` back to the upstream's Java package root (Q14, CL90): a root
// maps to its value, a null value is Flint's own runtime (no Java name), and any other root is Default plus the root.
type LibraryJavaRoots struct {
	Reason  string             `json:"reason"`
	Roots   map[string]*string `json:"roots"`
	Default string             `json:"default"`
}

// LibraryEngineType is M3: a JDK-internal type the compiled tree spells as a type of its runtime support.
type LibraryEngineType struct {
	Module string `json:"module"`
	D      string `json:"d"`
	Rule   string `json:"rule"`
	Reason string `json:"reason"`
}

// EngineType is library.json's runtime type for a JDK-internal type (nil: none).
func EngineType(java string) *LibraryEngineType { return T().Library.EngineTypes[java] }

// LibraryConstantRow is a static the compiled tree reads as a value: FIR's constant text and the reason.
type LibraryConstantRow struct {
	Value  string `json:"value"`
	Reason string `json:"reason"`
}

// LibraryConstant is library.json's value for a field symbol (nil: none).
func LibraryConstant(sym string) *LibraryConstantRow { return T().Library.Constants[sym] }

// LibraryIntrinsic is a Java element the compiled tree implements in its own runtime support module.
type LibraryIntrinsic struct {
	Module   string   `json:"module"`
	Function string   `json:"function"`
	Params   []string `json:"params"`
	Attrs    []string `json:"attrs"`
	Rule     string   `json:"rule"`
	Reason   string   `json:"reason"`
	// Receiver: an instance member, called as function(receiver, args...)
	Receiver bool `json:"receiver"`
	// Formatters (CL100): the call's last argument is one of these static fields (Preconditions' AIOOBE_FORMATTER,
	// by "owner.NAME") or "null", and is dropped; its value is the function's template argument, which picks the
	// exception the runtime throws. Any other last argument refuses the call. params omit it.
	Formatters map[string]string `json:"formatters,omitempty"`
}

// Intrinsic is library.json's intrinsic for a Java element (nil: none).
func Intrinsic(element string) *LibraryIntrinsic { return T().Library.Intrinsics[element] }

// CallerClassNull is the reason a method's Reflection.getCallerClass() folds to null ("" when it doesn't).
func CallerClassNull(element string) string { return T().Library.CallerClassNull[element] }

// Helper is one helpers.json row: a D function translated bodies call.
type Helper struct {
	Module   string   `json:"module"`
	Function string   `json:"function"`
	Attrs    []string `json:"attrs"`
	Rule     string   `json:"rule"`
	Operator string   `json:"operator"`
	Type     string   `json:"type"`
	Reason   string   `json:"reason"`
}

// Helpers is helpers.json.
type Helpers struct {
	Schema      string             `json:"schema"`
	Description string             `json:"description"`
	Helpers     map[string]*Helper `json:"helpers"`
}

// JavaObject is java-object.json.
type JavaObject struct {
	Schema          string            `json:"schema"`
	Description     string            `json:"description"`
	R11Heads        map[string]string `json:"r11Heads"`
	MixinMembers    Names             `json:"mixinMembers"`
	DruntimeClasses Names             `json:"druntimeClasses"`
	ObjectMembers   Names             `json:"objectMembers"`
	FinalMethods    Names             `json:"finalMethods"`
	ArraySupertypes Names             `json:"arraySupertypes"`
}

// Blocking is one oracle.json "blocking" row: calls the oracle never runs on Temurin.
type Blocking struct {
	Java      string   `json:"java"`
	Methods   []string `json:"methods"`
	Receivers []string `json:"receivers"`
	MaxArgs   *int     `json:"maxArgs"`
	Why       string   `json:"why"`
}

// Oracle is oracle.json.
type Oracle struct {
	Schema            string `json:"schema"`
	Description       string `json:"description"`
	MaxCases          int    `json:"maxCases"`
	CallTimeoutMillis int    `json:"callTimeoutMillis"`
	VMLimits          struct {
		Throwables []string `json:"throwables"`
		Reason     string   `json:"reason"`
	} `json:"vmLimits"`
	Blocking     []*Blocking `json:"blocking"`
	BlockingNote string      `json:"blockingNote"`
	Sandbox      struct {
		FileStreams    []string `json:"fileStreams"`
		FileOperations []string `json:"fileOperations"`
		Reason         string   `json:"reason"`
	} `json:"sandbox"`
	// Arrays says how an array parameter is sampled and an array result compared.
	Arrays OracleArrays `json:"arrays"`
	// Results are the reference result types compared through their accessors.
	Results       []*OracleResult `json:"results"`
	ResultsReason string          `json:"resultsReason"`
	// Interfaces are the generic interface parameter types sampled from a fixed menu of constructions.
	Interfaces       []*OracleInterface `json:"interfaces"`
	InterfacesReason string             `json:"interfacesReason"`
	// Receivers says how the object of a body that reads it is made when the class is abstract.
	Receivers OracleReceivers `json:"receivers"`
	// R14 says how a String input holding a lone surrogate, which D's UTF-8 strings hold as U+FFFD, is compared.
	R14 OracleR14 `json:"r14"`
	// Adoption says which IR-only bodies land without an oracle (--ir-adopt).
	Adoption OracleAdoption `json:"adoption"`
	// Natives are the sample types whose objects need native code, and the D version that provides it.
	Natives OracleNatives `json:"natives"`
	// Library says how the whole-library compile's oracle makes receivers and compares results.
	Library OracleLibrary `json:"library"`
}

// OracleLibrary is oracle.json's "library": the whole-library compile's oracle (ADR-038). ConstructedReceivers makes
// an instance body's object per case through a compiled constructor of its class with sampleable parameters, the
// same one on Temurin and in D; without one, ZeroedFields makes D's object without a constructor with every field
// zero, as Temurin's allocateInstance does. SkipUnmade leaves out a case whose receiver the constructor doesn't make
// on Temurin. RecordDifferences names, for each body whose replay disagrees, the first differing case and what each
// side gave (D's record mode).
type OracleLibrary struct {
	ConstructedReceivers bool `json:"constructedReceivers"`
	ZeroedFields         bool `json:"zeroedFields"`
	SkipUnmade           bool `json:"skipUnmade"`
	RecordDifferences    bool `json:"recordDifferences"`
	// R26Fields runs, without comparing, a case where Temurin throws NullPointerException on an object made without
	// a constructor: its null array and String fields are empty in D (R26).
	R26Fields bool `json:"r26Fields"`
	// Fallback also runs a body whose receiver is constructed on an object made without a constructor; that run's
	// verdict stands when the constructed one gives none (the constructor reaches a stub, or makes no receiver on
	// Temurin).
	Fallback bool `json:"fallback"`
	// ErasedInstances runs a generic class's members on its erased D instance: each template parameter bound to its
	// erasure's compiled class (Object_ without a bound).
	ErasedInstances bool `json:"erasedInstances"`
	// ConcreteReceivers runs an abstract class's or an interface's instance body on a compiled concrete subclass or
	// implementation that G2 marks instantiated and that reaches the body by Java's dispatch.
	ConcreteReceivers bool `json:"concreteReceivers"`
	// MinimalSubclass makes an abstract class's object, for its constructor bodies and for an instance body no
	// concrete receiver reaches, as the emit path's minimal subclass ("receivers").
	MinimalSubclass bool `json:"minimalSubclass"`
	// InheritedLookup finds a body on Temurin through the class's supertypes when the class doesn't declare it (a
	// default method the compile copies into an implementing class, CL26).
	InheritedLookup bool `json:"inheritedLookup"`
	// IsolateReplays drops the replays a module runner's compile errors name, and builds the runner with the rest.
	IsolateReplays bool `json:"isolateReplays"`
	// Effects compares, after a void body returns on an object made per case, and after a constructor body, the
	// object's fields (at most MaxFields, its class's first, then its superclasses').
	Effects   bool `json:"effects"`
	MaxFields int  `json:"maxFields"`
	// ObjectResults compares a non-null result of a compiled class by its class and its fields (the declared result
	// class's, as Effects picks them).
	ObjectResults bool `json:"objectResults"`
	// LongArrays is the length past which an array result is compared by its length and a digest of its elements.
	LongArrays int `json:"longArrays"`
	// RunnerMemoryBytes limits each runner compile's address space (0: no limit).
	RunnerMemoryBytes int64 `json:"runnerMemoryBytes"`
	// OwnMinimalSubclass makes an abstract class's objects as the oracle's own minimal subclass, declared in the
	// module copy, instead of std.typecons.BlackHole (which can't forward constructors with default arguments or
	// reach package and protected abstract methods).
	OwnMinimalSubclass bool `json:"ownMinimalSubclass"`
	// IdentityHashes compares a String result with its identity hashes (a class name, '@' and hex digits) masked on
	// both sides: the hash differs between two runs of one JVM.
	IdentityHashes bool `json:"identityHashes"`
	// PrivateForwarders calls a private or protected static method through a forwarder inserted into its class in
	// the module copy when the method shares its name with another member: a call through the class's name skips an
	// overload set's first member when it is private or protected.
	PrivateForwarders bool `json:"privateForwarders"`
	// ThrowableState compares a constructed throwable's getMessage(), getCause() (by null-ness) and, for a class
	// made as itself, getClass().getName(), read in D through the compiled tree's runtime.
	ThrowableState bool `json:"throwableState"`
	// ArgumentEffects compares the arrays passed to a body after each case; StaticEffects the static fields a static
	// body (or a method of its class it calls) writes, set to Temurin's values before each call.
	ArgumentEffects bool `json:"argumentEffects"`
	StaticEffects   bool `json:"staticEffects"`
	// EvidenceBuckets counts a body verified only on what its cases threw (or on its constructor not throwing) as
	// "verified (exception only)", with its cause, apart from the verified bodies whose results or state compared.
	EvidenceBuckets bool `json:"evidenceBuckets"`
	// ValidInputs records each body also with argument lists built to pass its preconditions (its guards, read from
	// the IR, or its parameters' names): distinct small counts and indexes, non-empty arrays and Strings, ranges
	// inside them; a receiver's constructor gets its own.
	ValidInputs bool `json:"validInputs"`
	// AdvanceWith are the zero-argument methods (by Java name, the first the receiver's class has) a constructed
	// receiver calls before the body in extra cases: Java state a fresh object never has (a stream read once).
	AdvanceWith []string `json:"advanceWith"`
	// RangeChecks are the range-check methods (by name) whose calls validInputs reads as guards, each with Java's
	// contract (checkIndex, checkFromToIndex, checkFromIndexSize, Arrays.rangeCheck); FactoryNames the static
	// factories an object sample or a receiver prefers, in order.
	RangeChecks []string `json:"rangeChecks"`
	// StubVerdictStands keeps "reaches a stub" as the verdict of a body whose constructed receiver's run reaches a
	// compiler stub, instead of falling back to the run on an object made without a constructor.
	StubVerdictStands bool `json:"stubVerdictStands"`
	// SoleThrows compares the thrown exception's message too for a body whose sole action is throwing an exception it
	// makes from literals: class and message are its whole behaviour, full evidence ("contract").
	SoleThrows bool `json:"soleThrows"`
	// ObjectDepth bounds how deep an object sample's own arguments are built from objects (a constructor or factory
	// taking objects, an inner class's outer instance); ValueSamples are the declared samples of common value types,
	// each a static field or a static call with literal arguments on Type or on From.
	ObjectDepth int `json:"objectDepth"`
	// NestedFields is how many fields of the object a reference field holds are compared, one level down.
	NestedFields int           `json:"nestedFields"`
	ValueSamples []ValueSample `json:"valueSamples"`
	FactoryNames []string      `json:"factoryNames"`
	// Boxes are the box result types compared through their accessor.
	Boxes []*OracleBox `json:"boxes"`
	// NoRun are the bodies the oracle never runs on Temurin.
	NoRun OracleNoRun `json:"noRun"`
	// NoOracleReasons are the declared reasons a compiled body has no oracle verdict (ADR-038's listed reasons).
	NoOracleReasons []*OracleNoOracleReason `json:"noOracleReasons"`
	Reason          string                  `json:"reason"`
}

// OracleBox is one "library" boxes row: a box type, its accessor and the primitive the accessor returns.
type OracleBox struct {
	Java     string `json:"java"`
	Accessor string `json:"accessor"`
	Returns  string `json:"returns"`
}

// OracleNoRun is the "library" noRun row: the types whose members, and whose calls (followed through the compiled
// bodies when Transitive), the oracle never runs on Temurin, apart from each type's listed reads.
type OracleNoRun struct {
	Transitive bool               `json:"transitive"`
	Types      []*OracleNoRunType `json:"types"`
	Reason     string             `json:"reason"`
}

// OracleNoRunType is one no-run type and the members of it a body may still call (reads with no effect).
type OracleNoRunType struct {
	Java  string   `json:"java"`
	Allow []string `json:"allow,omitempty"`
	Why   string   `json:"why,omitempty"`
}

// TypeOf is the no-run row of a type or of a type nested in it, or nil.
func (n *OracleNoRun) TypeOf(id string) *OracleNoRunType {
	for _, t := range n.Types {
		if id == t.Java || strings.HasPrefix(id, t.Java+".") {
			return t
		}
	}
	return nil
}

// Allows reports whether a member of the type is a listed read.
func (t *OracleNoRunType) Allows(name string) bool {
	for _, a := range t.Allow {
		if a == name {
			return true
		}
	}
	return false
}

// OracleNoOracleReason is one declared reason a compiled body has no oracle verdict: the census form it covers, the
// bodies it held in the last census, and why the oracle can't judge them.
type OracleNoOracleReason struct {
	Form   string `json:"form"`
	Count  int    `json:"count"`
	Reason string `json:"reason"`
}

// DeclaredNoOracle is the declared reason covering a noOracle form, or nil.
func DeclaredNoOracle(form string) *OracleNoOracleReason {
	for _, r := range T().Oracle.Library.NoOracleReasons {
		if form == r.Form || strings.HasPrefix(form, r.Form) {
			return r
		}
	}
	return nil
}

// OracleNatives is oracle.json's "natives": a replay case that builds a sample of one of these types needs the
// version (FlintNativeOpenssl), so it is written inside `version (...)`, and the oracle's runner links the natives.
type OracleNatives struct {
	Samples []*OracleNativeSample `json:"samples"`
	Reason  string                `json:"reason"`
}

// OracleNativeSample is one "natives" row: a Java type and the D version its objects need.
type OracleNativeSample struct {
	Java    string `json:"java"`
	Version string `json:"version"`
}

// OracleR14 is oracle.json's "r14": with LoneSurrogateTwins, each input passing a String with a lone surrogate is
// also recorded with U+FFFD in its place (what D receives), and that twin's outcome is the one D is held to.
type OracleR14 struct {
	LoneSurrogateTwins bool   `json:"loneSurrogateTwins"`
	Reason             string `json:"reason"`
}

// OracleAdoption is oracle.json's "adoption": a body only the FIR passes lower lands when its replay passes, or when
// its noOracle reason starts with one of NoOracleReasons (none yet).
type OracleAdoption struct {
	NoOracleReasons []string `json:"noOracleReasons"`
	Reason          string   `json:"reason"`
}

// AdoptsWithoutOracle reports whether an IR-only body whose oracle can't check it, for the given reason, still lands.
func AdoptsWithoutOracle(reason string) bool {
	for _, prefix := range T().Oracle.Adoption.NoOracleReasons {
		if strings.HasPrefix(reason, prefix) {
			return true
		}
	}
	return false
}

// OracleArrays is oracle.json's "arrays": an array of primitives or Strings is sampled as null (when Null) and as each
// shape, the element type's own samples at the shape's indices (wrapping); an array of a reference type as null and
// each of ReferenceShapes, whose lengths are all that count (its elements are null).
type OracleArrays struct {
	Shapes          [][]int `json:"shapes"`
	ReferenceShapes [][]int `json:"referenceShapes"`
	Null            bool    `json:"null"`
	Reason          string  `json:"reason"`
}

// OracleObserver is one zero-argument accessor a result row compares through, with its Java result type (a primitive
// keyword or java.lang.String).
type OracleObserver struct {
	Method  string `json:"method"`
	Returns string `json:"returns"`
}

// OracleResult is one oracle.json "results" row: a non-null result of the Java type is compared through each
// observer's value (or the exception it throws) in order.
type OracleResult struct {
	Java      string            `json:"java"`
	Observers []*OracleObserver `json:"observers"`
}

// OracleInterfaceSample is one construction of a generic interface: its Java expression and its D expression, where
// {type} is the parameter's D type and {1}..{N} its type arguments' D spellings. When lists the Java type arguments it
// needs ("*" for any); an empty When fits any arguments.
type OracleInterfaceSample struct {
	When []string `json:"when"`
	Java string   `json:"java"`
	D    string   `json:"d"`
	// Imports are the (name, module) pairs D needs beyond the parameter's own type, which the module imports already.
	Imports [][2]string `json:"imports"`
}

// OracleInterface is one oracle.json "interfaces" row: a parameter of the interface is sampled as null and each
// sample whose When fits its type arguments.
type OracleInterface struct {
	Java    string                   `json:"java"`
	Arity   int                      `json:"arity"`
	Samples []*OracleInterfaceSample `json:"samples"`
}

// OracleReceivers is oracle.json's "receivers": an abstract class's body that reads its object runs on an instance
// of a minimal concrete subclass made through one of the class's constructors (Java: a generated subclass whose
// constructor calls it; D: std.typecons.BlackHole of the class). A case where the subclass's missing method is called
// (Unimplemented on Temurin) leaves the body without an oracle.
type OracleReceivers struct {
	AbstractSubclass bool   `json:"abstractSubclass"`
	Unimplemented    string `json:"unimplemented"`
	// SkipUnmade leaves out a case whose receiver's constructor throws on Temurin, for a receiver made through an
	// abstract class's subclass or a constructor that takes an array: the case tests the constructor, which its own
	// oracle covers.
	SkipUnmade bool `json:"skipUnmade"`
	// SelfResult compares a result that is the body's own object (a fluent setter's `return this`) by identity.
	SelfResult bool   `json:"selfResult"`
	Reason     string `json:"reason"`
}

// ControlFlowExceptions is control-flow-exceptions.json (O5's table; no pass reads it yet).
type ControlFlowExceptions struct {
	Schema      string `json:"schema"`
	Description string `json:"description"`
	Exceptions  []struct {
		Java    string `json:"java"`
		D       string `json:"d"`
		Hand    string `json:"hand"`
		Via     string `json:"via"`
		Pending string `json:"pending"`
	} `json:"exceptions"`
}

// Rule is one rules.json row.
type Rule struct {
	ID      string   `json:"id"`
	Kind    string   `json:"kind"`
	Title   string   `json:"title"`
	Anchor  string   `json:"anchor"`
	Passes  []string `json:"passes"`
	Tables  []string `json:"tables"`
	Goldens []string `json:"goldens"`
}

// VRule is one validation.json rule: a V-rule of G9's pre-emit validation (graalvm-design.md section 8).
type VRule struct {
	ID       string   `json:"id"`
	Title    string   `json:"title"`
	Check    string   `json:"check"`
	Predicts []string `json:"predicts"`
	Hint     string   `json:"hint"`
	Form     string   `json:"form"`
}

// Validation is validation.json: the V-rules, druntime's reserved class names and the cascade messages.
type Validation struct {
	Schema          string   `json:"schema"`
	Description     string   `json:"description"`
	Rules           []*VRule `json:"rules"`
	ReservedClasses Names    `json:"reservedClasses"`
	Cascades        Names    `json:"cascades"`
	AnalysisRules   struct {
		Reason string            `json:"reason"`
		Rules  map[string]string `json:"rules"`
	} `json:"analysisRules"`
}

// AnalysisVRule is the V-rule a whole-library analysis rule (CL<n>) implements ("" when it maps to none).
func AnalysisVRule(cl string) string { return T().Validation.AnalysisRules.Rules[cl] }

// VRules are the validation rules in table order.
func VRules() []*VRule { return T().Validation.Rules }

// VRuleOf is a validation rule by ID, or nil.
func VRuleOf(id string) *VRule {
	for _, r := range T().Validation.Rules {
		if r.ID == id {
			return r
		}
	}
	return nil
}

// ReservedClass reports whether druntime's object.d alone may define a class of this name.
func ReservedClass(name string) bool { return T().sets["reservedClasses"][name] }

// Cascades are the messages that follow an earlier D error (regular expressions).
func Cascades() []string { return T().Validation.Cascades.Names }

// RuleTable is rules.json.
type RuleTable struct {
	Schema      string  `json:"schema"`
	Description string  `json:"description"`
	Rules       []*Rule `json:"rules"`
}

var (
	mu     sync.Mutex
	loaded *Tables
	root   string
)

// SetRoot names the checkout whose tables load; it must run before the first use (cmd/flint-porter's main).
func SetRoot(dir string) {
	mu.Lock()
	defer mu.Unlock()
	if loaded != nil && dir != root {
		panic("tables: SetRoot after the tables loaded from " + root)
	}
	root = dir
}

// Root is the checkout the tables load from.
func Root() string {
	T()
	return root
}

// T is the loaded tables.
func T() *Tables {
	mu.Lock()
	defer mu.Unlock()
	if loaded == nil {
		if root == "" {
			r, err := findRoot()
			if err != nil {
				panic(err)
			}
			root = r
		}
		t, err := Load(root)
		if err != nil {
			panic(err)
		}
		loaded = t
	}
	return loaded
}

func findRoot() (string, error) {
	if r := os.Getenv("FLINT_ROOT"); r != "" {
		return filepath.EvalSymlinks(r)
	}
	var starts []string
	if exe, err := os.Executable(); err == nil {
		if resolved, err := filepath.EvalSymlinks(exe); err == nil {
			starts = append(starts, filepath.Dir(resolved))
		}
	}
	if wd, err := os.Getwd(); err == nil {
		starts = append(starts, wd)
	}
	for _, dir := range starts {
		for d := dir; ; d = filepath.Dir(d) {
			if _, err := os.Stat(filepath.Join(d, "api", "compiler", "rules.json")); err == nil {
				return filepath.EvalSymlinks(d)
			}
			if filepath.Dir(d) == d {
				break
			}
		}
	}
	return "", fmt.Errorf("tables: no Flint checkout (api/compiler) above the executable or the working directory; " +
		"set FLINT_ROOT")
}

// decode reads one table strictly: unknown fields and a wrong schema are errors.
func decode(dir, name string, into any) error {
	path := filepath.Join(dir, "api", "compiler", name)
	raw, err := os.ReadFile(path)
	if err != nil {
		return fmt.Errorf("tables: %v", err)
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	if err := dec.Decode(into); err != nil {
		return fmt.Errorf("tables: %s: %v", path, err)
	}
	var head struct {
		Schema string `json:"schema"`
	}
	_ = json.Unmarshal(raw, &head)
	if head.Schema != Files[name] {
		return fmt.Errorf("tables: %s: schema %q, want %s", path, head.Schema, Files[name])
	}
	return nil
}

// Load reads every table of a checkout and checks what the porter relies on.
func Load(dir string) (*Tables, error) {
	t := &Tables{}
	for name, into := range map[string]any{
		"identifiers.json": &t.Identifiers, "annotations.json": &t.Annotations, "type-map.json": &t.TypeMap,
		"areas.json": &t.Areas, "helpers.json": &t.Helpers, "java-object.json": &t.JavaObject,
		"oracle.json": &t.Oracle, "control-flow-exceptions.json": &t.CFE, "rules.json": &t.Rules,
		"extension-policy.json": &t.Extension,
		"validation.json":       &t.Validation,
		"facades.json":          &t.Facades,
		"library.json":          &t.Library,
	} {
		if err := decode(dir, name, into); err != nil {
			return nil, err
		}
	}
	return t, t.index()
}

func (t *Tables) index() error {
	t.reserved = map[string]bool{}
	for _, w := range t.Identifiers.Reserved.Words {
		t.reserved[w] = true
	}
	t.annotations = map[string]*Annotation{}
	for _, a := range t.Annotations.Annotations {
		if _, dup := t.annotations[a.Name]; dup {
			return fmt.Errorf("tables: annotations.json lists %s twice", a.Name)
		}
		switch a.Effect {
		case "ignore", "nullable", "deprecated":
			if a.Reason == "" {
				return fmt.Errorf("tables: annotations.json: %s needs a reason", a.Name)
			}
		case "pragma":
			if a.Pragma == "" {
				return fmt.Errorf("tables: annotations.json: %s needs its pragma", a.Name)
			}
		default:
			return fmt.Errorf("tables: annotations.json: %s has effect %q, which the porter does not apply", a.Name,
				a.Effect)
		}
		t.annotations[a.Name] = a
	}
	t.types = map[string]*TypeRow{}
	for _, r := range t.TypeMap.Types {
		if _, dup := t.types[r.Java]; dup {
			return fmt.Errorf("tables: type-map.json lists %s twice", r.Java)
		}
		t.types[r.Java] = r
	}
	t.valueKinds = map[string]bool{}
	for _, k := range t.TypeMap.ValueKinds.Kinds {
		t.valueKinds[k] = true
	}
	t.sets = map[string]map[string]bool{}
	for name, list := range map[string][]string{
		"druntime": t.JavaObject.DruntimeClasses.Names, "objectMembers": t.JavaObject.ObjectMembers.Names,
		"finalMethods": t.JavaObject.FinalMethods.Names, "arraySupertypes": t.JavaObject.ArraySupertypes.Names,
		"vmLimits": t.Oracle.VMLimits.Throwables, "fileStreams": t.Oracle.Sandbox.FileStreams,
		"fileOperations": t.Oracle.Sandbox.FileOperations, "reservedClasses": t.Validation.ReservedClasses.Names,
	} {
		t.sets[name] = map[string]bool{}
		for _, n := range list {
			t.sets[name][n] = true
		}
	}
	for id, h := range t.Helpers.Helpers {
		if h.Module == "" || h.Function == "" {
			return fmt.Errorf("tables: helpers.json: %s needs a module and a function", id)
		}
	}
	if err := t.checkExtension(); err != nil {
		return err
	}
	for _, r := range t.Validation.Rules {
		for _, p := range r.Predicts {
			if _, err := regexp.Compile(p); err != nil {
				return fmt.Errorf("tables: validation.json: %s: %v", r.ID, err)
			}
		}
	}
	for _, p := range t.Validation.Cascades.Names {
		if _, err := regexp.Compile(p); err != nil {
			return fmt.Errorf("tables: validation.json: cascades: %v", err)
		}
	}
	return t.checkOracle()
}

// ExtensionPolicy is extension-policy.json (G1, the analysis): the extension policy rows of each element kind in
// library and app mode. The conditions are the analysis's vocabulary (tools/porter/internal/analysis), which checks
// them when it loads the table.
type ExtensionPolicy struct {
	Schema           string     `json:"schema"`
	Description      string     `json:"description"`
	InternalPackages Names      `json:"internalPackages"`
	Library          PolicyMode `json:"library"`
	App              PolicyMode `json:"app"`
}

// PolicyMode is one mode's rows per element kind.
type PolicyMode struct {
	Type          []*PolicyRow `json:"type"`
	MethodEntry   []*PolicyRow `json:"methodEntry"`
	MethodTargets []*PolicyRow `json:"methodTargets"`
	FieldWrites   []*PolicyRow `json:"fieldWrites"`
}

// PolicyRow is one condition and the policy it gives, with its reason.
type PolicyRow struct {
	When   string `json:"when"`
	Policy string `json:"policy"`
	Reason string `json:"reason"`
}

// Kinds are the mode's row lists by element kind, in a fixed order.
func (m *PolicyMode) Kinds() [][2]any {
	return [][2]any{{"type", m.Type}, {"methodEntry", m.MethodEntry}, {"methodTargets", m.MethodTargets},
		{"fieldWrites", m.FieldWrites}}
}

// Extension is the extension policy table.
func Extension() *ExtensionPolicy { return &T().Extension }

// checkExtension checks what the analysis relies on: every list ends with the condition always, every row has a
// policy and a reason, and no condition repeats within a list.
func (t *Tables) checkExtension() error {
	for _, mode := range []struct {
		name string
		m    *PolicyMode
	}{{"library", &t.Extension.Library}, {"app", &t.Extension.App}} {
		for _, kind := range mode.m.Kinds() {
			rows := kind[1].([]*PolicyRow)
			where := "tables: extension-policy.json: " + mode.name + "." + kind[0].(string)
			if len(rows) == 0 || rows[len(rows)-1].When != "always" {
				return fmt.Errorf("%s: the last row's condition must be always", where)
			}
			seen := map[string]bool{}
			for _, r := range rows {
				if seen[r.When] {
					return fmt.Errorf("%s: condition %s repeats", where, r.When)
				}
				seen[r.When] = true
				if r.Policy != "open" && r.Policy != "closed" && r.Policy != "escaped" {
					return fmt.Errorf("%s: %s: policy %q", where, r.When, r.Policy)
				}
				if r.Reason == "" {
					return fmt.Errorf("%s: %s needs a reason", where, r.When)
				}
			}
		}
	}
	return nil
}

// checkOracle checks what the oracle relies on in oracle.json's sampling and comparison rows.
func (t *Tables) checkOracle() error {
	o := &t.Oracle
	for _, shapes := range [][][]int{o.Arrays.Shapes, o.Arrays.ReferenceShapes} {
		for _, shape := range shapes {
			for _, i := range shape {
				if i < 0 {
					return fmt.Errorf("tables: oracle.json: an array shape has a negative index")
				}
			}
		}
	}
	seen := map[string]bool{}
	for _, r := range o.Results {
		if seen[r.Java] || len(r.Observers) == 0 {
			return fmt.Errorf("tables: oracle.json: result %s repeats or has no observers", r.Java)
		}
		seen[r.Java] = true
		for _, ob := range r.Observers {
			if ob.Method == "" || (t.types[ob.Returns] == nil || !t.types[ob.Returns].Primitive) &&
				ob.Returns != "java.lang.String" {
				return fmt.Errorf("tables: oracle.json: result %s: an observer must name a method returning a "+
					"primitive or java.lang.String", r.Java)
			}
		}
	}
	for _, r := range o.Interfaces {
		if seen[r.Java] || r.Arity < 1 {
			return fmt.Errorf("tables: oracle.json: interface %s repeats or has no arity", r.Java)
		}
		seen[r.Java] = true
		for _, sample := range r.Samples {
			if len(sample.When) != 0 && len(sample.When) != r.Arity || sample.Java == "" || sample.D == "" {
				return fmt.Errorf("tables: oracle.json: interface %s: a sample needs Java and D and a When of "+
					"its arity", r.Java)
			}
			for n := r.Arity + 1; n <= 9; n++ {
				if strings.Contains(sample.D, fmt.Sprintf("{%d}", n)) {
					return fmt.Errorf("tables: oracle.json: interface %s: {%d} is past its arity", r.Java, n)
				}
			}
		}
	}
	lib := &o.Library
	boxes := map[string]bool{}
	for _, b := range lib.Boxes {
		if boxes[b.Java] || b.Accessor == "" || b.Returns != "java.lang.String" && (t.types[b.Returns] == nil ||
			!t.types[b.Returns].Primitive) {
			return fmt.Errorf("tables: oracle.json: library box %s repeats, or its accessor doesn't return a primitive",
				b.Java)
		}
		boxes[b.Java] = true
	}
	noRun := map[string]bool{}
	for _, r := range lib.NoRun.Types {
		if r.Java == "" || noRun[r.Java] {
			return fmt.Errorf("tables: oracle.json: library noRun type %q repeats or is empty", r.Java)
		}
		noRun[r.Java] = true
	}
	forms := map[string]bool{}
	for _, r := range lib.NoOracleReasons {
		if r.Form == "" || forms[r.Form] || r.Reason == "" || r.Count < 0 {
			return fmt.Errorf("tables: oracle.json: library noOracleReasons %q repeats, or lacks a reason", r.Form)
		}
		forms[r.Form] = true
	}
	return nil
}

// ---- identifiers.json ----

// DName is R19: a Java identifier in D. `$` becomes `_`, and a word D reserves takes the reserved suffix.
func DName(name string) string {
	t := T()
	for _, r := range t.Identifiers.Replace {
		name = strings.ReplaceAll(name, r.Java, r.D)
	}
	if t.reserved[name] {
		return name + t.Identifiers.Reserved.Suffix
	}
	return name
}

// Reserved reports whether D reserves a word (R19).
func Reserved(word string) bool { return T().reserved[word] }

// GroupDigits writes a run of decimal digits in D-Scanner's groups (B2): unchanged below the minimum length.
func GroupDigits(digits string) string {
	g := T().Identifiers.DigitGrouping
	if len(digits) < g.MinDigits {
		return digits
	}
	var b strings.Builder
	for i, c := range digits {
		if i > 0 && (len(digits)-i)%g.Group == 0 {
			b.WriteString(g.Separator)
		}
		b.WriteRune(c)
	}
	return b.String()
}

// ---- annotations.json ----

// Ignored reports whether a declaration's annotation (by simple name) is accepted with no pragma.
func Ignored(simpleName string) bool {
	a := T().annotations[simpleName]
	return a != nil && a.Effect != "pragma"
}

// Inline is the D pragma an annotation becomes ("" when none).
func Inline(simpleName string) string {
	if a := T().annotations[simpleName]; a != nil && a.Effect == "pragma" {
		return a.Pragma
	}
	return ""
}

// LocalNoEffect reports whether an annotation of a local variable, as written, changes nothing at run time.
func LocalNoEffect(written string) bool {
	for _, a := range T().Annotations.Annotations {
		if !a.Local {
			continue
		}
		if written == a.Name {
			return true
		}
		for _, j := range a.Java {
			if written == j {
				return true
			}
		}
	}
	return false
}

// ---- type-map.json ----

// Type is the type-map row of a Java type (a primitive's keyword, or a qualified name), or nil.
func Type(java string) *TypeRow { return T().types[java] }

// Primitive is the type-map row of a Java primitive, or nil.
func Primitive(java string) *TypeRow {
	if r := T().types[java]; r != nil && r.Primitive {
		return r
	}
	return nil
}

// PrimD is the D spelling of a Java primitive (R14 for char), "" for any other name.
func PrimD(java string) string {
	if r := Primitive(java); r != nil {
		return r.D
	}
	return ""
}

// InScope reports whether a row applies in a Java package: it has no scope, or the package has one of its prefixes.
func (r *TypeRow) InScope(javaPackage string) bool {
	if len(r.Scope) == 0 {
		return true
	}
	for _, p := range r.Scope {
		if strings.HasPrefix(javaPackage, p) {
			return true
		}
	}
	return false
}

// Instantiate spells a row of arity N over the D spellings of its type arguments.
func (r *TypeRow) Instantiate(args []string) string {
	out := r.D
	for i := len(args); i >= 1; i-- {
		out = strings.ReplaceAll(out, fmt.Sprintf("$%d", i), args[i-1])
	}
	return out
}

// RawError is the refusal of a raw use of an arity row.
func (r *TypeRow) RawError(written string) string {
	return strings.ReplaceAll(r.Raw, "{written}", written)
}

// Druntime is D's own class that R8 spells a Java throwable as ("" when none).
func Druntime(java string) string {
	if r := T().types[java]; r != nil {
		return r.Druntime
	}
	return ""
}

// ThrowableRoot reports whether a Java class ends bean_types' superclass walk as a Throwable (R8).
func ThrowableRoot(java string) bool {
	r := T().types[java]
	return r != nil && r.ThrowableRoot
}

// DroppedBases are the marker interfaces a D port leaves out of every base list, in table order.
func DroppedBases() []string {
	var out []string
	for _, r := range T().TypeMap.Types {
		if r.Base == "drop" {
			out = append(out, r.Java)
		}
	}
	return out
}

// DroppedBase reports whether a Java interface is left out of D base lists.
func DroppedBase(java string) bool {
	r := T().types[java]
	return r != nil && r.Base == "drop"
}

// ValueKind reports whether a plan kind is a D value type: a @Nullable declaration of it is Nullable (R5).
func ValueKind(kind string) bool { return T().valueKinds[kind] }

// NullableValue spells the nullable form of a value-kind type and returns the rules it adds.
func NullableValue(d string) (string, []string) {
	v := T().TypeMap.ValueKinds
	return strings.ReplaceAll(v.Nullable, "$1", d), v.Rules
}

// RulebookImports are the rulebook types a module imports when its text names them, as (name, module), in order.
func RulebookImports() [][2]string { return T().TypeMap.Imports }

// AnyName names R23's Any as a reference type (the Object row's symbol).
func AnyName() string { return T().types["java.lang.Object"].Symbol }

// AnyImport is the (module, name) R23's Any imports from.
func AnyImport() (string, string) {
	imp := T().types["java.lang.Object"].Import
	return imp[1], imp[0]
}

// ---- areas.json ----

// AreaOf is (Java package prefix, DUB package) of the area a Java package belongs to: the longest listed prefix,
// else the default.
func AreaOf(javaPackage string) (string, string) {
	a := T().Areas
	best, pkg := "", ""
	for _, area := range a.Areas {
		if (javaPackage == area.Prefix || strings.HasPrefix(javaPackage, area.Prefix+".")) && len(area.Prefix) > len(best) {
			best, pkg = area.Prefix, area.Package
		}
	}
	if best != "" {
		return best, pkg
	}
	parts := strings.Split(javaPackage, ".")
	if len(parts) > a.Default.Components {
		parts = parts[:a.Default.Components]
	}
	return strings.Join(parts, "."), strings.ReplaceAll(a.Default.Package, "{last}", parts[len(parts)-1])
}

// HasArea reports whether a Java package prefix is a listed area.
func HasArea(prefix string) bool {
	for _, area := range T().Areas.Areas {
		if area.Prefix == prefix {
			return true
		}
	}
	return false
}

// LicenceSibling is the package whose LICENSE a new area copies.
func LicenceSibling() string { return T().Areas.LicenceSibling.Package }

// ---- helpers.json ----

// HelperOf is a helper by ID; an unknown ID is a programming error.
func HelperOf(id string) *Helper {
	h := T().Helpers.Helpers[id]
	if h == nil {
		panic("tables: helpers.json has no helper " + id)
	}
	return h
}

// DivisionHelper is the B20 helper ID for an integer operator on a Java type ("" when none).
func DivisionHelper(javaType, operator string) string {
	for id, h := range T().Helpers.Helpers {
		if h.Type == javaType && h.Operator == operator {
			return id
		}
	}
	return ""
}

// ---- java-object.json ----

// R11Head is the D head R11 gives a java.lang.Object method of the signature.
func R11Head(signature string) (string, bool) {
	h, ok := T().JavaObject.R11Heads[signature]
	return h, ok
}

// MixinMembers are the functions `mixin JavaObject;` adds to a class.
func MixinMembers() []string { return T().JavaObject.MixinMembers.Names }

// DruntimeClass reports whether a D class name is druntime's own (never generated, never imported).
func DruntimeClass(name string) bool { return T().sets["druntime"][name] }

// ObjectMember reports whether a name is one of Object's members, Java's or D's.
func ObjectMember(name string) bool { return T().sets["objectMembers"][name] }

// ObjectFinal reports whether a method name is one of java.lang.Object's final monitor methods.
func ObjectFinal(name string) bool { return T().sets["finalMethods"][name] }

// ArraySupertype reports whether every array type widens to a Java reference type.
func ArraySupertype(java string) bool { return T().sets["arraySupertypes"][java] }

// ---- oracle.json ----

// MaxCases bounds the inputs of one body.
func MaxCases() int { return T().Oracle.MaxCases }

// CallTimeoutMillis bounds one call on Temurin.
func CallTimeoutMillis() int { return T().Oracle.CallTimeoutMillis }

// VMLimit reports whether a Throwable comes from Temurin's own limits.
func VMLimit(java string) bool { return T().sets["vmLimits"][java] }

// FileStream reports whether a java.io class's constructor opens a file by name (the oracle's sandbox).
func FileStream(simple string) bool { return T().sets["fileStreams"][simple] }

// FileOperation reports whether a java.io.File method changes the file system (the oracle's sandbox).
func FileOperation(name string) bool { return T().sets["fileOperations"][name] }

// BlockingRows are the calls the oracle never runs on Temurin.
func BlockingRows() []*Blocking { return T().Oracle.Blocking }

// ArraySampling is how the oracle samples arrays.
func ArraySampling() OracleArrays { return T().Oracle.Arrays }

// ResultRows are oracle.json's "results" rows.
func ResultRows() []*OracleResult { return T().Oracle.Results }

// ResultRow is the oracle.json "results" row of a Java type, or nil.
func ResultRow(java string) *OracleResult {
	for _, r := range T().Oracle.Results {
		if r.Java == java {
			return r
		}
	}
	return nil
}

// InterfaceRow is the oracle.json "interfaces" row of a Java interface, or nil.
func InterfaceRow(java string) *OracleInterface {
	for _, r := range T().Oracle.Interfaces {
		if r.Java == java {
			return r
		}
	}
	return nil
}

// Fits reports whether a sample's When fits the Java type arguments.
func (s *OracleInterfaceSample) Fits(args []string) bool {
	if len(s.When) == 0 {
		return true
	}
	if len(s.When) != len(args) {
		return false
	}
	for i, w := range s.When {
		if w != "*" && w != args[i] {
			return false
		}
	}
	return true
}

// NativeVersion is the D version a sample of a Java type needs ("" for none).
func NativeVersion(java string) string {
	for _, r := range T().Oracle.Natives.Samples {
		if r.Java == java {
			return r.Version
		}
	}
	return ""
}

// R14Rules is how the oracle compares a String input holding a lone surrogate.
func R14Rules() OracleR14 { return T().Oracle.R14 }

// LibraryOracleRules is oracle.json's "library" row.
func LibraryOracleRules() OracleLibrary { return T().Oracle.Library }

// ReceiverRules is how the oracle makes an abstract class's object.
func ReceiverRules() OracleReceivers { return T().Oracle.Receivers }

// Matches reports whether a call (method name, receiver spelling, "" when unqualified, and argument count) is one of
// the row's.
func (b *Blocking) Matches(name, receiver string, args int) bool {
	if b.MaxArgs != nil && args > *b.MaxArgs {
		return false
	}
	found := false
	for _, m := range b.Methods {
		found = found || m == name
	}
	if !found {
		return false
	}
	for _, r := range b.Receivers {
		if r == receiver {
			return true
		}
	}
	return false
}

// ---- rules.json ----

// RuleOf is a rule by ID, or nil.
func RuleOf(id string) *Rule {
	for _, r := range T().Rules.Rules {
		if r.ID == id {
			return r
		}
	}
	return nil
}

// ValueSample is a declared object sample of a value type (oracle.json "library" valueSamples): Static names a field,
// or Call a static method called with Args (each a String or an int literal's text), on From (Type when empty).
type ValueSample struct {
	Type   string   `json:"type"`
	From   string   `json:"from,omitempty"`
	Static string   `json:"static,omitempty"`
	Call   string   `json:"call,omitempty"`
	Args   []string `json:"args,omitempty"`
	Reason string   `json:"reason"`
}
