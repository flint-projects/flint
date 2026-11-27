#!/usr/bin/env python3
"""Tests for the Throwable.next gate (FLINT-E0538)."""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import check_throwable_next as gate  # noqa: E402

GETTER = '    @property inout(Throwable) next() @trusted inout return scope pure nothrow @nogc\n'


class ThrowableNextGateTests(unittest.TestCase):
    def test_shadow_deprecates_only_the_getter(self):
        with tempfile.TemporaryDirectory() as temporary:
            druntime = Path(temporary) / 'druntime'
            druntime.mkdir()
            setter = '    @property void next(Throwable tail) @trusted scope pure nothrow @nogc\n'
            (druntime / 'object.d').write_text('class Throwable\n{\n' + GETTER + setter + '}\n')
            shadow = Path(temporary) / 'shadow'
            gate.write_shadow(druntime, shadow)
            text = (shadow / 'object.d').read_text()
            self.assertIn(f'deprecated("{gate.TAG}") @property inout(Throwable) next()', text)
            self.assertIn(setter, text)
            self.assertNotIn('deprecated("' + gate.TAG + '") @property void next', text)

    def test_shadow_fails_closed_when_druntime_changes(self):
        with tempfile.TemporaryDirectory() as temporary:
            druntime = Path(temporary) / 'druntime'
            druntime.mkdir()
            (druntime / 'object.d').write_text('class Throwable\n{\n    Throwable next;\n}\n')
            with self.assertRaises(gate.monitor.GateError):
                gate.write_shadow(druntime, Path(temporary) / 'shadow')

    def test_only_library_sources_that_read_next_near_a_throwable_are_candidates(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)

            def source(relative, text):
                path = root / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(text)
                return path

            walker = source('framework/a/source/flint/a.d', 'void f(Throwable e) { auto n = e.next; }')
            iterator = source('framework/b/source/flint/b.d', 'void g(R r) { r.next(); auto x = r.next; }')
            test = source('framework/a/tests/a_test.d', 'void t(Throwable e) { auto n = e.next; }')
            probe = source('framework/a/closure/p.d', 'void p(Exception e) { auto n = e.next; }')
            comment = source('framework/c/source/flint/c.d', '// e.next of a Throwable\nvoid h() {}')
            exempt = source(gate.EXEMPT[0], 'void k(Throwable e) { auto n = e.next; }')
            chosen = gate.candidates(root, [walker, iterator, test, probe, comment, exempt])
            self.assertEqual(set(chosen), {walker})

    def test_suppressions_need_a_reason(self):
        path = Path('x.d')
        allowed, problems = gate.suppressions(path, 'auto n = e.next; // flint: allow-throwable-next (checks druntime)\n'
                                                    '// flint: allow-throwable-next (above)\nauto m = e.next;\n'
                                                    'auto o = e.next; // flint: allow-throwable-next\n')
        self.assertEqual(allowed, {1: (1, 'checks druntime'), 3: (2, 'above')})
        self.assertEqual([(p, n) for p, n, _ in problems], [(path, 4)])


if __name__ == '__main__':
    unittest.main()
