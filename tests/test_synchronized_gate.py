"""The D synchronized gate (FLINT-E0539, tools/check_synchronized.py).

Run: `python3 -m unittest tests.test_synchronized_gate`.
"""
import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
import check_synchronized as gate  # noqa: E402

SOURCE = '''module flint.demo;

@safe:

/// The registry; `synchronized` in this comment is not a block.
final class Registry
{
    private int[string] table;

    void put(string key, int value)
    {
        synchronized (this)
            table[key] = value;
    }

    int get(string key)
    {
        auto text = "synchronized (this) in a string is not a block";
        synchronized (this)
        {
            if (auto found = key in table)
                return *found;
        }
        synchronized (this)
            return 0;
    }
}
'''


class SynchronizedGateTests(unittest.TestCase):
    def tree(self, temporary, allowlist):
        root = Path(temporary)
        (root / 'dub.sdl').write_text('name "flint"\nsubPackage "framework/demo"\nsubPackage "packages/conc"\n'
                                      'subPackage "packages/engine-demo"\n')
        for directory, name in (('framework/demo', 'demo'), ('packages/conc', 'conc'),
                                ('packages/engine-demo', 'engine-demo')):
            (root / directory / 'source/flint').mkdir(parents=True)
            (root / directory / 'dub.sdl').write_text(f'name "{name}"\n')
        (root / 'framework/demo/source/flint/demo.d').write_text(SOURCE)
        # Outside the gate's scope: a core package's synchronized needs no row.
        (root / 'packages/conc/source/flint/conc.d').write_text('module flint.conc;\nvoid f()\n{\n    synchronized\n'
                                                               '    {\n    }\n}\n')
        (root / 'policy').mkdir()
        (root / gate.ALLOWLIST).write_text(json.dumps(allowlist))
        return root

    def rows(self, reason='an associative-array read or write'):
        return [{'package': 'demo', 'file': 'flint/demo.d', 'function': 'put', 'reason': reason},
                {'package': 'demo', 'file': 'flint/demo.d', 'function': 'get', 'reason': reason},
                {'package': 'demo', 'file': 'flint/demo.d', 'function': 'get', 'reason': reason}]

    def test_reviewed_blocks_pass_and_comments_strings_and_core_packages_are_ignored(self):
        with tempfile.TemporaryDirectory() as temporary:
            result = gate.check(self.tree(temporary, {'reviewed': self.rows(), 'grandfathered': []}))
            self.assertTrue(result.ok, result.lines())
            self.assertEqual(result.blocks, 3)

    def test_an_unlisted_block_fails_with_its_line_and_function(self):
        with tempfile.TemporaryDirectory() as temporary:
            result = gate.check(self.tree(temporary, {'reviewed': self.rows()[:2], 'grandfathered': []}))
            self.assertFalse(result.ok)
            self.assertEqual(len(result.findings), 1)
            where, message = result.findings[0]
            self.assertEqual(where, 'framework/demo/source/flint/demo.d:24')
            self.assertIn('D synchronized in get() of demo', message)
            self.assertIn(gate.CODE, result.lines()[0])

    def test_a_stale_row_fails(self):
        with tempfile.TemporaryDirectory() as temporary:
            rows = self.rows() + [{'package': 'demo', 'file': 'flint/demo.d', 'function': 'gone', 'reason': 'x'}]
            result = gate.check(self.tree(temporary, {'reviewed': rows, 'grandfathered': []}))
            self.assertEqual([m for _, m in result.findings],
                             ["reviewed row ('demo', 'flint/demo.d', 'gone') names a block that no longer exists: "
                              'remove it'])

    def test_reasons_are_required_and_sections_keep_their_meaning(self):
        with tempfile.TemporaryDirectory() as temporary:
            rows = self.rows()
            rows[0] = dict(rows[0], reason='')
            rows[1] = dict(rows[1], reason=gate.NOT_AUDITED)
            grandfathered = [dict(rows[2], reason='audited after all')]
            result = gate.check(self.tree(temporary, {'reviewed': rows[:2], 'grandfathered': grandfathered}))
            messages = ' | '.join(m for _, m in result.findings)
            self.assertIn('has no reason', messages)
            self.assertIn(f'says "{gate.NOT_AUDITED}"', messages)
            self.assertIn('has a reason: move it to reviewed', messages)
            self.assertIn('is both reviewed and grandfathered', messages)

    def test_grandfathered_rows_pass_and_the_section_only_shrinks(self):
        with tempfile.TemporaryDirectory() as temporary:
            rows = [dict(row, reason=gate.NOT_AUDITED) for row in self.rows()]
            cap = gate.GRANDFATHER_CAP
            try:
                gate.GRANDFATHER_CAP = 3
                result = gate.check(self.tree(temporary, {'reviewed': [], 'grandfathered': rows}))
                self.assertTrue(result.ok, result.lines())
                self.assertEqual(result.grandfathered, 3)
                gate.GRANDFATHER_CAP = 2
                result = gate.check(self.tree(tempfile.mkdtemp(dir=temporary),
                                              {'reviewed': [], 'grandfathered': rows}))
            finally:
                gate.GRANDFATHER_CAP = cap
            self.assertIn('only shrinks', result.lines()[0])

    def test_the_checked_in_allowlist_matches_this_tree(self):
        result = gate.check(ROOT)
        self.assertTrue(result.ok, '\n'.join(result.lines()))
        self.assertLessEqual(result.grandfathered, gate.GRANDFATHER_CAP)


if __name__ == '__main__':
    unittest.main()
