// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package analysis

import (
	"math"
	"sort"
)

// The points-to fixed point (graalvm-design.md section 5.1, steps 2-4): a type-based, context-insensitive inclusion
// analysis with saturation, over the templates of the reachable methods.
//
// A flow's state is a set of at most K exact types and a null bit, or saturated (every instantiated subtype of its
// declared type), or open (also types outside the universe). The lattice is sets ⊑ saturated ⊑ open; each transfer
// is monotone over a finite lattice, so the worklist reaches the unique least fixed point in any order. A saturated
// flow's uses read the "all instantiated subtypes" flow of its declared type instead; a saturated receiver sends
// its call to the one saturated invoke of its target method. An open value of a type whose cone is closed (no
// subtype outside the universe) is the saturated value of that type: open never yields a finite type set.

const (
	modeSet = iota
	modeSat
	modeOpen
)

type flow struct {
	declared TypeID
	nonNull  bool
	allInst  bool // an "all instantiated subtypes" flow: never saturates
	mode     uint8
	null     bool
	queued   bool
	types    []TypeID // sorted (ID order is symbol order)
	pending  []TypeID
	uses     []int32
	obs      []int32
}

// Observer kinds.
const (
	obsInvoke = iota
	obsSatInvoke
	obsArrayGet
	obsArraySet
	obsEscape
)

type observer struct {
	kind uint8
	a    int32 // the invoke, saturated invoke or array value flow
}

type sinvoke struct {
	tmpl     *tinvoke
	caller   MethodID
	callees  []MethodID // sorted
	sat      bool       // its receiver saturated: it reads its target's saturated invoke
	unknown  bool       // an open receiver on an overridable method, or a receiver class outside the corpus
	external bool       // its target is declared outside the corpus, or has no body (native)
	recv     int32
	args     []int32
	ret      int32
}

type satInvoke struct {
	target  MethodID
	unknown bool // code outside the analysis may run: a receiver class outside the corpus, or an open receiver
	params  []int32
	ret     int32
	callers []MethodID
	callees []MethodID
}

// methodFlows are a reached method's interface flows.
type methodFlows struct {
	this   int32
	params []int32
	ret    int32
	base   int32 // its template's first flow (template methods)
}

// Result is a solved analysis.
type Result struct {
	U       *Universe
	K       int
	tmpls   []*tmpl
	flows   []flow
	obs     []observer
	invokes []sinvoke
	sats    []satInvoke
	satOf   map[MethodID]int32

	reached      []bool
	mflows       []*methodFlows
	instantiated bitset
	typeReached  bitset
	allInst      map[TypeID]int32
	allInstOrder []TypeID
	elem         map[TypeID]int32
	field        []int32
	fieldRead    bitset
	fieldWritten bitset
	edges        map[uint64]struct{}
	calls        map[MethodID]map[MethodID]bool // the call graph over reached methods
	entries      []MethodID                     // public entries (L1)
	escapedOf    map[TypeID][]MethodID
	invokeOf     map[*tinvoke]int32
	escaped      map[int32]bool
	escapedTypes map[TypeID]bool
	escapedOrder []TypeID

	work  []int32
	reach []MethodID

	Stats Stats
}

// Stats are the solver's counts.
type Stats struct {
	Flows      int `json:"flows"`
	Uses       int `json:"uses"`
	Observers  int `json:"observers"`
	Invokes    int `json:"invokes"`
	SatInvokes int `json:"satInvokes"`
	Saturated  int `json:"saturated"`
	Open       int `json:"open"`
}

