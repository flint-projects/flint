// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"strconv"
	"strings"
	"unicode/utf16"
)

// R29 and B47: VarHandle and Unsafe accessors on flint:conc storage (coordinator decision 4's follow-up, ADR-037 O8's
// first rows; docs/spring/phase2/jdk-port.md).
//
// OpenJDK's concurrent classes reach a volatile field through a handle: Unsafe's U with a field offset
// (`U.compareAndSetInt(this, STATE, e, n)`, STATE = `U.objectFieldOffset(C.class, "state")`), or a VarHandle
// (`SLOT.compareAndSet(this, null, n)`, SLOT = `MethodHandles.lookup().findVarHandle(C.class, "slot", T.class)`).
// Decision 4 gives the volatile field itself flint:conc storage (ProcessWord for a primitive, ProcessSlot!(T) for a
// reference), so each access is an operation on that storage:
//
//   - R29 (constants): a static final field whose initializer makes a handle has no declaration and no row (storage
//     "handle"), as serialVersionUID has none: Unsafe.getUnsafe(), U.objectFieldOffset(C.class, "f"),
//     Lookup.findVarHandle and findStaticVarHandle(C.class, "f", T.class) (in the initializer, or assigned once in a
//     static block from MethodHandles.lookup()), MethodHandles.arrayElementVarHandle(T[].class). The handle's spec
//     (HandleOf) names what it reaches.
//   - B47 (calls): a call on a handle is lowered through its engine binding row (api/port-plan/engine-bindings.json).
//     A row with "on" is a member function of ProcessWord or ProcessSlot called on the storage of the field the
//     handle names, of the object the call passes (`state.compareAndSet(e, n)`); the result takes the field's Java
//     type back as decision 4's reads do (`cast(int) state.get()`, `get() != 0` for a boolean). Any other Unsafe row
//     (park, unpark) stays B12's binding, its receiver U dropped. A handle anywhere else is refused.
//
// Memory order: every row's operation is at least as strong as Java's access mode (O8: ordering may only get
// stronger); a weak compare-and-set is the strong one, which never fails spuriously.

// The JDK methods that make handles and the types they make (Java's own API, not policy).
const (
	sigUnsafe                = "Ljdk/internal/misc/Unsafe;"
	sigVarHandle             = "Ljava/lang/invoke/VarHandle;"
	sigLookup                = "Ljava/lang/invoke/MethodHandles$Lookup;"
	symGetUnsafe             = "M:jdk.internal.misc.Unsafe.getUnsafe()Ljdk/internal/misc/Unsafe;"
	symObjectFieldOffset     = "M:jdk.internal.misc.Unsafe.objectFieldOffset(Ljava/lang/Class;Ljava/lang/String;)J"
	symLookup                = "M:java.lang.invoke.MethodHandles.lookup()Ljava/lang/invoke/MethodHandles$Lookup;"
	symFindVarHandle         = "M:java.lang.invoke.MethodHandles$Lookup.findVarHandle(Ljava/lang/Class;Ljava/lang/String;Ljava/lang/Class;)Ljava/lang/invoke/VarHandle;"
	symFindStaticVarHandle   = "M:java.lang.invoke.MethodHandles$Lookup.findStaticVarHandle(Ljava/lang/Class;Ljava/lang/String;Ljava/lang/Class;)Ljava/lang/invoke/VarHandle;"
	symArrayElementVarHandle = "M:java.lang.invoke.MethodHandles.arrayElementVarHandle(Ljava/lang/Class;)Ljava/lang/invoke/VarHandle;"
)

