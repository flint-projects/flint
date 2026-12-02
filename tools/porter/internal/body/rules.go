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
	B14 = "B14" // primitive casts; floating to integral (Java saturates, JLS 5.1.3) is refused until Flint has a helper
	B15 = "B15" // switch statements on integral values, with Java fall-through made explicit
	B16 = "B16" // assert: Java runs without -ea, so an assert statement translates to nothing
	B17 = "B17" // bitwise and boolean logical operators (&, |, ^, ~)
	B18 = "B18" // Objects.requireNonNull and explicit null checks of reference parameters (R8)
	B19 = "B19" // string concatenation of strings and string literals (~)
	B20 = "B20" // integer / and % by a variable: refused until Flint has a helper (ArithmeticException, MIN / -1)
	B21 = "B21" // String.isEmpty() and String.equals(String) on a String variable (R26 for a null receiver)
)