// solve runs the fixed point over the templates with saturation cutoff k (k < 0: no saturation).
func solve(u *Universe, tmpls []*tmpl, k int) *Result {
	if k < 0 {
		k = math.MaxInt32
	}
	r := &Result{U: u, K: k, tmpls: tmpls, satOf: map[MethodID]int32{}, reached: make([]bool, len(u.Methods)),
		mflows: make([]*methodFlows, len(u.Methods)), instantiated: newBitset(len(u.Types)),
		typeReached: newBitset(len(u.Types)), allInst: map[TypeID]int32{}, elem: map[TypeID]int32{},
		field: make([]int32, len(u.Fields)), fieldRead: newBitset(len(u.Fields)),
		fieldWritten: newBitset(len(u.Fields)), calls: map[MethodID]map[MethodID]bool{},
		escapedOf: map[TypeID][]MethodID{}, invokeOf: map[*tinvoke]int32{}, escaped: map[int32]bool{},
		escapedTypes: map[TypeID]bool{}}
	for i := range r.field {
		r.field[i] = -1
	}
	// size the slab and the edge set for the templates (the solver adds about as many flows again)
	n := 0
	for _, t := range tmpls {
		if t != nil {
			n += len(t.flows)
		}
	}
	r.flows = make([]flow, 0, n+n/4)
	r.edges = make(map[uint64]struct{}, 2*n)
	inv := 0
	for _, t := range tmpls {
		if t != nil {
			inv += len(t.invokes)
		}
	}
	r.invokes = make([]sinvoke, 0, inv)
	// roots: L1 open entries (L2's open fields are seeded with their flows; L5 with reachability; L1's escaped
	// entries when their class is instantiated)
	for _, m := range u.Methods {
		if m.kind == mExternal || m.Owner == none || m.Entry != "open" || m.abstract {
			continue
		}
		r.entries = append(r.entries, m.ID)
		r.rootEntry(m.ID, none)
	}
	r.run()
	r.Stats.Flows = len(r.flows)
	r.Stats.Observers = len(r.obs)
	r.Stats.Invokes = len(r.invokes)
	r.Stats.SatInvokes = len(r.sats)
	r.Stats.Uses = len(r.edges)
	for i := range r.flows {
		switch r.flows[i].mode {
		case modeSat:
			r.Stats.Saturated++
		case modeOpen:
			r.Stats.Open++
		}
	}
	return r
}

func (r *Result) run() {
	for len(r.work) > 0 || len(r.reach) > 0 {
		for len(r.reach) > 0 {
			m := r.reach[0]
			r.reach = r.reach[1:]
			r.process(m)
		}
		for len(r.work) > 0 && len(r.reach) == 0 {
			f := r.work[0]
			r.work = r.work[1:]
			r.propagate(f)
		}
	}
}

// ---- flows ----

func (r *Result) newFlow(declared TypeID) int32 {
	r.flows = append(r.flows, flow{declared: declared})
	return int32(len(r.flows) - 1)
}

func (r *Result) enqueue(f int32) {
	if !r.flows[f].queued {
		r.flows[f].queued = true
		r.work = append(r.work, f)
	}
}

// coneOpen reports whether values of a declared type may come from outside the universe.
func (r *Result) coneOpen(d TypeID) bool {
	if d == none {
		return true
	}
	return r.U.Types[d].ConeOpen
}

func (r *Result) addType(f int32, t TypeID) {
	if f < 0 || t == none {
		return
	}
	fl := &r.flows[f]
	if fl.mode != modeSet {
		return
	}
	if fl.declared != none && r.U.assignable(t, fl.declared) < 0 {
		return
	}
	i := sort.Search(len(fl.types), func(i int) bool { return fl.types[i] >= t })
	if i < len(fl.types) && fl.types[i] == t {
		return
	}
	fl.types = append(fl.types, 0)
	copy(fl.types[i+1:], fl.types[i:])
	fl.types[i] = t
	if !fl.allInst && len(fl.types) > r.K {
		r.saturate(f)
		return
	}
	fl.pending = append(fl.pending, t)
	r.enqueue(f)
}

func (r *Result) addNull(f int32) {
	if f < 0 {
		return
	}
	fl := &r.flows[f]
	if fl.nonNull || fl.null {
		return
	}
	fl.null = true
	for i := 0; i < len(r.flows[f].uses); i++ {
		r.addNull(r.flows[f].uses[i])
	}
}

func (r *Result) propagate(f int32) {
	fl := &r.flows[f]
	fl.queued = false
	pending := fl.pending
	fl.pending = nil
	if fl.mode != modeSet {
		return
	}
	for _, t := range pending {
		for i := 0; i < len(r.flows[f].uses); i++ {
			r.addType(r.flows[f].uses[i], t)
		}
		for i := 0; i < len(r.flows[f].obs); i++ {
			r.notify(r.flows[f].obs[i], t)
		}
	}
}

// addUse makes to read from: its current state now, and every change later.
func (r *Result) addUse(from, to int32) {
	if from < 0 || to < 0 || from == to {
		return
	}
	key := uint64(uint32(from))<<32 | uint64(uint32(to))
	if _, ok := r.edges[key]; ok {
		return
	}
	r.edges[key] = struct{}{}
	r.flows[from].uses = append(r.flows[from].uses, to)
	// the edge is in place before the walk: a type the walk's own effects add to from reaches to through it
	switch r.flows[from].mode {
	case modeSet:
		for i := 0; i < len(r.flows[from].types); i++ {
			r.addType(to, r.flows[from].types[i])
		}
	default:
		r.readAll(r.flows[from].declared, to)
		if r.flows[from].mode == modeOpen {
			r.makeOpen(to)
		}
	}
	if r.flows[from].null {
		r.addNull(to)
	}
}