// HandleOf is R29's spec of a static final field whose initializer makes a VarHandle or an Unsafe handle, else "":
// "unsafe" (Unsafe.getUnsafe()), "offset C.f" (U.objectFieldOffset(C.class, "f")), "field C.f" and "static C.f"
// (findVarHandle, findStaticVarHandle), "array T" (arrayElementVarHandle(T[].class)). C is the class's binary name.
func HandleOf(f *Node) string {
	if f == nil || f.K != "Field" || f.Init == nil || f.Init.K != "Call" || !contains(f.Mods, "static") ||
		!contains(f.Mods, "final") {
		return ""
	}
	in := f.Init
	switch {
	case f.Type == sigUnsafe && in.Sym == symGetUnsafe && len(in.Args) == 0:
		return "unsafe"
	case f.Type == "J" && in.Sym == symObjectFieldOffset && in.Recv != nil && in.Recv.T == sigUnsafe:
		if c, name, ok := classAndName(in.Args); ok && len(in.Args) == 2 {
			return "offset " + c + "." + name
		}
	case f.Type == sigVarHandle && (in.Sym == symFindVarHandle || in.Sym == symFindStaticVarHandle) &&
		lookupReceiver(in.Recv) && len(in.Args) == 3 && in.Args[2].K == "ClassLit":
		if c, name, ok := classAndName(in.Args[:2]); ok {
			if in.Sym == symFindStaticVarHandle {
				return "static " + c + "." + name
			}
			return "field " + c + "." + name
		}
	case f.Type == sigVarHandle && in.Sym == symArrayElementVarHandle && len(in.Args) == 1 &&
		in.Args[0].K == "ClassLit" && isArray(in.Args[0].Type):
		return "array " + in.Args[0].Type[1:]
	}
	return ""
}

// classAndName reads a handle factory's (C.class, "f") arguments: C's binary name and the field's name.
func classAndName(args []*Node) (string, string, bool) {
	if len(args) < 2 || args[0].K != "ClassLit" || !classType(args[0].Type) || strings.Contains(args[0].Type, "<") ||
		args[1].K != "Lit" {
		return "", "", false
	}
	units, ok := StringUnits(args[1].C)
	if !ok || len(units) == 0 {
		return "", "", false
	}
	c := args[0].Type
	return strings.ReplaceAll(c[1:len(c)-1], "/", "."), string(utf16.Decode(units)), true
}

// lookupReceiver reports whether a findVarHandle call is made on MethodHandles.lookup(), directly or through a local
// a static block initialized from it (handleInits checks the local).
func lookupReceiver(r *Node) bool {
	return r != nil && (r.K == "Call" && r.Sym == symLookup || r.K == "Local" && r.T == sigLookup)
}

// handleInits is R29's static block: a handle field without an initializer that a static block assigns once from
// MethodHandles.lookup() (`l = MethodHandles.lookup(); SLOT = l.findVarHandle(...)`, in Exchanger's try block) takes
// that assignment's value as its initializer, so HandleOf reads it as it reads an initializer.
func handleInits(dt *declType) {
	fields := map[string]*Node{}
	for _, m := range dt.node.Members {
		if m.K == "Field" && m.Init == nil && m.Type == sigVarHandle && contains(m.Mods, "static") &&
			contains(m.Mods, "final") {
			fields[m.Sym] = m
		}
	}
	if len(fields) == 0 {
		return
	}
	for _, m := range dt.node.Members {
		if m.K != "Init" || !m.Static || m.Body == nil {
			continue
		}
		lookups := map[string]bool{}
		assigned := map[string]int{}
		var found []*Node
		Walk(m.Body, "", func(_ string, n *Node) bool {
			switch {
			case n.K == "Var" && n.Init != nil && n.Init.K == "Call" && n.Init.Sym == symLookup:
				lookups[n.Local] = true
			case n.K == "Assign" && n.Lhs.K == "GetStatic" && fields[n.Lhs.Sym] != nil:
				assigned[n.Lhs.Sym]++
				found = append(found, n)
			}
			return true
		})
		for _, a := range found {
			r := a.Rhs
			if assigned[a.Lhs.Sym] != 1 || r.K != "Call" || r.Recv == nil ||
				!(r.Recv.K == "Call" && r.Recv.Sym == symLookup || r.Recv.K == "Local" && lookups[r.Recv.Local]) {
				continue
			}
			init := CopyNode(r)
			if init.Recv.K == "Local" {
				// the field's initializer can't name the block's local: it is the lookup() the local holds
				init.Recv = &Node{K: "Call", Sym: symLookup, Dispatch: "static", T: sigLookup, Implicit: true}
			}
			fields[a.Lhs.Sym].Init = init
			if HandleOf(fields[a.Lhs.Sym]) == "" {
				fields[a.Lhs.Sym].Init = nil
			}
		}
	}
}

