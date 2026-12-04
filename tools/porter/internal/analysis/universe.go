// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package analysis

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/ir"
)

// The universe and hierarchy index (G1, graalvm-design.md section 3 and compiler-ir.md A1): dense IDs over every
// type, method and field the corpus declares or names, sorted by symbol so the IDs are the same on every run; each
// type's supertypes and subtypes; each method's overrides by Java's rules (JLS 8.4.8.1, generic supertypes' type
// arguments substituted); and the extension policy of every element (policy.go).

// TypeID, MethodID and FieldID are dense indexes into the universe's lists, in symbol order.
type (
	TypeID   int32
	MethodID int32
	FieldID  int32
)

const none = -1

// Type flags.
const (
	tFinal = 1 << iota
	tAbstract
	tInterface
	tEnum
	tRecord
	tAnnotation
	tSealed
	tLocal    // a local or anonymous class
	tLambda   // the class of a lambda or method reference
	tExternal // named by the corpus, declared outside it (the world)
	tArray
	tClass // an external type the corpus uses as a class (a superclass, a virtual call's owner, an allocation)
)

// Access levels, narrowest first.
const (
	accPrivate = iota
	accPackage
	accProtected
	accPublic
)

// Type is one type of the universe.
type Type struct {
	ID     TypeID
	Sym    string
	Node   *ir.Node // the declaration (corpus), or the Lambda or MethodRef node (tLambda); nil otherwise
	Unit   string   // the unit (top-level type) that declares it
	Pkg    string
	flags  int
	mods   []string
	Super  TypeID
	Ifaces []TypeID
	Elem   TypeID // an array's element type (none for a primitive element)
	Outer  TypeID
	Encl   MethodID // a local, anonymous or lambda class's enclosing method
	Subs   []TypeID // direct subtypes in the universe, in ID order
	byName map[string][]MethodID
	access int // effective (outer types included)

	supers        bitset // reflexive, transitive, known supertypes
	unknownSupers bool   // a supertype is declared outside the corpus: the rest of its supertypes is unknown
	unknownChain  bool   // its superclass chain reaches a class outside the corpus (or it is one)
	superSigs     []string
	tparams       []string // its own type parameters, in order
	bnds          bounds   // the type variables in scope (outer types, enclosing methods, its own)
	view          map[TypeID][]*sig

	Policy   string // open or closed (extension-policy.json "type")
	When     string // the condition that decided it
	ConeOpen bool   // some subtype in the universe is open (or it is): types outside the universe may be its subtypes
	ConeVia  TypeID // the open type that opens the cone

	instantiable bool // a class that is neither abstract nor an interface
}

func (t *Type) is(flag int) bool { return t.flags&flag != 0 }

// Method kinds.
const (
	mNormal = iota
	mCtor
	mClinit   // the class initializer: static field initializers, static blocks and enum constants (L5)
	mInstInit // instance field initializers and instance blocks, run by the constructors
	mLambda   // the functional method of a lambda or method reference class
	mExternal // declared outside the corpus
	mMandated // declared by javac with no body: enum values/valueOf, record members
)

// Method is one method or constructor of the universe.
type Method struct {
	ID         MethodID
	Sym        string
	Owner      TypeID
	Node       *ir.Node
	Name       string
	Params     string   // the erased parameter descriptor, "(...)"
	ParamDescs []string // one erased descriptor per parameter
	paramSigs  []string // the generic parameter signatures (descriptors for external methods)
	Ret        string   // the erased return descriptor
	kind       int
	mandated   bool // javac declared it with no body: a default or anonymous constructor, enum and record members
	static     bool
	abstract   bool
	private    bool
	final      bool
	native     bool
	varargs    bool
	access     int
	element    string
	bnds       bounds // the method's own type variables (beyond its owner's)

	Entry, EntryWhen     string // extension-policy.json "methodEntry"
	Targets, TargetsWhen string // "methodTargets"
	overrides            []MethodID
	overriders           int
	overriddenBy         []MethodID // the methods that override it, in ID order
}

// Field is one field of the universe.
type Field struct {
	ID       FieldID
	Sym      string
	Owner    TypeID
	Node     *ir.Node
	Desc     string // erased
	static   bool
	final    bool
	access   int
	external bool
	element  string

	Writes, WritesWhen string // extension-policy.json "fieldWrites"
}

// Universe is the hierarchy index over a corpus.
type Universe struct {
	Mode    string
	Corpus  *ir.Corpus
	Types   []*Type
	Methods []*Method
	Fields  []*Field

	typeBySym   map[string]TypeID
	methodBySym map[string]MethodID
	fieldBySym  map[string]FieldID
	typeOfNode  map[*ir.Node]TypeID   // Type, Lambda and MethodRef nodes
	methodOf    map[*ir.Node]MethodID // Method nodes
	clinit      map[TypeID]MethodID
	instInit    map[TypeID]MethodID
	world       map[string]*ir.Symbol
	plans       map[string]plan
	bindings    map[string]bool // element IDs with a usable engine binding
	internal    []string

	object, str, class, throwable TypeID

	paramsMemo map[[2]int32]string
	dispMemo   map[[2]int32]dispatchResult
}