func (r *Result) addObserver(f int32, o int32) {
	if f < 0 {
		return
	}
	r.flows[f].obs = append(r.flows[f].obs, o)
	switch r.flows[f].mode {
	case modeSet:
		for i := 0; i < len(r.flows[f].types); i++ {
			r.notify(o, r.flows[f].types[i])
		}
	default:
		r.saturated(o, r.flows[f].declared)
		if r.flows[f].mode == modeOpen {
			r.opened(o)
		}
	}
}

func (r *Result) observer(kind uint8, a int32) int32 {
	r.obs = append(r.obs, observer{kind: kind, a: a})
	return int32(len(r.obs) - 1)
}

func (r *Result) saturate(f int32) {
	fl := &r.flows[f]
	if fl.mode != modeSet || fl.allInst {
		return
	}
	fl.mode, fl.types, fl.pending = modeSat, nil, nil
	for i := 0; i < len(r.flows[f].uses); i++ {
		r.readAll(r.flows[f].declared, r.flows[f].uses[i])
	}
	for i := 0; i < len(r.flows[f].obs); i++ {
		r.saturated(r.flows[f].obs[i], r.flows[f].declared)
	}
}

// readAll makes to read every instantiated subtype of d. When there are already more than K of them and to admits
// them all (d is a subtype of its declared type), to saturates at once: the same state as reading them one by one,
// without the walk over the set (GraalVM removes saturated flows for this reason).
func (r *Result) readAll(d TypeID, to int32) {
	ai := r.allInstFlow(d)
	t := &r.flows[to]
	if !t.allInst && t.mode == modeSet && len(r.flows[ai].types) > r.K && t.declared != none &&
		r.U.assignable(r.flows[ai].declared, t.declared) == 1 {
		r.saturate(to)
		return
	}
	if t.mode != modeSet && t.declared != none && r.U.assignable(r.flows[ai].declared, t.declared) == 1 {
		return // to already holds every instantiated subtype of its own, wider, declared type
	}
	r.addUse(ai, to)
}

// makeOpen makes a flow open: of a closed cone it is the saturated value; outside values may also be null.
func (r *Result) makeOpen(f int32) {
	if f < 0 || r.flows[f].mode == modeOpen {
		return
	}
	if !r.flows[f].nonNull {
		r.addNull(f)
	}
	if !r.coneOpen(r.flows[f].declared) {
		// every subtype is in the universe: outside code holds only instances of instantiated ones
		r.addUse(r.allInstFlow(r.flows[f].declared), f)
		return
	}
	r.saturate(f)
	r.flows[f].mode = modeOpen
	for i := 0; i < len(r.flows[f].uses); i++ {
		r.makeOpen(r.flows[f].uses[i])
	}
	for i := 0; i < len(r.flows[f].obs); i++ {
		r.opened(r.flows[f].obs[i])
	}
}

// allInstFlow is the flow of every instantiated subtype of d.
func (r *Result) allInstFlow(d TypeID) int32 {
	if d == none {
		d = r.U.object
	}
	if f, ok := r.allInst[d]; ok {
		return f
	}
	f := r.newFlow(d)
	r.flows[f].allInst = true
	r.allInst[d] = f
	r.allInstOrder = append(r.allInstOrder, d)
	r.instantiated.each(func(t int) {
		r.addType(f, TypeID(t))
	})
	return f
}

// instantiate records an instantiated type: every all-instantiated flow it belongs to grows, its class initializer
// is reached (L5), and its escaped entries become roots (L1).
func (r *Result) instantiate(t TypeID) {
	if t == none || r.instantiated.has(int(t)) {
		return
	}
	r.instantiated.set(int(t))
	for _, d := range append([]TypeID(nil), r.allInstOrder...) {
		r.addType(r.allInst[d], t)
	}
	if r.U.Types[t].is(tArray) {
		for _, d := range append([]TypeID(nil), r.escapedOrder...) {
			if r.U.assignable(t, d) >= 0 {
				r.makeOpen(r.elemFlow(t))
			}
		}
	}
	r.reachType(t, none)
	for _, m := range r.escapedEntries(t) {
		r.rootEntry(m, t)
	}
}

