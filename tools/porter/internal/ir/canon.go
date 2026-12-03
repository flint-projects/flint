// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"sort"
	"strconv"
	"strings"
	"unicode/utf8"
)

// The canonical form of flint.fir/1 (compiler-ir.md 1.5). Both the Go compiler and its Flint port write exactly
// these bytes:
//   - UTF-8; object keys sorted by code point; a field equal to its default (false, 0, "", [], {}, absent) omitted;
//   - no whitespace, except in an array named decls, members, symbols or kinds, written "[\n" + elements joined by ",\n"
//     + "\n]", so a diff shows one declaration per line; a file ends with one "\n";
//   - strings escape only '"', '\' and U+0000-U+001F (as \u00xx, lower-case hex); everything else is literal UTF-8;
//   - numbers are decimal integers; no fraction or exponent ever appears.

// lineArrays are the arrays written one element per line.
var lineArrays = map[string]bool{"decls": true, "members": true, "symbols": true, "kinds": true}

// Marshal writes v (a FIR struct, or a pointer to one) in canonical form, with the final newline.
func Marshal(v any) ([]byte, error) {
	var b bytes.Buffer
	if err := writeValue(&b, reflect.ValueOf(v), false); err != nil {
		return nil, err
	}
	b.WriteByte('\n')
	return b.Bytes(), nil
}

func writeValue(b *bytes.Buffer, v reflect.Value, lines bool) error {
	switch v.Kind() {
	case reflect.Ptr, reflect.Interface:
		if v.IsNil() {
			return fmt.Errorf("nil value in a list")
		}
		return writeValue(b, v.Elem(), false)
	case reflect.Struct:
		return writeStruct(b, v)
	case reflect.String:
		return writeString(b, v.String())
	case reflect.Int, reflect.Int64, reflect.Int32:
		b.WriteString(strconv.FormatInt(v.Int(), 10))
	case reflect.Bool:
		b.WriteString(strconv.FormatBool(v.Bool()))
	case reflect.Slice:
		b.WriteByte('[')
		if lines {
			b.WriteByte('\n')
		}
		for i := 0; i < v.Len(); i++ {
			if i > 0 {
				b.WriteByte(',')
				if lines {
					b.WriteByte('\n')
				}
			}
			if err := writeValue(b, v.Index(i), false); err != nil {
				return err
			}
		}
		if lines {
			b.WriteByte('\n')
		}
		b.WriteByte(']')
	case reflect.Map:
		keys := make([]string, 0, v.Len())
		for _, k := range v.MapKeys() {
			keys = append(keys, k.String())
		}
		sort.Strings(keys)
		b.WriteByte('{')
		for i, k := range keys {
			if i > 0 {
				b.WriteByte(',')
			}
			if err := writeString(b, k); err != nil {
				return err
			}
			b.WriteByte(':')
			if err := writeValue(b, v.MapIndex(reflect.ValueOf(k)), false); err != nil {
				return err
			}
		}
		b.WriteByte('}')
	default:
		return fmt.Errorf("no canonical form for %s", v.Kind())
	}
	return nil
}

// structFields are a struct type's JSON field names and indexes, sorted by name.
func structFields(t reflect.Type) []nodeField {
	if t == nodeType {
		return nodeFields
	}
	var out []nodeField
	for i := 0; i < t.NumField(); i++ {
		name, _, _ := strings.Cut(t.Field(i).Tag.Get("json"), ",")
		if name == "" || name == "-" {
			continue
		}
		out = append(out, nodeField{name: name, index: i, kind: t.Field(i).Type.Kind()})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].name < out[j].name })
	return out
}