type plan struct {
	Kind       string `json:"kind"`
	Extensible *bool  `json:"extensible"`
}

// typeSeed is what the first walk learns of a type before IDs exist.
type typeSeed struct {
	node   *ir.Node
	unit   string
	pkg    string
	outer  string
	encl   string // enclosing method symbol
	flags  int
	mods   []string
	supers []string // generic signatures: super first (if any), then interfaces
	bnds   bounds
	lambda *ir.Node
}

type methodSeed struct {
	sym   string
	owner string
	node  *ir.Node
	kind  int
	bnds  bounds
}

// BuildUniverse indexes a stage-J corpus (after world). api is the api/ directory (port plans and engine bindings;
// "" for none); mode is library or app.
func BuildUniverse(c *ir.Corpus, api, mode string) (*Universe, error) {
	if mode != "library" && mode != "app" {
		return nil, fmt.Errorf("analysis: mode %q (library or app)", mode)
	}
	u := &Universe{Mode: mode, Corpus: c, typeBySym: map[string]TypeID{}, methodBySym: map[string]MethodID{},
		fieldBySym: map[string]FieldID{}, typeOfNode: map[*ir.Node]TypeID{}, methodOf: map[*ir.Node]MethodID{},
		clinit: map[TypeID]MethodID{}, instInit: map[TypeID]MethodID{}, world: map[string]*ir.Symbol{},
		paramsMemo: map[[2]int32]string{}, dispMemo: map[[2]int32]dispatchResult{}}
	for _, s := range c.World.Symbols {
		u.world[s.Sym] = s
	}
	if err := u.readAPI(api); err != nil {
		return nil, err
	}
	pol, err := loadPolicy(mode)
	if err != nil {
		return nil, err
	}
	u.internal = pol.internal

	w := &walker{u: u, types: map[string]*typeSeed{}, refs: map[string]bool{}, asIface: map[string]bool{},
		asClass: map[string]bool{}}
	for _, unit := range c.Units {
		w.unit = unit
		for _, d := range unit.Decls {
			if d.K == "Type" {
				w.typeDecl(d, "", "", nil)
			}
		}
	}
	for _, s := range c.World.Symbols {
		switch s.Kind {
		case "type":
			w.refs[s.Sym] = true
		case "method":
			owner, _, params, ret := splitMethod(s.Sym)
			for _, p := range descParams(params) {
				w.ref(p)
			}
			w.ref(ret)
			for _, m := range s.Mods {
				if m == "interface" {
					w.use("T:"+owner, true) // a method of an interface (javac's owner flag)
				}
			}
		case "field":
			_, _, desc := splitField(s.Sym)
			w.ref(desc)
		}
	}
	for _, d := range []string{"Ljava/lang/Object;", "Ljava/lang/String;", "Ljava/lang/Class;", "Ljava/lang/Throwable;",
		"Ljava/lang/Cloneable;", "Ljava/io/Serializable;"} {
		w.ref(d)
	}
	u.buildTypes(w)
	u.buildMembers(w)
	u.buildHierarchy()
	if err := u.applyPolicy(pol); err != nil {
		return nil, err
	}
	return u, nil
}

func (u *Universe) readAPI(api string) error {
	u.plans, u.bindings = map[string]plan{}, map[string]bool{}
	if api == "" {
		return nil
	}
	dir := filepath.Join(api, "port-plan")
	entries, err := os.ReadDir(dir)
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	for _, e := range entries { // file-name order: the first plan listing a type wins, as the world pass's manifests
		if e.IsDir() || !strings.HasSuffix(e.Name(), ".json") {
			continue
		}
		data, err := os.ReadFile(filepath.Join(dir, e.Name()))
		if err != nil {
			return err
		}
		if e.Name() == "engine-bindings.json" {
			var b struct {
				Bindings map[string]struct {
					Status string `json:"status"`
				} `json:"bindings"`
			}
			if err := json.Unmarshal(data, &b); err != nil {
				return fmt.Errorf("analysis: %s: %w", e.Name(), err)
			}
			for k, row := range b.Bindings {
				if row.Status != "doc" {
					u.bindings[k] = true
				}
			}
			continue
		}
		var p struct {
			Types map[string]plan `json:"types"`
		}
		if err := json.Unmarshal(data, &p); err != nil {
			return fmt.Errorf("analysis: %s: %w", e.Name(), err)
		}
		for name, row := range p.Types {
			if _, ok := u.plans[name]; !ok {
				u.plans[name] = row
			}
		}
	}
	return nil
}