// escapedEntries are the escaped entries an instance of t offers outside code: the methods of t and its
// superclasses whose entry policy is escaped.
func (r *Result) escapedEntries(t TypeID) []MethodID {
	if out, ok := r.escapedOf[t]; ok {
		return out
	}
	var out []MethodID
	for x := t; x != none; {
		xt := r.U.Types[x]
		for _, ms := range xt.byName {
			for _, id := range ms {
				if m := r.U.Methods[id]; m.Entry == "escaped" && !m.abstract {
					out = append(out, id)
				}
			}
		}
		if xt.Super == x {
			break
		}
		x = xt.Super
	}
	sort.Slice(out, func(i, j int) bool { return out[i] < out[j] })
	r.escapedOf[t] = out
	return out
}

func (r *Result) elemFlow(arr TypeID) int32 {
	if arr == none || !r.U.Types[arr].is(tArray) || r.U.Types[arr].Elem == none {
		return -1
	}
	if f, ok := r.elem[arr]; ok {
		return f
	}
	f := r.newFlow(r.U.Types[arr].Elem)
	r.elem[arr] = f
	r.addNull(f) // a new array's elements are null
	return f
}

func (r *Result) fieldFlow(id FieldID) int32 {
	if r.field[id] >= 0 {
		return r.field[id]
	}
	fd := r.U.Fields[id]
	d := r.U.descType(fd.Desc)
	if d == none {
		return -1
	}
	f := r.newFlow(d)
	r.field[id] = f
	r.addNull(f) // a field holds null until its first write
	if fd.external || fd.Writes == "open" {
		r.makeOpen(f) // L2: outside code may write it
	}
	return f
}

// ---- observers ----

func (r *Result) notify(o int32, t TypeID) {
	ob := r.obs[o]
	switch ob.kind {
	case obsInvoke:
		inv := &r.invokes[ob.a]
		if inv.sat {
			return
		}
		res := r.U.dispatch(t, inv.tmpl.target)
		if res.m != none {
			r.link(ob.a, res.m, t)
		}
		if res.unknown {
			r.unknownCall(ob.a)
		}
	case obsSatInvoke:
		si := &r.sats[ob.a]
		res := r.U.dispatch(t, si.target)
		if res.m != none {
			r.linkSat(ob.a, res.m, t)
		}
		if res.unknown {
			r.unknownSat(ob.a)
		}
	case obsArrayGet:
		r.addUse(r.elemFlow(t), ob.a)
	case obsArraySet:
		r.addUse(ob.a, r.elemFlow(t))
	case obsEscape:
		if r.U.Types[t].is(tArray) {
			r.makeOpen(r.elemFlow(t)) // outside code may store into an array the library lets escape
		}
	}
}

// saturated tells an observer its flow saturated: an invoke reads its target's saturated invoke, the others watch
// the all-instantiated flow of the declared type.
func (r *Result) saturated(o int32, d TypeID) {
	ob := r.obs[o]
	if ob.kind == obsInvoke {
		inv := &r.invokes[ob.a]
		if inv.sat {
			return
		}
		inv.sat = true
		si := r.satInvokeOf(inv.tmpl.target)
		for i, a := range r.invokes[ob.a].args {
			if i < len(r.sats[si].params) {
				r.addUse(a, r.sats[si].params[i])
			}
		}
		r.addUse(r.sats[si].ret, r.invokes[ob.a].ret)
		caller := r.invokes[ob.a].caller
		r.sats[si].callers = append(r.sats[si].callers, caller)
		for _, c := range r.sats[si].callees {
			r.callEdge(caller, c)
		}
		return
	}
	if ob.kind == obsEscape {
		r.escapeAll(d)
		return
	}
	ai := r.allInstFlow(d)
	r.flows[ai].obs = append(r.flows[ai].obs, o)
	for i := 0; i < len(r.flows[ai].types); i++ {
		r.notify(o, r.flows[ai].types[i])
	}
}

