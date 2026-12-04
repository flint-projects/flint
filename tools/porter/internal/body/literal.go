// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import (
	"fmt"
	"math"
	"math/big"
	"strconv"
	"strings"
	"unicode/utf16"
	"unicode/utf8"

	"flint/tools/porter/internal/tables"
)

// B2: Java literals as D spells them, with Java's values. Integral literals are re-spelt from their value (Java's
// octal 017 is 15, D rejects it; Java's 0xFFFFFFFF is the int -1, D's is a uint), floating literals keep their
// exact binary value, char literals are wchar (R14) and strings decode Java's escapes and re-encode as UTF-8, a lone
// surrogate becoming U+FFFD (R14).

// integral parses a Java integral literal: its value as the literal's type (two's complement) and whether it is long.
func integral(text string) (int64, bool, error) {
	t := strings.ReplaceAll(text, "_", "")
	long := strings.HasSuffix(t, "l") || strings.HasSuffix(t, "L")
	if long {
		t = t[:len(t)-1]
	}
	base := 10
	switch {
	case strings.HasPrefix(t, "0x") || strings.HasPrefix(t, "0X"):
		base, t = 16, t[2:]
	case strings.HasPrefix(t, "0b") || strings.HasPrefix(t, "0B"):
		base, t = 2, t[2:]
	case len(t) > 1 && t[0] == '0':
		base, t = 8, t[1:]
	}
	v, ok := new(big.Int).SetString(t, base)
	if !ok {
		return 0, false, fmt.Errorf("bad integral literal %s", text)
	}
	bits := 32
	if long {
		bits = 64
	}
	limit := new(big.Int).Lsh(big.NewInt(1), uint(bits))
	if v.Cmp(limit) >= 0 {
		return 0, false, fmt.Errorf("integral literal %s out of range", text)
	}
	if base == 10 {
		// a decimal literal is at most MAX (2^31 only as the operand of unary minus, handled by the caller)
		if v.Cmp(new(big.Int).Rsh(limit, 1)) > 0 {
			return 0, false, fmt.Errorf("integral literal %s out of range", text)
		}
	}
	u := v.Uint64()
	if long {
		return int64(u), true, nil
	}
	return int64(int32(uint32(u))), false, nil
}

// intD spells an int or long value in D: decimal with D-Scanner's digit groups, int.min and long.min by name.
func intD(v int64, long bool) string {
	if long {
		if v == math.MinInt64 {
			return "long.min"
		}
		return groupDigits(strconv.FormatInt(v, 10)) + "L"
	}
	if v == math.MinInt32 {
		return "int.min"
	}
	return groupDigits(strconv.FormatInt(v, 10))
}

// groupDigits writes a decimal integer's digits in D-Scanner's groups (api/compiler/identifiers.json), as the
// porter's declarations write them.
func groupDigits(text string) string {
	sign := ""
	if strings.HasPrefix(text, "-") {
		sign, text = "-", text[1:]
	}
	return sign + tables.GroupDigits(text)
}

// floating parses a Java floating literal: its value and whether it is a float.
func floating(text string) (float64, bool, error) {
	t := strings.ReplaceAll(text, "_", "")
	isFloat := false
	switch t[len(t)-1] {
	case 'f', 'F':
		isFloat, t = true, t[:len(t)-1]
	case 'd', 'D':
		if !strings.HasPrefix(t, "0x") && !strings.HasPrefix(t, "0X") || strings.ContainsAny(t, "pP") {
			t = t[:len(t)-1]
		}
	}
	if isFloat {
		v, err := strconv.ParseFloat(t, 32)
		return v, true, err
	}
	v, err := strconv.ParseFloat(t, 64)
	return v, false, err
}

