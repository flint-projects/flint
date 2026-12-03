// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

// B2's literal spellings, exported for the FIR printer (ADR-037 Phase B, B8): bodies and declarations print literals
// from javac's constant values through these, one literal printer (compiler-ir.md 8.3).

// SpellInt spells an int or long value: decimal with D-Scanner's digit groups, int.min and long.min by name.
func SpellInt(v int64, long bool) string { return intD(v, long) }

// SpellFloat spells a float or double exactly (the shortest decimal when exact, else hexadecimal).
func SpellFloat(v float64, isFloat bool) string { return floatD(v, isFloat) }

// SpellString spells a Java string's UTF-16 units as a D string literal (each lone surrogate as U+FFFD, R14).
func SpellString(units []uint16) string { return stringD(utf8Of(units)) }

// SpellChar spells a Java char value as a D wchar expression.
func SpellChar(u uint16) string { return charD(u) }

// DName is R19's D name of a Java local or parameter name (`$` becomes `_`, a D keyword takes a trailing
// underscore), for the FIR body passes.
func DName(name string) string { return dName(name) }