func (r *Result) opened(o int32) {
	ob := r.obs[o]
	switch ob.kind {
	case obsInvoke:
		inv := &r.invokes[ob.a]
		tm := r.U.Methods[inv.tmpl.target]
		if tm.Targets == "open" || tm.kind == mExternal {
			r.unknownCall(ob.a) // L3: an extension may override it
		}
		// an instance of a class outside the library runs what it inherits: the target, or an override in a class
		// it may extend, whether or not the library instantiates that class
		for _, d := range append([]MethodID{inv.tmpl.target}, tm.overriddenBy...) {
			dm := r.U.Methods[d]
			if !dm.abstract && dm.kind != mExternal && dm.Owner != none && r.U.Types[dm.Owner].ConeOpen {
				r.link(ob.a, d, none)
			}
		}
	case obsArrayGet:
		r.makeOpen(ob.a) // an element of an array from outside
	case obsArraySet:
		r.escape(ob.a)
	}
}

func (r *Result) unknownCall(i int32) {
	inv := &r.invokes[i]
	if inv.unknown {
		return
	}
	inv.unknown = true
	r.makeOpen(inv.ret)
	r.escape(inv.recv)
	for _, a := range append([]int32(nil), inv.args...) {
		r.escape(a)
	}
}

// escape lets a flow's values reach code outside the analysis, which may store into the arrays among them. Only a
// flow whose declared type admits arrays (an array type, Object, Cloneable, Serializable) is watched, once; a
// saturated or open one marks its declared type, and every instantiated array type under it opens its elements.
func (r *Result) escape(f int32) {
	if f < 0 || r.escaped[f] {
		return
	}
	r.escaped[f] = true
	d := r.flows[f].declared
	if d != none && !r.U.Types[d].is(tArray) && !r.arrayHolder(d) {
		return
	}
	r.addObserver(f, r.observer(obsEscape, f))
}

// arrayHolder reports whether an array may be a value of the declared type.
func (r *Result) arrayHolder(d TypeID) bool {
	if d == r.U.object {
		return true
	}
	sym := r.U.Types[d].Sym
	return sym == "T:java.lang.Cloneable" || sym == "T:java.io.Serializable"
}

// escapeAll opens the elements of every instantiated array type under d: a saturated or open escape.
func (r *Result) escapeAll(d TypeID) {
	if d == none {
		d = r.U.object
	}
	if r.escapedTypes[d] {
		return
	}
	r.escapedTypes[d] = true
	r.escapedOrder = append(r.escapedOrder, d)
	r.instantiated.each(func(t int) {
		if r.U.Types[t].is(tArray) && r.U.assignable(TypeID(t), d) >= 0 {
			r.makeOpen(r.elemFlow(TypeID(t)))
		}
	})
}

func (r *Result) satInvokeOf(target MethodID) int32 {
	if i, ok := r.satOf[target]; ok {
		return i
	}
	tm := r.U.Methods[target]
	si := satInvoke{target: target, ret: -1}
	for _, p := range tm.ParamDescs {
		pf := int32(-1)
		if isRef(p) {
			pf = r.newFlow(r.U.descType(p))
		}
		si.params = append(si.params, pf)
	}
	if isRef(tm.Ret) {
		si.ret = r.newFlow(r.U.descType(tm.Ret))
	}
	r.sats = append(r.sats, si)
	i := int32(len(r.sats) - 1)
	r.satOf[target] = i
	owner := tm.Owner
	if owner == none {
		owner = r.U.object
	}
	ai := r.allInstFlow(owner)
	o := r.observer(obsSatInvoke, i)
	r.flows[ai].obs = append(r.flows[ai].obs, o)
	for i := 0; i < len(r.flows[ai].types); i++ {
		r.notify(o, r.flows[ai].types[i])
	}
	if r.coneOpen(owner) && (tm.Targets == "open" || tm.kind == mExternal) {
		r.unknownSat(i)
	}
	return i
}

func (r *Result) unknownSat(i int32) {
	if r.sats[i].unknown {
		return
	}
	r.sats[i].unknown = true
	r.makeOpen(r.sats[i].ret)
	for _, p := range r.sats[i].params {
		r.escape(p)
	}
}

// unknownAt reports whether code outside the analysis may run at an invoke: itself, or the saturated invoke it reads.
func (r *Result) unknownAt(i int32) bool {
	inv := &r.invokes[i]
	if inv.unknown {
		return true
	}
	if inv.sat {
		if si, ok := r.satOf[inv.tmpl.target]; ok {
			return r.sats[si].unknown
		}
	}
	return false
}

// ---- reachability and linking ----