func writeStruct(b *bytes.Buffer, v reflect.Value) error {
	b.WriteByte('{')
	first := true
	for _, f := range structFields(v.Type()) {
		fv := v.Field(f.index)
		if isDefault(fv) {
			continue
		}
		if !first {
			b.WriteByte(',')
		}
		first = false
		if err := writeString(b, f.name); err != nil {
			return err
		}
		b.WriteByte(':')
		if err := writeValue(b, fv, lineArrays[f.name] && f.kind == reflect.Slice); err != nil {
			return fmt.Errorf("%s: %w", f.name, err)
		}
	}
	b.WriteByte('}')
	return nil
}

func writeString(b *bytes.Buffer, s string) error {
	if !utf8.ValidString(s) {
		return fmt.Errorf("string %q is not valid UTF-8", s)
	}
	b.WriteByte('"')
	for i := 0; i < len(s); i++ {
		c := s[i]
		switch {
		case c == '"' || c == '\\':
			b.WriteByte('\\')
			b.WriteByte(c)
		case c < 0x20:
			fmt.Fprintf(b, "\\u%04x", c)
		default:
			b.WriteByte(c)
		}
	}
	b.WriteByte('"')
	return nil
}

// Unmarshal reads canonical bytes into v (a pointer to a FIR struct). Unknown fields, and any byte that differs
// from the canonical form (key order, whitespace, escapes, a written default), are errors.
func Unmarshal(data []byte, v any) error {
	dec := json.NewDecoder(bytes.NewReader(data))
	dec.DisallowUnknownFields()
	if err := dec.Decode(v); err != nil {
		return err
	}
	again, err := Marshal(v)
	if err != nil {
		return err
	}
	if !bytes.Equal(again, data) {
		return fmt.Errorf("not canonical flint.fir/1 at byte %d", firstDifference(again, data))
	}
	return nil
}

func firstDifference(a, b []byte) int {
	for i := 0; i < len(a) && i < len(b); i++ {
		if a[i] != b[i] {
			return i
		}
	}
	if len(a) < len(b) {
		return len(a)
	}
	return len(b)
}

// File names in a corpus directory.
const (
	HeaderFile = "corpus.json"
	WorldFile  = "world.json"
)

// UnitFile is the file name of a unit.
func UnitFile(name string) string { return name + ".json" }

// WriteDir writes the corpus to dir (corpus.json, world.json, one <unit>.json per unit), creating it.
func WriteDir(c *Corpus, dir string) error {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	write := func(name string, v any) error {
		data, err := Marshal(v)
		if err != nil {
			return fmt.Errorf("%s: %w", name, err)
		}
		return os.WriteFile(filepath.Join(dir, name), data, 0o644)
	}
	if err := write(HeaderFile, &c.Header); err != nil {
		return err
	}
	if err := write(WorldFile, &c.World); err != nil {
		return err
	}
	for _, u := range c.Units {
		if err := write(UnitFile(u.Name), u); err != nil {
			return err
		}
	}
	return nil
}

// ReadDir reads a corpus WriteDir wrote; every file must be canonical, and the directory must hold exactly the
// header's units.
func ReadDir(dir string) (*Corpus, error) {
	c := &Corpus{}
	read := func(name string, v any) error {
		data, err := os.ReadFile(filepath.Join(dir, name))
		if err != nil {
			return err
		}
		if err := Unmarshal(data, v); err != nil {
			return fmt.Errorf("%s: %w", name, err)
		}
		return nil
	}
	if err := read(HeaderFile, &c.Header); err != nil {
		return nil, err
	}
	if err := read(WorldFile, &c.World); err != nil {
		return nil, err
	}
	want := map[string]bool{HeaderFile: true, WorldFile: true}
	for _, name := range c.Header.Units {
		u := &Unit{}
		if err := read(UnitFile(name), u); err != nil {
			return nil, err
		}
		c.Units = append(c.Units, u)
		want[UnitFile(name)] = true
	}
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil, err
	}
	for _, e := range entries {
		if !want[e.Name()] {
			return nil, fmt.Errorf("%s: not a unit of %s", e.Name(), HeaderFile)
		}
	}
	return c, nil
}
