// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package py

import (
	"fmt"
	"sort"
	"strconv"
	"strings"
	"unicode/utf8"
)

// Dict is a Python dict: insertion-ordered string keys.
type Dict struct {
	keys   []string
	values map[string]any
}

// NewDict is an empty Dict.
func NewDict() *Dict { return &Dict{values: map[string]any{}} }

// Set stores a value; a new key goes last, an existing key keeps its place.
func (d *Dict) Set(key string, value any) *Dict {
	if _, ok := d.values[key]; !ok {
		d.keys = append(d.keys, key)
	}
	d.values[key] = value
	return d
}

// Get returns the value of a key.
func (d *Dict) Get(key string) (any, bool) {
	v, ok := d.values[key]
	return v, ok
}

// Keys in insertion order.
func (d *Dict) Keys() []string { return d.keys }

// Len is the number of keys.
func (d *Dict) Len() int { return len(d.keys) }

// Counter is collections.Counter over strings: insertion-ordered counts.
type Counter struct {
	keys   []string
	counts map[string]int
}

// NewCounter is an empty Counter.
func NewCounter() *Counter { return &Counter{counts: map[string]int{}} }

// Add adds n to a key's count, inserting it at the end when new.
func (c *Counter) Add(key string, n int) {
	if _, ok := c.counts[key]; !ok {
		c.keys = append(c.keys, key)
	}
	c.counts[key] += n
}

// Get is a key's count (0 when absent).
func (c *Counter) Get(key string) int { return c.counts[key] }

// Total is sum(counter.values()).
func (c *Counter) Total() int {
	t := 0
	for _, k := range c.keys {
		t += c.counts[k]
	}
	return t
}

// Dict is dict(counter): every key in insertion order.
func (c *Counter) Dict() *Dict {
	d := NewDict()
	for _, k := range c.keys {
		d.Set(k, c.counts[k])
	}
	return d
}

// MostCommon is dict(counter.most_common(n)); n < 0 keeps every key. Equal counts keep insertion order.
func (c *Counter) MostCommon(n int) *Dict {
	keys := append([]string(nil), c.keys...)
	sort.SliceStable(keys, func(i, j int) bool { return c.counts[keys[i]] > c.counts[keys[j]] })
	if n >= 0 && len(keys) > n {
		keys = keys[:n]
	}
	d := NewDict()
	for _, k := range keys {
		d.Set(k, c.counts[k])
	}
	return d
}

// Dumps is json.dumps(value, indent=indent, sort_keys=sortKeys) with Python's defaults (ensure_ascii, ', ' and
// ': ' separators without an indent, ',' and ': ' with one). indent < 0 means None; compact selects the
// separators (',', ':'). Values: *Dict, map[string]any, []any, []string, string, int, bool, nil, float64.
func Dumps(value any, indent int, sortKeys bool, compact bool) string {
	var b strings.Builder
	e := encoder{b: &b, indent: indent, sortKeys: sortKeys, compact: compact}
	e.value(value, 0)
	return b.String()
}

type encoder struct {
	b        *strings.Builder
	indent   int
	sortKeys bool
	compact  bool
}

func (e *encoder) newline(level int) {
	e.b.WriteByte('\n')
	e.b.WriteString(strings.Repeat(" ", e.indent*level))
}

func (e *encoder) itemSeparator() string {
	if e.compact || e.indent >= 0 {
		return ","
	}
	return ", "
}

func (e *encoder) keySeparator() string {
	if e.compact {
		return ":"
	}
	return ": "
}

func (e *encoder) object(keys []string, get func(string) any, level int) {
	if len(keys) == 0 {
		e.b.WriteString("{}")
		return
	}
	if e.sortKeys {
		keys = append([]string(nil), keys...)
		sort.Strings(keys)
	}
	e.b.WriteByte('{')
	for i, k := range keys {
		if i > 0 {
			e.b.WriteString(e.itemSeparator())
		}
		if e.indent >= 0 {
			e.newline(level + 1)
		}
		e.b.WriteString(Quote(k))
		e.b.WriteString(e.keySeparator())
		e.value(get(k), level+1)
	}
	if e.indent >= 0 {
		e.newline(level)
	}
	e.b.WriteByte('}')
}

func (e *encoder) array(n int, get func(int) any, level int) {
	if n == 0 {
		e.b.WriteString("[]")
		return
	}
	e.b.WriteByte('[')
	for i := 0; i < n; i++ {
		if i > 0 {
			e.b.WriteString(e.itemSeparator())
		}
		if e.indent >= 0 {
			e.newline(level + 1)
		}
		e.value(get(i), level+1)
	}
	if e.indent >= 0 {
		e.newline(level)
	}
	e.b.WriteByte(']')
}

func (e *encoder) value(v any, level int) {
	switch x := v.(type) {
	case nil:
		e.b.WriteString("null")
	case bool:
		if x {
			e.b.WriteString("true")
		} else {
			e.b.WriteString("false")
		}
	case int:
		e.b.WriteString(strconv.Itoa(x))
	case float64:
		e.b.WriteString(FloatRepr(x))
	case string:
		e.b.WriteString(Quote(x))
	case *Dict:
		e.object(x.keys, func(k string) any { return x.values[k] }, level)
	case map[string]any:
		keys := make([]string, 0, len(x))
		for k := range x {
			keys = append(keys, k)
		}
		sort.Strings(keys)
		e.object(keys, func(k string) any { return x[k] }, level)
	case []any:
		e.array(len(x), func(i int) any { return x[i] }, level)
	case []string:
		e.array(len(x), func(i int) any { return x[i] }, level)
	default:
		panic(fmt.Sprintf("py.Dumps: unsupported %T", v))
	}
}

// FloatRepr is repr(float) for the finite values the reports hold.
func FloatRepr(f float64) string {
	s := strconv.FormatFloat(f, 'g', -1, 64)
	if !strings.ContainsAny(s, ".eEn") {
		s += ".0"
	}
	return s
}

// Quote is json.dumps(str) with ensure_ascii.
func Quote(s string) string {
	var b strings.Builder
	b.WriteByte('"')
	for _, r := range s {
		switch r {
		case '"':
			b.WriteString(`\"`)
		case '\\':
			b.WriteString(`\\`)
		case '\n':
			b.WriteString(`\n`)
		case '\r':
			b.WriteString(`\r`)
		case '\t':
			b.WriteString(`\t`)
		case '\b':
			b.WriteString(`\b`)
		case '\f':
			b.WriteString(`\f`)
		default:
			if r >= 0x20 && r <= 0x7e {
				b.WriteRune(r)
			} else if r > 0xffff {
				r -= 0x10000
				fmt.Fprintf(&b, `\u%04x\u%04x`, 0xd800+(r>>10), 0xdc00+(r&0x3ff))
			} else {
				if r == utf8.RuneError {
					r = 0xfffd
				}
				fmt.Fprintf(&b, `\u%04x`, r)
			}
		}
	}
	b.WriteByte('"')
	return b.String()
}