// reachMethod makes a method reachable: its interface flows exist at once, its code is processed in turn.
func (r *Result) reachMethod(id MethodID) *methodFlows {
	if r.reached[id] {
		return r.mflows[id]
	}
	r.reached[id] = true
	m := r.U.Methods[id]
	mf := &methodFlows{this: -1, ret: -1, base: -1}
	if t := r.tmpls[id]; t != nil {
		mf.base = int32(len(r.flows))
		for _, tf := range t.flows {
			f := r.newFlow(tf.declared)
			r.flows[f].nonNull = tf.nonNull
		}
		if t.this >= 0 {
			mf.this = mf.base + t.this
		}
		for _, p := range t.params {
			if p >= 0 {
				mf.params = append(mf.params, mf.base+p)
			} else {
				mf.params = append(mf.params, -1)
			}
		}
		if t.ret >= 0 {
			mf.ret = mf.base + t.ret
		}
	} else if m.kind != mLambda {
		if !m.static && m.Owner != none {
			mf.this = r.newFlow(m.Owner)
		}
		for _, p := range m.ParamDescs {
			pf := int32(-1)
			if isRef(p) {
				pf = r.newFlow(r.U.descType(p))
			}
			mf.params = append(mf.params, pf)
		}
		if isRef(m.Ret) {
			mf.ret = r.newFlow(r.U.descType(m.Ret))
		}
	}
	r.mflows[id] = mf
	r.reach = append(r.reach, id)
	return mf
}

// lambdaFlows are a lambda class's functional method's flows, inside its enclosing method's template.
func (r *Result) lambdaFlows(id MethodID) *methodFlows {
	m := r.U.Methods[id]
	owner := r.U.Types[m.Owner]
	encl := owner.Encl
	if encl == none {
		return nil
	}
	emf := r.reachMethod(encl)
	if r.mflows[id] != nil && r.mflows[id].base >= 0 {
		return r.mflows[id]
	}
	t := r.tmpls[encl]
	if t == nil || emf.base < 0 {
		return nil
	}
	for _, lt := range t.lambdas {
		if lt.impl != id {
			continue
		}
		mf := &methodFlows{this: -1, ret: -1, base: emf.base}
		for _, p := range lt.params {
			if p >= 0 {
				mf.params = append(mf.params, emf.base+p)
			} else {
				mf.params = append(mf.params, -1)
			}
		}
		if lt.ret >= 0 {
			mf.ret = emf.base + lt.ret
		}
		r.mflows[id] = mf
		r.reached[id] = true
		return mf
	}
	return nil
}

func (r *Result) flowsOf(id MethodID) *methodFlows {
	if r.U.Methods[id].kind == mLambda {
		return r.lambdaFlows(id)
	}
	return r.reachMethod(id)
}

func (r *Result) callEdge(from, to MethodID) {
	if from == none || to == none {
		return
	}
	set := r.calls[from]
	if set == nil {
		set = map[MethodID]bool{}
		r.calls[from] = set
	}
	set[to] = true
}

// reachType reaches a type's class initializer and its supertypes' (L5), from the method that triggers it.
func (r *Result) reachType(t TypeID, from MethodID) {
	if t == none {
		return
	}
	if init, ok := r.U.clinit[t]; ok {
		r.callEdge(from, init)
	}
	if r.typeReached.has(int(t)) {
		return
	}
	r.typeReached.set(int(t))
	if init, ok := r.U.clinit[t]; ok {
		r.reachMethod(init)
	}
	tt := r.U.Types[t]
	if tt.Super != none && tt.Super != t {
		r.reachType(tt.Super, none)
	}
	for _, i := range tt.Ifaces {
		r.reachType(i, none)
	}
}

// rootEntry makes a method an entry outside code calls: its receiver is any instance its type's extension policy
// allows (recv for an escaped entry), its parameters are open, its result escapes.
func (r *Result) rootEntry(id MethodID, recv TypeID) {
	m := r.U.Methods[id]
	mf := r.flowsOf(id)
	if mf == nil {
		return
	}
	if mf.this >= 0 {
		if recv != none {
			r.addType(mf.this, recv)
		} else {
			r.makeOpen(mf.this)
		}
	}
	for _, p := range mf.params {
		r.makeOpen(p)
	}
	r.escape(mf.ret)
	if m.kind == mCtor && m.access == accPublic && r.U.Types[m.Owner].instantiable && r.U.accessible(r.U.Types[m.Owner]) {
		r.instantiate(m.Owner) // outside code may call new C(...)
	}
}