// handleRefuse is a refusal of a handle form B47 has no rule for.
func handleRefuse(form, format string, args ...any) *Refusal {
	r := keep(form, format, args...)
	r.Rule = "B47"
	return r
}

// atomicStorage is the flint:conc storage of the field a handle names (decision 4).
type atomicStorage struct {
	sym, dName, typ string
	word            bool // ProcessWord (a primitive), else ProcessSlot (a reference)
}

// AtomicField is B47's storage of the field a handle names, by its class's binary name and its name: the field must be
// declared by the batch with decision 4's atomic storage.
func (f *DeclFacts) AtomicField(class, name string) (*atomicStorage, *Refusal) {
	dt := f.d.byID[canonicalOf(class)]
	if dt == nil {
		return nil, &Refusal{Form: "handle's field", Detail: class + "." + name + " is not a type of the batch",
			Slice: "facts", Rule: "B47"}
	}
	for _, m := range dt.node.Members {
		if (m.K != "Field" && m.K != "Refused") || symName(m.Sym) != name || symOwner(m.Sym) != class {
			continue
		}
		switch {
		case m.K == "Refused":
			return nil, &Refusal{Form: "pending field", Detail: name + ": " + m.Why, Slice: "facts"}
		case m.Storage == StorageAtomic && !isPrim(m.Type) && !AtomicSlots:
			return nil, handleRefuse("volatile field", "%s.%s is %s: a reference's ProcessSlot waits for the cap "+
				"decision (AtomicSlots)", class, name, m.DType)
		case m.Storage != StorageAtomic:
			return nil, handleRefuse("plain field through a handle", "%s.%s is not volatile: its storage is a "+
				"plain D field, not flint:conc's (decision 4)", class, name)
		}
		return &atomicStorage{sym: m.Sym, dName: dt.names[name], typ: m.Type, word: isPrim(m.Type)}, nil
	}
	return nil, &Refusal{Form: "handle's field", Detail: class + " declares no field " + name, Slice: "facts",
		Rule: "B47"}
}

// atomicFacts is what B47 asks the declaration facts beyond Decls (the IR's own facts give it).
type atomicFacts interface {
	AtomicField(class, name string) (*atomicStorage, *Refusal)
}

// handleArg strips what javac writes around a handle call's argument that D doesn't need: a reference widened to the
// parameter (Unsafe's Object), an unchecked conversion.
func handleArg(n *Node) *Node {
	for n.K == "Conv" && (n.Kind == "widen" || n.Kind == "unchecked") && n.Parens == 0 {
		n = n.X
	}
	return n
}

// handleScan marks the R29 handles a member's code reads (handles), and those B47 takes: the receiver of a call on
// a handle and its handle arguments (consumed). Any other read of a handle is refused (static).
func (c *calls) handleScan(cd code) {
	for _, root := range codeRoots(cd.member) {
		Walk(*root, "", func(_ string, n *Node) bool {
			if n.K == "GetStatic" {
				if f, r := c.decls.Field(cd.owner, n.Sym); r == nil && f.Handle != "" {
					c.handles[n] = f.Handle
				}
			}
			return n.K != "Refused"
		})
	}
	if len(c.handles) == 0 {
		return
	}
	for _, root := range codeRoots(cd.member) {
		Walk(*root, "", func(_ string, n *Node) bool {
			if n.K == "Call" && n.Recv != nil && c.handles[n.Recv] != "" {
				c.consumed[n.Recv] = true
				for _, a := range n.Args {
					if a = handleArg(a); c.handles[a] != "" {
						c.consumed[a] = true
					}
				}
			}
			return n.K != "Refused"
		})
	}
}

