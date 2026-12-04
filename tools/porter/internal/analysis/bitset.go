// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package analysis

import "math/bits"

// bitset is a fixed-size set of small integers.
type bitset []uint64

func newBitset(n int) bitset { return make(bitset, (n+63)/64) }

func (b bitset) set(i int) { b[i>>6] |= 1 << uint(i&63) }

func (b bitset) has(i int) bool { return i>>6 < len(b) && b[i>>6]&(1<<uint(i&63)) != 0 }

// or adds o's members; it reports whether b grew.
func (b bitset) or(o bitset) bool {
	grew := false
	for i := range o {
		if i >= len(b) {
			break
		}
		if n := b[i] | o[i]; n != b[i] {
			b[i] = n
			grew = true
		}
	}
	return grew
}

func (b bitset) count() int {
	n := 0
	for _, w := range b {
		n += bits.OnesCount64(w)
	}
	return n
}

// each visits the members in increasing order.
func (b bitset) each(f func(int)) {
	for i, w := range b {
		for w != 0 {
			t := bits.TrailingZeros64(w)
			f(i<<6 + t)
			w &= w - 1
		}
	}
}