// process instantiates a reached method's template, or applies its summary.
func (r *Result) process(id MethodID) {
	m := r.U.Methods[id]
	mf := r.mflows[id]
	if m.Owner != none {
		r.reachType(m.Owner, id)
	}
	if m.kind == mCtor {
		if init, ok := r.U.instInit[m.Owner]; ok {
			imf := r.reachMethod(init)
			r.addUse(mf.this, imf.this)
			r.callEdge(id, init)
		}
	}
	t := r.tmpls[id]
	if t == nil {
		r.summary(m, mf)
		return
	}
	base := mf.base
	at := func(i int32) int32 {
		if i < 0 {
			return -1
		}
		return base + i
	}
	for _, s := range t.sources {
		f := at(s.flow)
		switch {
		case s.null:
			r.addNull(f)
		case s.open:
			r.makeOpen(f)
		case s.typ != none:
			r.instantiate(s.typ)
			r.reachType(s.typ, id)
			for _, e := range r.escapedEntries(s.typ) {
				r.callEdge(id, e)
			}
			r.addType(f, s.typ)
		}
	}
	for _, e := range t.edges {
		r.addUse(at(e[0]), at(e[1]))
	}
	for _, fa := range t.fields {
		ff := r.fieldFlow(fa.field)
		fd := r.U.Fields[fa.field]
		if fd.static {
			r.reachType(fd.Owner, id)
		}
		if fa.store {
			r.fieldWritten.set(int(fa.field))
			r.addUse(at(fa.flow), ff)
			if fd.Writes == "open" {
				r.escape(at(fa.flow)) // stored where outside code reads it
			}
		} else {
			r.fieldRead.set(int(fa.field))
			r.addUse(ff, at(fa.flow))
		}
	}
	for _, a := range t.arrays {
		if a.store {
			r.addObserver(at(a.arr), r.observer(obsArraySet, at(a.val)))
		} else {
			r.addObserver(at(a.arr), r.observer(obsArrayGet, at(a.val)))
		}
	}
	for _, c := range t.captures {
		if src := r.captured(m, c.local, 0); src >= 0 {
			r.addUse(src, at(c.flow))
		}
	}
	for i := range t.invokes {
		r.addInvoke(id, &t.invokes[i], at)
	}
}

// captured is the flow a local class's K<n> reads: the enclosing method's local it captures.
func (r *Result) captured(m *Method, local string, depth int) int32 {
	n, ok := captureIndex(local)
	owner := r.U.Types[m.Owner]
	if !ok || owner.Node == nil || n >= len(owner.Node.Captures) || owner.Encl == none || depth > 16 {
		return -1
	}
	enclosing := owner.Node.Captures[n]
	encl := r.U.Methods[owner.Encl]
	emf := r.reachMethod(owner.Encl)
	if _, isK := captureIndex(enclosing); isK && encl.Owner != none && r.U.Types[encl.Owner].is(tLocal) {
		return r.captured(encl, enclosing, depth+1)
	}
	t := r.tmpls[owner.Encl]
	if t == nil || emf.base < 0 {
		return -1
	}
	if f, ok := t.locals[enclosing]; ok {
		return emf.base + f
	}
	return -1
}

func (r *Result) addInvoke(caller MethodID, ti *tinvoke, at func(int32) int32) {
	inv := sinvoke{tmpl: ti, caller: caller, recv: at(ti.recv), ret: at(ti.ret)}
	for _, a := range ti.args {
		inv.args = append(inv.args, at(a))
	}
	r.invokes = append(r.invokes, inv)
	i := int32(len(r.invokes) - 1)
	r.invokeOf[ti] = i
	if ti.target == none {
		// a symbol outside the universe: its result is unknown
		r.invokes[i].external = true
		r.unknownCall(i)
		return
	}
	if ti.clone {
		return // Array.clone: its result is the receiver's array (an edge in the template)
	}
	tm := r.U.Methods[ti.target]
	if ti.direct || tm.Targets == "closed" && tm.kind != mExternal && !tm.abstract && (tm.static || tm.private ||
		tm.kind == mCtor || tm.final) {
		r.link(i, ti.target, none)
		return
	}
	r.addObserver(inv.recv, r.observer(obsInvoke, i))
}