// walker is the first walk: every type the corpus declares (with nested, local, anonymous and lambda classes), and
// every type symbol it names.
type walker struct {
	u       *Universe
	unit    *ir.Unit
	types   map[string]*typeSeed
	order   []string // corpus type symbols, in walk order
	methods []methodSeed
	refs    map[string]bool // type symbols named (class and array descriptors, erased)
	// how the corpus uses a type it may not declare: as an interface (implemented, an interface call's owner, a
	// functional interface) or as a class (extended, a virtual call's owner, allocated)
	asIface, asClass map[string]bool
}

func (w *walker) use(sym string, iface bool) {
	if iface {
		w.asIface[sym] = true
	} else {
		w.asClass[sym] = true
	}
}

// ref records an erased descriptor's type symbols (an array's element types too).
func (w *walker) ref(desc string) {
	for isRef(desc) {
		w.refs[descSym(desc)] = true
		if desc[0] != '[' {
			return
		}
		desc = desc[1:]
	}
}

func typeParamBounds(ps []*ir.Node) (map[string]string, []string) {
	if len(ps) == 0 {
		return nil, nil
	}
	m, names := map[string]string{}, []string{}
	for _, p := range ps {
		b := ""
		if len(p.Bounds) > 0 {
			b = p.Bounds[0]
		}
		m[p.Name] = b
		names = append(names, p.Name)
	}
	return m, names
}

func withBounds(b bounds, m map[string]string) bounds {
	if m == nil {
		return b
	}
	out := append(bounds(nil), b...)
	return append(out, m)
}

func (w *walker) typeDecl(t *ir.Node, outer, encl string, b bounds) {
	own, _ := typeParamBounds(t.TypeParams)
	b = withBounds(b, own)
	s := &typeSeed{node: t, unit: w.unit.Name, pkg: w.unit.Package, outer: outer, encl: encl, mods: t.Mods, bnds: b}
	switch t.JavaKind {
	case "interface":
		s.flags |= tInterface | tAbstract
	case "annotation":
		s.flags |= tInterface | tAbstract | tAnnotation
	case "enum":
		s.flags |= tEnum
	case "record":
		s.flags |= tRecord | tFinal
	}
	for _, m := range t.Mods {
		switch m {
		case "final":
			s.flags |= tFinal
		case "abstract":
			s.flags |= tAbstract
		case "sealed":
			s.flags |= tSealed
		}
	}
	if t.Nesting == "local" || t.Nesting == "anonymous" {
		s.flags |= tLocal
	}
	if t.Super != "" {
		s.supers = append(s.supers, t.Super)
	}
	s.supers = append(s.supers, t.Interfaces...)
	for i, sup := range s.supers {
		e := eraseSig(sup, b)
		w.ref(e)
		w.use(descSym(e), i > 0 || t.Super == "")
	}
	if _, dup := w.types[t.Sym]; !dup {
		w.order = append(w.order, t.Sym)
	}
	w.types[t.Sym] = s
	w.methods = append(w.methods, methodSeed{sym: "M:" + strings.TrimPrefix(t.Sym, "T:") + ".<clinit>()V",
		owner: t.Sym, kind: mClinit, bnds: b},
		methodSeed{sym: "M:" + strings.TrimPrefix(t.Sym, "T:") + ".<instinit>()V", owner: t.Sym, kind: mInstInit, bnds: b})
	for _, m := range t.Members {
		switch m.K {
		case "Type":
			w.typeDecl(m, t.Sym, encl, b)
		case "Method":
			mb, _ := typeParamBounds(m.TypeParams)
			mbnds := withBounds(b, mb)
			kind := mNormal
			if m.Role == "ctor" {
				kind = mCtor
			} else if m.Origin == "mandated" {
				kind = mMandated
			}
			w.methods = append(w.methods, methodSeed{sym: m.Sym, owner: t.Sym, node: m, kind: kind, bnds: mbnds})
			for _, p := range m.Params {
				w.ref(eraseSig(p.Type, mbnds))
			}
			w.ref(eraseSig(m.Returns, mbnds))
			w.code(m.Body, t.Sym, m.Sym, mbnds)
		case "Field":
			w.ref(eraseSig(m.Type, b))
			w.code(m.Init, t.Sym, initSym(t.Sym, isStaticMember(t, m)), b)
		case "EnumConstant":
			w.code(m.Init, t.Sym, initSym(t.Sym, true), b)
		case "Init":
			w.code(m.Body, t.Sym, initSym(t.Sym, m.Static), b)
		}
	}
}

// initSym is the symbol of a type's class initializer (static) or instance initializer.
func initSym(typeSym string, static bool) string {
	if static {
		return "M:" + strings.TrimPrefix(typeSym, "T:") + ".<clinit>()V"
	}
	return "M:" + strings.TrimPrefix(typeSym, "T:") + ".<instinit>()V"
}