// handleCall is B47: a call on an R29 handle, through its engine binding row.
func (c *calls) handleCall(n *Node, sc *scopes) *Node {
	kind, target, _ := strings.Cut(c.handles[n.Recv], " ")
	f, r := c.decls.Callee(c.cd.owner, n.Sym, n.Recv.T)
	if r != nil {
		return callsRefuse(n, r)
	}
	for _, imp := range f.Imports {
		addImportEntry(c.cd.owner, imp)
	}
	if f.Atomic == nil {
		if kind != "unsafe" || f.Template == "" || strings.Contains(f.Template, "$0") {
			return callsRefuse(n, handleRefuse("handle call", "%s has no B47 engine binding", symName(n.Sym)))
		}
		// Unsafe's park and unpark: B12's binding (the translator's too), the receiver U dropped ("receiver": "ignore")
		return c.bound(n, f)
	}
	a := f.Atomic
	var obj *Node
	var field string
	values := n.Args
	switch kind {
	case "unsafe":
		si, oi := argNumber(a.Storage), argNumber(a.Of)
		if si < 1 || si > len(n.Args) || oi < 1 || oi > len(n.Args) {
			return callsRefuse(n, handleRefuse("handle call", "%s: its row's on names no argument", symName(n.Sym)))
		}
		spec := c.handles[handleArg(n.Args[si-1])]
		if !strings.HasPrefix(spec, "offset ") {
			return callsRefuse(n, handleRefuse("handle call", "%s: argument %d is not a field offset "+
				"(U.objectFieldOffset)", symName(n.Sym), si))
		}
		field, obj = strings.TrimPrefix(spec, "offset "), n.Args[oi-1]
	case "field":
		if len(n.Args) == 0 {
			return callsRefuse(n, handleRefuse("handle call", "%s without its object", symName(n.Sym)))
		}
		field, obj, values = target, n.Args[0], n.Args[1:]
	case "static":
		field, values = target, n.Args
	case "array":
		return callsRefuse(n, handleRefuse("array element VarHandle", "%s of %s: the elements would need flint:conc "+
			"storage, a retyping of the array the rule doesn't make", symName(n.Sym), target))
	default:
		return callsRefuse(n, handleRefuse("handle call", "%s on an Unsafe value", symName(n.Sym)))
	}
	return c.atomicCall(n, a, obj, field, values, sc)
}

// argNumber reads a binding row's "$N" (0 for none).
func argNumber(item string) int {
	n, err := strconv.Atoi(strings.TrimPrefix(item, "$"))
	if err != nil || !strings.HasPrefix(item, "$") {
		return 0
	}
	return n
}

