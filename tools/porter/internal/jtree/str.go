// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package jtree

import (
	"fmt"
	"strconv"
	"unicode/utf16"
	"unicode/utf8"
)

// Str is a Java string as jtree writes it: a JSON string of \u escapes (the files are ASCII). A Java string is UTF-16
// and may hold a lone surrogate, which Go's JSON decoder replaces with U+FFFD; Str keeps it, as WTF-8 (a surrogate's
// three-byte generalized UTF-8 form), so UTF16 gives back javac's exact units.
type Str string

// UnmarshalJSON decodes a JSON string, keeping lone surrogates.
func (s *Str) UnmarshalJSON(data []byte) error {
	if len(data) < 2 || data[0] != '"' || data[len(data)-1] != '"' {
		return fmt.Errorf("jtree: a string constant must be a JSON string, not %s", data)
	}
	in := data[1 : len(data)-1]
	out := make([]byte, 0, len(in))
	for i := 0; i < len(in); i++ {
		c := in[i]
		if c != '\\' {
			out = append(out, c)
			continue
		}
		if i+1 >= len(in) {
			return fmt.Errorf("jtree: a string ends in a backslash")
		}
		i++
		switch in[i] {
		case '"', '\\', '/':
			out = append(out, in[i])
		case 'b':
			out = append(out, '\b')
		case 'f':
			out = append(out, '\f')
		case 'n':
			out = append(out, '\n')
		case 'r':
			out = append(out, '\r')
		case 't':
			out = append(out, '\t')
		case 'u':
			u, err := hex4(in, i+1)
			if err != nil {
				return err
			}
			i += 4
			if utf16.IsSurrogate(rune(u)) && u < 0xdc00 && i+6 < len(in) && in[i+1] == '\\' && in[i+2] == 'u' {
				if lo, err := hex4(in, i+3); err == nil && lo >= 0xdc00 && lo <= 0xdfff {
					out = utf8.AppendRune(out, utf16.DecodeRune(rune(u), rune(lo)))
					i += 6
					continue
				}
			}
			out = appendWTF8(out, u)
		default:
			return fmt.Errorf("jtree: bad escape \\%c", in[i])
		}
	}
	*s = Str(out)
	return nil
}

func hex4(b []byte, at int) (uint16, error) {
	if at+4 > len(b) {
		return 0, fmt.Errorf("jtree: short \\u escape")
	}
	v, err := strconv.ParseUint(string(b[at:at+4]), 16, 16)
	if err != nil {
		return 0, fmt.Errorf("jtree: bad \\u escape %q", b[at:at+4])
	}
	return uint16(v), nil
}

// appendWTF8 appends one UTF-16 unit that isn't half of a pair: a surrogate as its three-byte generalized UTF-8.
func appendWTF8(out []byte, u uint16) []byte {
	if !utf16.IsSurrogate(rune(u)) {
		return utf8.AppendRune(out, rune(u))
	}
	return append(out, 0xe0|byte(u>>12), 0x80|byte(u>>6)&0x3f, 0x80|byte(u)&0x3f)
}

// UTF16 is the string's UTF-16 units, lone surrogates included.
func (s Str) UTF16() []uint16 {
	var out []uint16
	for i := 0; i < len(s); {
		if i+2 < len(s) && s[i] == 0xed && s[i+1] >= 0xa0 && s[i+1] <= 0xbf && s[i+2]&0xc0 == 0x80 {
			out = append(out, uint16(s[i]&0x0f)<<12|uint16(s[i+1]&0x3f)<<6|uint16(s[i+2]&0x3f))
			i += 3
			continue
		}
		r, n := utf8.DecodeRuneInString(string(s[i:]))
		if r1, r2 := utf16.EncodeRune(r); r1 != utf8.RuneError {
			out = append(out, uint16(r1), uint16(r2))
		} else {
			out = append(out, uint16(r))
		}
		i += n
	}
	return out
}