// isStaticMember reports whether a field is static: declared so, or an interface's (JLS 9.3).
func isStaticMember(t, m *ir.Node) bool {
	if t.JavaKind == "interface" || t.JavaKind == "annotation" {
		return true
	}
	for _, mod := range m.Mods {
		if mod == "static" {
			return true
		}
	}
	return false
}

// code walks a body or an initializer: the types its expressions name, and the classes it declares.
func (w *walker) code(n *ir.Node, owner, method string, b bounds) {
	if n == nil {
		return
	}
	ir.Visit(n, func(x *ir.Node) bool {
		switch x.K {
		case "LocalClass":
			if x.Decl != nil {
				w.typeDecl(x.Decl, owner, method, b)
			}
			return false
		case "New":
			if x.T != "" {
				w.ref(eraseSig(x.T, b))
				if x.Decl == nil {
					w.use(descSym(eraseSig(x.T, b)), false)
				}
			}
			for _, a := range x.Args {
				w.code(a, owner, method, b)
			}
			w.code(x.Outer, owner, method, b)
			if x.Decl != nil {
				w.typeDecl(x.Decl, owner, method, b)
			}
			return false
		case "Call":
			switch x.Dispatch {
			case "interface":
				w.use("T:"+methodOwner(x.Sym), true)
			case "virtual":
				w.use("T:"+methodOwner(x.Sym), false)
			}
		case "Lambda", "MethodRef":
			w.use(descSym(eraseSig(x.Iface, b)), true)
			sym := lambdaSym(owner, x)
			if _, dup := w.types[sym]; !dup {
				w.order = append(w.order, sym)
			}
			w.types[sym] = &typeSeed{lambda: x, unit: w.unit.Name, pkg: w.unit.Package, outer: owner, encl: method,
				flags: tLambda | tLocal | tFinal, supers: []string{"Ljava/lang/Object;", x.Iface}, bnds: b}
			w.ref(eraseSig(x.Iface, b))
			_, name, params, ret := splitMethod(x.Method)
			w.methods = append(w.methods, methodSeed{sym: "M:" + strings.TrimPrefix(sym, "T:") + "." + name + params + ret,
				owner: sym, node: x, kind: mLambda, bnds: b})
			for _, p := range descParams(params) {
				w.ref(p)
			}
			w.ref(ret)
		}
		if x.T != "" {
			w.ref(eraseSig(x.T, b))
		}
		if x.Type != "" && x.K != "Annotation" {
			w.ref(eraseSig(x.Type, b))
		}
		return true
	})
}

// lambdaSym is the analysis's symbol of a lambda's or method reference's class: its enclosing class's binary name
// and its source offset (unique in the unit).
func lambdaSym(owner string, n *ir.Node) string {
	at := "implicit"
	if len(n.P) == 2 {
		at = strconv.Itoa(n.P[0])
	}
	return owner + "$$Lambda@" + at
}

func accessOf(mods []string) int {
	for _, m := range mods {
		switch m {
		case "public":
			return accPublic
		case "protected":
			return accProtected
		case "private":
			return accPrivate
		}
	}
	return accPackage
}

func (u *Universe) buildTypes(w *walker) {
	syms := map[string]bool{}
	for s := range w.refs {
		syms[s] = true
	}
	for _, s := range w.order {
		syms[s] = true
	}
	list := make([]string, 0, len(syms))
	for s := range syms {
		list = append(list, s)
	}
	sort.Strings(list)
	for i, s := range list {
		t := &Type{ID: TypeID(i), Sym: s, Super: none, Elem: none, Outer: none, Encl: none, ConeVia: none,
			access: accPublic}
		u.Types = append(u.Types, t)
		u.typeBySym[s] = t.ID
	}
	u.object, u.str = u.typeBySym["T:java.lang.Object"], u.typeBySym["T:java.lang.String"]
	u.class, u.throwable = u.typeBySym["T:java.lang.Class"], u.typeBySym["T:java.lang.Throwable"]
	for _, t := range u.Types {
		seed := w.types[t.Sym]
		switch {
		case strings.HasSuffix(t.Sym, "[]"):
			t.flags |= tArray | tFinal
			elem := strings.TrimSuffix(t.Sym, "[]")
			if id, ok := u.typeBySym[elem]; ok {
				t.Elem = id
			}
			t.Super = u.object
		case seed == nil:
			t.flags |= tExternal
			if s := u.world[t.Sym]; s != nil {
				t.mods = s.Mods
				for _, m := range s.Mods {
					if m == "final" {
						t.flags |= tFinal
					}
				}
			}
			bin := strings.TrimPrefix(t.Sym, "T:")
			if i := strings.LastIndexByte(bin, '.'); i >= 0 {
				t.Pkg = bin[:i]
			}
			switch {
			case w.asIface[t.Sym] && !w.asClass[t.Sym]:
				t.flags |= tInterface | tAbstract
			case w.asClass[t.Sym] && !w.asIface[t.Sym]:
				t.flags |= tClass
			}
			if t.ID != u.object {
				t.Super = u.object
			}
		default:
			t.Node, t.Unit, t.Pkg, t.flags, t.mods, t.bnds = seed.node, seed.unit, seed.pkg, seed.flags, seed.mods, seed.bnds
			t.superSigs = seed.supers
			if seed.lambda != nil {
				t.Node = seed.lambda
				u.typeOfNode[seed.lambda] = t.ID
			} else {
				u.typeOfNode[seed.node] = t.ID
				_, t.tparams = typeParamBounds(seed.node.TypeParams)
			}
			if id, ok := u.typeBySym[seed.outer]; ok && seed.outer != "" {
				t.Outer = id
			}
			for i, s := range seed.supers {
				id, ok := u.typeBySym[descSym(eraseSig(s, seed.bnds))]
				if !ok || id == t.ID {
					continue
				}
				if i == 0 && (seed.node == nil || seed.node.Super != "") && !u.Types[id].is(tInterface) {
					t.Super = id
				} else {
					t.Ifaces = append(t.Ifaces, id)
				}
			}
			if t.Super == none && t.ID != u.object {
				t.Super = u.object
			}
			t.instantiable = !t.is(tAbstract) && !t.is(tInterface)
		}
	}
	// effective access: a type's own, narrowed by its outer types'; a local, anonymous or lambda class is private
	for _, t := range u.Types {
		t.access = u.effectiveAccess(t, 0)
	}
}