// atomicCall is B47's operation on the storage of field (C.f) of obj (nil: a static field): the row's ProcessWord or
// ProcessSlot member, the value arguments as the row places them, the result in the field's Java type.
func (c *calls) atomicCall(n *Node, a *AtomicFact, obj *Node, field string, values []*Node, sc *scopes) *Node {
	facts, ok := c.decls.(atomicFacts)
	if !ok {
		return callsRefuse(n, Defer("B3", "B47", "declaration facts", "the flint:conc storage of %s", field))
	}
	dot := strings.LastIndexByte(field, '.')
	st, r := facts.AtomicField(field[:dot], field[dot+1:])
	if r != nil {
		return callsRefuse(n, r)
	}
	op, storage := a.Slot, "ProcessSlot"
	if st.word {
		op, storage = a.Word, "ProcessWord"
		if st.typ == "I" && a.Int != "" {
			op = a.Int
		}
	}
	if op == "" {
		return callsRefuse(n, handleRefuse("handle call", "%s: its row has no %s operation (%s is %s)",
			symName(n.Sym), storage, field, st.typ))
	}
	if strings.HasPrefix(op, "getAndAdd") && st.typ != "I" && st.typ != "J" {
		return callsRefuse(n, handleRefuse("handle call", "%s of a %s field: ProcessWord's sum wraps as a long or an "+
			"int does", symName(n.Sym), primD(st.typ)))
	}
	if obj == nil {
		return callsRefuse(n, handleRefuse("handle call", "%s of a static field", symName(n.Sym)))
	}
	obj = handleArg(obj)
	owner := "L" + strings.ReplaceAll(field[:dot], ".", "/") + ";"
	recv := &Node{K: "GetField", Sym: st.sym, DName: st.dName, T: st.typ, Implicit: true, P: obj.P}
	switch {
	case obj.K == "This" && obj.Depth == 0 && obj.Parens == 0 && typeSig(c.cd.owner) == owner:
		if c.cd.member.K == "Method" && contains(c.cd.member.Mods, "static") {
			return callsRefuse(n, Refuse("this in a static member", ""))
		}
		this := &Node{K: "This", T: owner, P: obj.P}
		recv.Recv = this
		hideThis(recv, this, sc, st.dName)
		tag(recv, "B3")
	case obj.K == "Local" && obj.Parens == 0 && erasedSig(obj.T) == owner:
		recv.Recv = copyNode(obj)
		recv.Recv.Rules = nil
		tag(recv, "B3", "B26") // nulls checks the object (R8): a null one is Java's NullPointerException
	default:
		return callsRefuse(n, handleRefuse("handle call", "%s: the object is a %s, not this or a local of %s",
			symName(n.Sym), obj.K, field[:dot]))
	}
	var args []*Node
	for _, item := range a.Args {
		i := argNumber(item)
		if i < 1 || i > len(values) {
			return callsRefuse(n, handleRefuse("handle call", "%s: its row names %s of %d value arguments",
				symName(n.Sym), item, len(values)))
		}
		v := values[i-1]
		if v.K == "Conv" && v.Kind == "box" {
			v = v.X // a signature-polymorphic call's arguments keep their own types (JLS 15.12.3)
		}
		v = handleArg(v)
		if st.word != isPrim(v.T) && !(v.T == sigNull && !st.word) {
			return callsRefuse(n, handleRefuse("handle call", "%s: a %s value for %s storage", symName(n.Sym), v.T,
				storage))
		}
		args = append(args, v)
	}
	call := &Node{K: "DCall", Sym: n.Sym, Callee: op, Recv: recv, Args: args}
	res := atomicResult(op, st.word)
	if (res == "long" || res == "value") && n.T != st.typ && n.T != "V" {
		return callsRefuse(n, handleRefuse("handle call", "%s: its result is used as %s, the field is %s",
			symName(n.Sym), n.T, st.typ))
	}
	if res != "long" || st.typ == "J" || n.T == "V" {
		return lowered(n, call, "B12", "B47")
	}
	// ProcessWord holds a long: the field's Java type comes back as decision 4's reads give it (coordinator/
	// ir-bodies-land's atomicRead): a boolean is the word's non-zero, an int, short, byte or char its narrowing
	call.T, call.Implicit, call.P = "J", true, n.P
	var out *Node
	if st.typ == "Z" {
		zero := &Node{K: "Lit", T: "I", C: "0", Implicit: true}
		out = &Node{K: "Binary", Op: "!=", OpType: "J", L: call, R: zero}
	} else {
		out = &Node{K: "Conv", Kind: "narrow", X: call, DType: primD(st.typ)}
	}
	return lowered(n, out, "B12", "B47")
}

// atomicResult is the D result of a ProcessWord or ProcessSlot member (flint:conc's API): "bool", "void", "int"
// (getAndAddInt), "long" (ProcessWord's loads and exchanges, which hold a long) or "value" (ProcessSlot's T).
func atomicResult(op string, word bool) string {
	switch op {
	case "compareAndSet":
		return "bool"
	case "set", "setVolatile":
		return "void"
	case "getAndAddInt":
		return "int"
	}
	if word {
		return "long"
	}
	return "value"
}

// erasedSig is a class type's signature without its type arguments (Exchanger<TV;> is Exchanger).
func erasedSig(sig string) string {
	if i := strings.IndexByte(sig, '<'); i >= 0 && strings.HasSuffix(sig, ">;") {
		return sig[:i] + ";"
	}
	return sig
}
