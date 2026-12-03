// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

// Rule IDs of the body forms. docs/spring/api-mapping.md ("Body forms") states each rule; a translated body lists the
// rules it used in its region comment, so a rule change finds every body citing it.
const (
	B1  = "B1"  // return of an expression, or a bare return
	B2  = "B2"  // literals: integral, floating, boolean, char (R14: wchar), string, null
	B3  = "B3"  // parameter, local and field reads; this.x; Type.CONSTANT
	B4  = "B4"  // arithmetic with Java's promotion and wrapping; integer / and % by a non-zero, non -1 constant
	B5  = "B5"  // comparison, equality and logical operators; == on references is identity (`is`)
	B6  = "B6"  // the conditional operator, with JLS 15.25's result type
	B7  = "B7"  // if / else
	B8  = "B8"  // local variable declarations
	B9  = "B9"  // assignment, compound assignment, ++ and --
	B10 = "B10" // while, do and for loops; break and continue
	B11 = "B11" // throw new X(...) of a mapped Throwable constructor
	B12 = "B12" // calls to sibling members and mapped methods of other types (Java overload resolution)
	B13 = "B13" // shifts: the distance is masked to 5 (int) or 6 (long) bits, as Java does
	B14 = "B14" // primitive casts; floating to integral saturates through flint.java.internal.primitives (JLS 5.1.3)
	B15 = "B15" // switch statements on integral values, with Java fall-through made explicit
	B16 = "B16" // assert: Java runs without -ea, so an assert statement translates to nothing
	B17 = "B17" // bitwise and boolean logical operators (&, |, ^, ~)
	B18 = "B18" // Objects.requireNonNull and explicit null checks of reference parameters (R8)
	B19 = "B19" // string concatenation of strings and string literals (~)
	B20 = "B20" // integer / and % by a variable: flint.java.internal.division (ArithmeticException, MIN / -1)
	B22 = "B22" // calls through a class reference: R8's null check before the statement, via the shared helper
	B23 = "B23" // a constructor's this(...) and super(...), with R8's file and line for a Throwable's base
	B24 = "B24" // String.length() in UTF-16 units through flint.java.internal.integers.javaLength (R14; R26 for null)
	B25 = "B25" // instanceof on a class reference variable: D's dynamic cast; a pattern binding is declared first
	B26 = "B26" // a field of another object of the class (other.x), with B22's null check unless it is known non-null
	B27 = "B27" // synchronized (this or a class reference) as D's synchronized on the object's monitor
	B28 = "B28" // try, catch of one mapped exception class, finally without jumps; rethrow of a caught exception
	B29 = "B29" // a call on a call's result: the receiver call moves first into a local, with B22's check
	B30 = "B30" // inherited members: methods and fields of the pinned supertypes, through their mapped D symbols
	B31 = "B31" // arrays: a[i] and stores through flint.java.internal.arrays.checkIndex, new T[n], initializers, clone
	B32 = "B32" // a String or array compared with null: `is null` on the D slice (R26)
	B21 = "B21" // String.isEmpty() and String.equals(String) on a String variable (R26 for a null receiver)
	B33 = "B33" // a static final field's constant initializer (JLS 15.29) as a D enum; no floating-point arithmetic
	B34 = "B34" // javac's typed tree (jtree) where the source can't tell: overloads, super.m(), Type.FIELD.m(), upcasts
	// B35 is boxing and unboxing as R5's Nullable!T (unboxing null throws NullPointerException). Only the FIR body
	// passes apply it (ADR-037 Phase B, B4: tools/porter/internal/ir/convert.go); this translator refuses the forms.
	B35 = "B35"
	// B36-B42 are B6's statement forms (ADR-037 Phase B: tools/porter/internal/ir desugar.go, statements.go,
	// order.go). Only the FIR body passes apply them; this translator refuses the forms.
	B36 = "B36" // a null check point that can't be hoisted, made in place: ((x is null) ? throwNullPointerException() : x)
	B37 = "B37" // for-each over an array: foreach (T x; a); a null array iterates no times (R26)
	B38 = "B38" // a label on a loop or switch, with labelled break and continue
	B39 = "B39" // multi-catch: one catch clause per alternative, each with a copy of the block
	B40 = "B40" // switch on a String: D's string switch, String literal labels (R26 for a null selector)
	B41 = "B41" // a switch statement's arrow cases: case groups that never fall through
	B42 = "B42" // switch on an enum whose D type is a D enum
)