func (u *Universe) effectiveAccess(t *Type, depth int) int {
	switch {
	case t.is(tArray):
		if t.Elem != none {
			return u.effectiveAccess(u.Types[t.Elem], depth+1)
		}
		return accPublic
	case t.is(tLocal):
		return accPrivate
	case t.is(tExternal):
		return accPublic // the world records no access: a type the corpus names from another package is public
	}
	a := accessOf(t.mods)
	if t.Outer != none && t.Outer != t.ID && depth < 32 {
		if o := u.effectiveAccess(u.Types[t.Outer], depth+1); o < a {
			a = o
		}
	}
	return a
}

// internalPkg reports whether a package is a JDK-internal one (extension-policy.json internalPackages).
func (u *Universe) internalPkg(pkg string) bool {
	for _, p := range u.internal {
		if strings.HasPrefix(pkg+".", p) {
			return true
		}
	}
	return false
}

// accessible reports whether code outside the library can name the type.
func (u *Universe) accessible(t *Type) bool {
	if t.is(tArray) {
		return t.Elem == none || u.accessible(u.Types[t.Elem])
	}
	return t.access >= accProtected && !t.is(tLocal) && !u.internalPkg(t.Pkg)
}

func (u *Universe) buildMembers(w *walker) {
	type mrec struct {
		seed methodSeed
		ext  *ir.Symbol
	}
	all := map[string]mrec{}
	for _, m := range w.methods {
		if _, dup := all[m.sym]; !dup {
			all[m.sym] = mrec{seed: m}
		}
	}
	for _, s := range u.Corpus.World.Symbols {
		if s.Kind == "method" {
			if _, dup := all[s.Sym]; !dup {
				all[s.Sym] = mrec{ext: s}
			}
		}
	}
	syms := make([]string, 0, len(all))
	for s := range all {
		syms = append(syms, s)
	}
	sort.Strings(syms)
	for i, s := range syms {
		r := all[s]
		owner, name, params, ret := splitMethod(s)
		m := &Method{ID: MethodID(i), Sym: s, Name: name, Params: params, ParamDescs: descParams(params), Ret: ret,
			Owner: none, access: accPublic}
		if r.ext != nil {
			m.kind, m.element = mExternal, r.ext.Element
			m.Owner = u.typeID("T:" + owner)
			for _, mod := range r.ext.Mods {
				switch mod {
				case "static":
					m.static = true
				case "abstract":
					m.abstract = true
				}
			}
			if name == "<init>" {
				m.kind = mCtor
				m.Node = nil
			}
			m.paramSigs = m.ParamDescs
			// the world records static, final, interface and varargs, never the access: a member the corpus can
			// name from outside its package is public or protected, and treated as public
		} else {
			seed := r.seed
			m.kind, m.Node, m.bnds = seed.kind, seed.node, seed.bnds
			m.Owner = u.typeID(seed.owner)
			switch seed.kind {
			case mClinit:
				m.static, m.private, m.access = true, true, accPrivate
			case mInstInit:
				m.private, m.access = true, accPrivate
			case mLambda:
				m.access = accPublic
				m.paramSigs = m.ParamDescs
			default:
				n := seed.node
				m.element = n.Element
				m.mandated = n.Origin == "mandated"
				m.varargs = n.Varargs
				m.access = accessOf(n.Mods)
				if u.Types[m.Owner].is(tInterface) && m.access == accPackage {
					m.access = accPublic // an interface's members are implicitly public (JLS 9.4)
				}
				for _, mod := range n.Mods {
					switch mod {
					case "static":
						m.static = true
					case "abstract":
						m.abstract = true
					case "private":
						m.private = true
					case "final":
						m.final = true
					case "native":
						m.native = true
					}
				}
				for _, p := range n.Params {
					m.paramSigs = append(m.paramSigs, p.Type)
				}
				if u.Types[m.Owner].is(tInterface) && !m.static && n.Body == nil && seed.kind == mNormal {
					m.abstract = true
				}
			}
		}
		u.Methods = append(u.Methods, m)
		u.methodBySym[s] = m.ID
		if m.Node != nil && m.kind != mLambda {
			u.methodOf[m.Node] = m.ID
		}
		if m.Owner != none {
			t := u.Types[m.Owner]
			if t.byName == nil {
				t.byName = map[string][]MethodID{}
			}
			t.byName[name] = append(t.byName[name], m.ID)
			switch m.kind {
			case mClinit:
				u.clinit[m.Owner] = m.ID
			case mInstInit:
				u.instInit[m.Owner] = m.ID
			}
		}
	}
	for _, t := range u.Types {
		if t.Node != nil && !t.is(tLambda) {
			if seed := w.types[t.Sym]; seed != nil && seed.encl != "" {
				if id, ok := u.methodBySym[seed.encl]; ok {
					t.Encl = id
				}
			}
		}
		if t.is(tLambda) {
			if seed := w.types[t.Sym]; seed != nil {
				if id, ok := u.methodBySym[seed.encl]; ok {
					t.Encl = id
				}
			}
		}
	}

	// fields: the corpus's declarations, then the world's
	type frec struct {
		node  *ir.Node
		owner string
		ext   *ir.Symbol
	}
	fields := map[string]frec{}
	for _, sym := range w.order {
		if s := w.types[sym]; s != nil && s.node != nil {
			for _, m := range s.node.Members {
				if (m.K == "Field" || m.K == "EnumConstant") && m.Sym != "" {
					fields[m.Sym] = frec{node: m, owner: sym}
				}
			}
		}
	}
	for _, s := range u.Corpus.World.Symbols {
		if s.Kind == "field" {
			if _, dup := fields[s.Sym]; !dup {
				fields[s.Sym] = frec{ext: s}
			}
		}
	}
	fsyms := make([]string, 0, len(fields))
	for s := range fields {
		fsyms = append(fsyms, s)
	}
	sort.Strings(fsyms)
	for i, s := range fsyms {
		r := fields[s]
		owner, _, desc := splitField(s)
		f := &Field{ID: FieldID(i), Sym: s, Desc: desc, access: accPublic}
		if r.ext != nil {
			f.external, f.element, f.Owner = true, r.ext.Element, u.typeID("T:"+owner)
			for _, m := range r.ext.Mods {
				switch m {
				case "static":
					f.static = true
				case "final":
					f.final = true
				}
			}

		} else {
			f.Node, f.element, f.Owner = r.node, r.node.Element, u.typeID(r.owner)
			f.access = accessOf(r.node.Mods)
			if r.node.K == "EnumConstant" {
				f.static, f.final, f.access = true, true, accPublic
			}
			for _, m := range r.node.Mods {
				switch m {
				case "static":
					f.static = true
				case "final":
					f.final = true
				}
			}
			if f.Owner != none && u.Types[f.Owner].is(tInterface) {
				f.static, f.final, f.access = true, true, accPublic // JLS 9.3
			}
		}
		u.Fields = append(u.Fields, f)
		u.fieldBySym[s] = f.ID
	}
}