// floatD spells a float or double exactly: the shortest decimal when it has at most 15 significant digits (exact
// through any 80-bit intermediate), otherwise a hexadecimal literal.
func floatD(v float64, isFloat bool) string {
	bits := 64
	suffix := ""
	if isFloat {
		bits, suffix = 32, "f"
	}
	switch {
	case math.IsInf(v, 1):
		if isFloat {
			return "float.infinity"
		}
		return "double.infinity"
	case math.IsInf(v, -1):
		if isFloat {
			return "-float.infinity"
		}
		return "-double.infinity"
	case math.IsNaN(v):
		return "double.nan"
	}
	if v != 0 && math.Abs(v) < map[bool]float64{false: 0x1p-1022, true: 0x1p-126}[isFloat] {
		// a subnormal: LDC rejects its decimal literal as not representable; m * 2^min_normal * 2^-mantissa is exact
		sign := ""
		if v < 0 {
			sign = "-"
		}
		if isFloat {
			m := math.Float32bits(float32(v)) & 0x7fffff
			return fmt.Sprintf("(%s%d * 0x1p-126f * 0x1p-23f)", sign, m)
		}
		m := math.Float64bits(v) & 0xfffffffffffff
		return fmt.Sprintf("(%s%d * 0x1p-1022 * 0x1p-52)", sign, m)
	}
	s := strconv.FormatFloat(v, 'g', -1, bits)
	digits := strings.TrimLeft(strings.Split(strings.Split(s, "e")[0], "-")[0], "0.")
	digits = strings.ReplaceAll(digits, ".", "")
	if len(digits) <= 15 {
		if !strings.ContainsAny(s, ".e") {
			s += ".0"
		} else if strings.Contains(s, "e") && !strings.Contains(strings.Split(s, "e")[0], ".") {
			parts := strings.SplitN(s, "e", 2)
			s = parts[0] + ".0e" + parts[1]
		}
		return s + suffix
	}
	h := strconv.FormatFloat(v, 'x', -1, bits)
	return h + suffix
}

// javaString decodes a Java string literal's body (without quotes) to its UTF-16 code units.
func javaString(body string) ([]uint16, error) {
	var units []uint16
	for i := 0; i < len(body); {
		c := body[i]
		if c != '\\' {
			r, size := utf8.DecodeRuneInString(body[i:])
			if r == utf8.RuneError && size == 1 {
				return nil, fmt.Errorf("invalid UTF-8 in a string literal")
			}
			units = append(units, utf16.Encode([]rune{r})...)
			i += size
			continue
		}
		if i+1 >= len(body) {
			return nil, fmt.Errorf("dangling escape")
		}
		e := body[i+1]
		i += 2
		switch e {
		case 'b':
			units = append(units, '\b')
		case 't':
			units = append(units, '\t')
		case 'n':
			units = append(units, '\n')
		case 'f':
			units = append(units, '\f')
		case 'r':
			units = append(units, '\r')
		case 's':
			units = append(units, ' ')
		case '"', '\'', '\\':
			units = append(units, uint16(e))
		case 'u':
			for i < len(body) && body[i] == 'u' {
				i++
			}
			if i+4 > len(body) {
				return nil, fmt.Errorf("short \\u escape")
			}
			v, err := strconv.ParseUint(body[i:i+4], 16, 16)
			if err != nil {
				return nil, err
			}
			units = append(units, uint16(v))
			i += 4
		default:
			if e < '0' || e > '7' {
				return nil, fmt.Errorf("unknown escape \\%c", e)
			}
			// octal: up to three digits, at most \377
			j := i - 1
			end := j + 1
			max := 2
			if e <= '3' {
				max = 3
			}
			for end < len(body) && end-j < max && body[end] >= '0' && body[end] <= '7' {
				end++
			}
			v, _ := strconv.ParseUint(body[j:end], 8, 16)
			units = append(units, uint16(v))
			i = end
		}
	}
	return units, nil
}

// utf8Of encodes UTF-16 code units as UTF-8, each lone surrogate as U+FFFD (R14).
func utf8Of(units []uint16) string {
	return string(utf16.Decode(units))
}

// stringD spells a D string literal for UTF-8 text: printable ASCII as is, the rest as escapes.
func stringD(s string) string {
	var b strings.Builder
	b.WriteByte('"')
	for _, r := range s {
		switch {
		case r == '"' || r == '\\':
			b.WriteByte('\\')
			b.WriteRune(r)
		case r == '\n':
			b.WriteString(`\n`)
		case r == '\t':
			b.WriteString(`\t`)
		case r == '\r':
			b.WriteString(`\r`)
		case r >= 0x20 && r < 0x7f:
			b.WriteRune(r)
		case r < 0x80:
			fmt.Fprintf(&b, `\x%02X`, r)
		case r <= 0xffff:
			fmt.Fprintf(&b, `\u%04X`, r)
		default:
			fmt.Fprintf(&b, `\U%08X`, r)
		}
	}
	b.WriteByte('"')
	return b.String()
}

// charD spells a Java char value as a D wchar expression.
func charD(u uint16) string {
	switch {
	case u == '\'' || u == '\\':
		return `wchar('\` + string(rune(u)) + `')`
	case u >= 0x20 && u < 0x7f:
		return "wchar('" + string(rune(u)) + "')"
	}
	return fmt.Sprintf("wchar(0x%04X)", u)
}