// link binds an invoke to one callee; recv is the receiver class a virtual call dispatched on (none: direct).
func (r *Result) link(i int32, c MethodID, recv TypeID) {
	cm := r.U.Methods[c]
	mf := r.flowsOf(c)
	inv := &r.invokes[i]
	r.callEdge(inv.caller, c)
	j := sort.Search(len(inv.callees), func(k int) bool { return inv.callees[k] >= c })
	first := j == len(inv.callees) || inv.callees[j] != c
	if first {
		inv.callees = append(inv.callees, 0)
		copy(inv.callees[j+1:], inv.callees[j:])
		inv.callees[j] = c
	}
	if cm.kind == mExternal || cm.native || (r.tmpls[c] == nil && cm.kind != mLambda && cm.kind != mMandated &&
		!cm.mandated && !cm.abstract) {
		r.invokes[i].external = true
	}
	if mf == nil {
		r.unknownCall(i)
		return
	}
	if recv != none {
		r.addType(mf.this, recv)
	} else {
		r.addUse(r.invokes[i].recv, mf.this)
	}
	if !first {
		return
	}
	for k, a := range r.invokes[i].args {
		if k < len(mf.params) {
			r.addUse(a, mf.params[k])
		}
	}
	r.addUse(mf.ret, r.invokes[i].ret)
}

func (r *Result) linkSat(i int32, c MethodID, recv TypeID) {
	mf := r.flowsOf(c)
	si := &r.sats[i]
	j := sort.Search(len(si.callees), func(k int) bool { return si.callees[k] >= c })
	first := j == len(si.callees) || si.callees[j] != c
	if first {
		si.callees = append(si.callees, 0)
		copy(si.callees[j+1:], si.callees[j:])
		si.callees[j] = c
		for _, caller := range si.callers {
			r.callEdge(caller, c)
		}
	}
	if mf == nil {
		return
	}
	r.addType(mf.this, recv)
	if !first {
		return
	}
	for k, p := range r.sats[i].params {
		if k < len(mf.params) {
			r.addUse(p, mf.params[k])
		}
	}
	r.addUse(mf.ret, r.sats[i].ret)
}

// summary is a reached method without code: outside the corpus or native (an unknown result, escaping arguments,
// as an engine binding without a declared summary), abstract (nothing), or declared by javac (enum and record
// members, from their fields and constants).
func (r *Result) summary(m *Method, mf *methodFlows) {
	switch {
	case m.kind == mCtor && m.mandated:
		// a default constructor calls its superclass's no-argument constructor (JLS 8.8.9); a record's canonical
		// constructor stores each parameter in its component's field (JLS 8.10.4)
		owner := r.U.Types[m.Owner]
		if owner.is(tRecord) && owner.Node != nil {
			k := 0
			for _, mem := range owner.Node.Members {
				if mem.K != "Field" || isStaticMember(owner.Node, mem) {
					continue
				}
				if f, ok := r.U.fieldBySym[mem.Sym]; ok && k < len(mf.params) {
					r.fieldWritten.set(int(f))
					r.addUse(mf.params[k], r.fieldFlow(f))
				}
				k++
			}
		}
		if owner.Super != none {
			for _, id := range r.U.Types[owner.Super].byName["<init>"] {
				if sc := r.U.Methods[id]; sc.kind == mCtor && len(sc.ParamDescs) == 0 {
					smf := r.reachMethod(id)
					r.addUse(mf.this, smf.this)
					r.callEdge(m.ID, id)
				}
			}
		}
	case m.kind == mMandated:
		owner := m.Owner
		switch {
		case m.static && m.Name == "values" && isRef(m.Ret):
			arr := r.U.descType(m.Ret)
			r.instantiate(arr)
			r.addType(mf.ret, arr)
			r.addUse(r.allInstFlow(owner), r.elemFlow(arr))
		case m.static && m.Name == "valueOf":
			r.addUse(r.allInstFlow(owner), mf.ret)
		case !m.static && m.Name == "toString" && len(m.ParamDescs) == 0:
			r.instantiate(r.U.str)
			r.addType(mf.ret, r.U.str)
		case !m.static && len(m.ParamDescs) == 0 && isRef(m.Ret):
			// a record component's accessor reads its field
			sym := "F:" + r.U.Types[owner].Sym[2:] + "." + m.Name + ":" + m.Ret
			if f, ok := r.U.fieldBySym[sym]; ok {
				r.fieldRead.set(int(f))
				r.addUse(r.fieldFlow(f), mf.ret)
			} else {
				r.makeOpen(mf.ret)
			}
		}
	case m.abstract || m.kind == mLambda:
	default:
		r.makeOpen(mf.ret)
		for _, p := range mf.params {
			r.escape(p)
		}
		r.escape(mf.this)
	}
}