// typeID is a type symbol's ID, or none.
func (u *Universe) typeID(sym string) TypeID {
	if id, ok := u.typeBySym[sym]; ok {
		return id
	}
	return none
}

// descType is an erased descriptor's type ID, or none (primitives, unknown).
func (u *Universe) descType(desc string) TypeID {
	if !isRef(desc) {
		return none
	}
	return u.typeID(descSym(desc))
}

func (u *Universe) buildHierarchy() {
	// supertypes, reflexive and transitive
	done := make([]bool, len(u.Types))
	var visit func(t *Type, depth int)
	visit = func(t *Type, depth int) {
		if done[t.ID] {
			return
		}
		done[t.ID] = true
		t.supers = newBitset(len(u.Types))
		t.supers.set(int(t.ID))
		if t.ID != u.object && u.object != none {
			t.supers.set(int(u.object))
		}
		if t.is(tArray) {
			for _, name := range []string{"T:java.lang.Cloneable", "T:java.io.Serializable"} {
				if id := u.typeID(name); id != none {
					t.supers.set(int(id))
				}
			}
			if t.Elem != none {
				e := u.Types[t.Elem]
				visit(e, depth+1)
				t.unknownSupers = e.unknownSupers
				e.supers.each(func(s int) {
					if id := u.typeID(u.Types[s].Sym + "[]"); id != none {
						t.supers.set(int(id))
					}
				})
			}
			return
		}
		if t.is(tExternal) {
			t.unknownSupers = t.ID != u.object
			t.unknownChain = t.unknownSupers
			return
		}
		for i, s := range append([]TypeID{t.Super}, t.Ifaces...) {
			if s == none || s == t.ID || depth > 64 {
				continue
			}
			st := u.Types[s]
			visit(st, depth+1)
			t.supers.or(st.supers)
			t.unknownSupers = t.unknownSupers || st.unknownSupers
			if i == 0 {
				t.unknownChain = st.unknownChain
			}
		}
	}
	for _, t := range u.Types {
		visit(t, 0)
	}
	for _, t := range u.Types {
		for _, s := range append([]TypeID{t.Super}, t.Ifaces...) {
			if s != none && s != t.ID && !t.is(tArray) {
				u.Types[s].Subs = append(u.Types[s].Subs, t.ID)
			}
		}
	}
	for _, t := range u.Types {
		sort.Slice(t.Subs, func(i, j int) bool { return t.Subs[i] < t.Subs[j] })
	}
	// generic views: each supertype's type arguments in the type's own terms
	for _, t := range u.Types {
		u.viewOf(t, 0)
	}
	// overrides (JLS 8.4.8.1): an instance method overrides each supertype's accessible method with the same name
	// and the same parameter types once the supertype's type arguments are substituted
	for _, m := range u.Methods {
		if m.Owner == none || !u.overridable(m) || u.Types[m.Owner].is(tExternal) {
			continue
		}
		t := u.Types[m.Owner]
		t.supers.each(func(s int) {
			if TypeID(s) == t.ID {
				return
			}
			for _, cand := range u.Types[s].byName[m.Name] {
				o := u.Methods[cand]
				if !u.overridable(o) || len(o.ParamDescs) != len(m.ParamDescs) {
					continue
				}
				if o.access == accPackage && u.Types[o.Owner].Pkg != t.Pkg {
					continue
				}
				if u.paramsUnder(t.ID, m.ID) == u.paramsUnder(t.ID, o.ID) {
					m.overrides = append(m.overrides, o.ID)
					o.overriders++
					o.overriddenBy = append(o.overriddenBy, m.ID)
				}
			}
		})
		sort.Slice(m.overrides, func(i, j int) bool { return m.overrides[i] < m.overrides[j] })
	}
}

// overridable reports whether a method takes part in overriding: an instance method that is not a constructor,
// an initializer or private.
func (u *Universe) overridable(m *Method) bool {
	return !m.static && !m.private && m.kind != mCtor && m.kind != mClinit && m.kind != mInstInit
}

// viewOf computes t's view of its generic supertypes: for each, its type arguments as t names them.
func (u *Universe) viewOf(t *Type, depth int) map[TypeID][]*sig {
	if t.view != nil || depth > 64 {
		return t.view
	}
	t.view = map[TypeID][]*sig{}
	for _, s := range t.superSigs {
		p := parseSig(s)
		if p.kind != 'L' {
			continue
		}
		sid := u.typeID("T:" + strings.ReplaceAll(p.name, "/", "."))
		if sid == none || sid == t.ID {
			continue
		}
		st := u.Types[sid]
		if len(p.args) > 0 {
			t.view[sid] = p.args
		}
		// the supertype's own view, substituted into t's terms
		vars := map[string]*sig{}
		if args := t.view[sid]; len(args) == len(st.tparams) {
			for i, name := range st.tparams {
				vars[name] = args[i]
			}
		}
		for anc, args := range u.viewOf(st, depth+1) {
			if _, ok := t.view[anc]; ok {
				continue
			}
			out := make([]*sig, len(args))
			for i, a := range args {
				if len(vars) > 0 {
					out[i] = a.subst(vars)
				} else {
					out[i] = a
				}
			}
			t.view[anc] = out
		}
	}
	return t.view
}

// paramsUnder is m's erased parameter descriptor as a member of t: the type arguments t gives m's owner are
// substituted into m's generic parameter types before erasure.
func (u *Universe) paramsUnder(t TypeID, mid MethodID) string {
	key := [2]int32{int32(t), int32(mid)}
	if s, ok := u.paramsMemo[key]; ok {
		return s
	}
	m := u.Methods[mid]
	out := m.Params
	tt := u.Types[t]
	if m.Owner != none && m.kind != mExternal && len(m.paramSigs) == len(m.ParamDescs) {
		owner := u.Types[m.Owner]
		vars := map[string]*sig{}
		if m.Owner != t {
			if args := tt.view[m.Owner]; len(args) == len(owner.tparams) {
				for i, name := range owner.tparams {
					vars[name] = args[i]
				}
			}
		}
		b := tt.bnds
		if m.Owner == t {
			b = m.bnds
		} else if len(m.bnds) > len(owner.bnds) {
			b = append(append(bounds(nil), tt.bnds...), m.bnds[len(owner.bnds):]...)
		}
		var sb strings.Builder
		sb.WriteByte('(')
		for _, p := range m.paramSigs {
			sb.WriteString(parseSig(p).subst(vars).erase(b))
		}
		sb.WriteByte(')')
		out = sb.String()
	}
	u.paramsMemo[key] = out
	return out
}

// assignable is the subtype test over erased types: yes, no, or unknown. It is unknown only when a supertype of t
// is declared outside the corpus (hiding the rest of t's supertypes) and d could be one of them: d's cone is open or
// d is outside the corpus too (a closed cone has every subtype in the corpus), and, for a class d, t's superclass
// chain leaves the corpus (an interface never extends a class).
func (u *Universe) assignable(t, d TypeID) int8 {
	if t == d || d == u.object {
		return 1
	}
	tt := u.Types[t]
	if tt.supers.has(int(d)) {
		return 1
	}
	if !tt.unknownSupers {
		return -1
	}
	dt := u.Types[d]
	if tt.is(tArray) {
		if !dt.is(tArray) || tt.Elem == none || dt.Elem == none {
			return -1 // an array's supertypes beyond its element's are Object, Cloneable and Serializable
		}
		return u.assignable(tt.Elem, dt.Elem)
	}
	if !dt.ConeOpen && !dt.is(tExternal) {
		return -1
	}
	if !tt.unknownChain && (!dt.is(tExternal) && !dt.is(tInterface) || dt.is(tClass)) {
		return -1 // a class: t's superclass chain is known
	}
	return 0
}

// methodOwner is the binary name of a method symbol's owner.
func methodOwner(sym string) string {
	owner, _, _, _ := splitMethod(sym)
	return owner
}

type dispatchResult struct {
	m       MethodID
	unknown bool // the receiver's class is (or extends) a class outside the corpus: the implementation is unknown
}

// dispatch resolves a virtual call of target on a receiver of exact class t (JLS 15.12.4.4): the most specific
// declaration in t's superclass chain that overrides (or is) target, else the most specific default method.
func (u *Universe) dispatch(t TypeID, target MethodID) dispatchResult {
	key := [2]int32{int32(t), int32(target)}
	if r, ok := u.dispMemo[key]; ok {
		return r
	}
	r := u.resolve(t, target)
	u.dispMemo[key] = r
	return r
}

func (u *Universe) resolve(t TypeID, target MethodID) dispatchResult {
	tm := u.Methods[target]
	if tm.static || tm.private || tm.kind == mCtor {
		return dispatchResult{m: target}
	}
	tt := u.Types[t]
	if tt.is(tArray) {
		// an array's methods are Object's (clone is Array.clone, handled by the caller)
		t = u.object
		tt = u.Types[t]
	}
	want := ""
	matches := func(d *Method) bool {
		if d.ID == target {
			return true
		}
		if d.static || d.kind == mCtor || d.kind == mClinit || d.kind == mInstInit || len(d.ParamDescs) != len(tm.ParamDescs) {
			return false
		}
		if tm.access == accPackage && tm.Owner != none && d.Owner != none &&
			u.Types[tm.Owner].Pkg != u.Types[d.Owner].Pkg {
			return false
		}
		if d.kind == mLambda {
			return true // the functional method: one abstract method per functional interface (JLS 9.8)
		}
		if want == "" {
			want = u.paramsUnder(t, target)
		}
		return u.paramsUnder(t, d.ID) == want
	}
	for x := t; x != none; {
		xt := u.Types[x]
		if xt.is(tExternal) && x != u.object {
			return dispatchResult{m: target, unknown: true}
		}
		for _, d := range xt.byName[tm.Name] {
			dm := u.Methods[d]
			if dm.private && dm.ID != target {
				continue
			}
			if matches(dm) {
				if dm.abstract {
					return dispatchResult{m: none}
				}
				return dispatchResult{m: d}
			}
		}
		if x == xt.Super {
			break
		}
		x = xt.Super
	}
	// default methods (JLS 8.4.8): the maximally specific concrete interface method
	var cands []MethodID
	tt.supers.each(func(s int) {
		st := u.Types[s]
		if !st.is(tInterface) {
			return
		}
		for _, d := range st.byName[tm.Name] {
			dm := u.Methods[d]
			if !dm.abstract && !dm.static && dm.kind != mExternal && matches(dm) {
				cands = append(cands, d)
			}
		}
	})
	if len(cands) == 0 {
		if tt.unknownSupers {
			return dispatchResult{m: target, unknown: true}
		}
		return dispatchResult{m: none}
	}
	best := cands[0]
	for _, c := range cands[1:] {
		if u.assignable(u.Methods[c].Owner, u.Methods[best].Owner) == 1 {
			best = c
		}
	}
	return dispatchResult{m: best}
}
