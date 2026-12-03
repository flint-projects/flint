"""The porter gate's result cache through `flint-porter gate-cache` (tools/porter/internal/porter/gate_cache.go): a
reused describe probe prints the bytes the compiler printed, and a change to the module, the compiler or the
symbols runs the compiler again (coordinator, 2026-12-03)."""
from pathlib import Path
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import porter_gate  # noqa: E402


def compilers():
    return [c for c in ('dmd', 'ldc2') if shutil.which(c)]


@unittest.skipUnless(compilers(), 'no D compiler on PATH')
class GateCacheTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        try:
            porter_gate.build_porter()
        except porter_gate.EnvironmentProblem as problem:
            raise unittest.SkipTest(str(problem))

    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        base = Path(self.directory.name)
        self.cache = base / 'cache'
        self.root = base / 'source'
        self.module = self.root / 'flint' / 'cachetest.d'
        self.module.parent.mkdir(parents=True)
        self.module.write_text('module flint.cachetest;\n\nstruct Thing\n{\n    int value;\n}\n')

    def tearDown(self):
        self.directory.cleanup()

    def describe(self, compiler, *symbols):
        args = [str(porter_gate.PORTER), 'gate-cache', 'describe', '--result-cache', str(self.cache),
                '--compiler', compiler, '--root', str(self.root)]
        for symbol in symbols or ('flint.cachetest.Thing',):
            args += ['--symbol', symbol]
        done = subprocess.run(args, cwd=porter_gate.ROOT, capture_output=True, text=True, check=False)
        self.assertIn(done.returncode, (0, 1), done.stderr)
        return done.stdout, json.loads(done.stdout)

    def test_a_hit_prints_the_same_bytes(self):
        compiler = compilers()[0]
        first_text, first = self.describe(compiler)
        self.assertEqual((first['run'], first['reused']), (1, 0))
        self.assertIn('value', json.dumps(first['described']))
        again_text, again = self.describe(compiler)
        self.assertEqual((again['run'], again['reused']), (0, 1))
        self.assertEqual(again_text.replace('"reused": 1', '').replace('"run": 0', ''),
                         first_text.replace('"reused": 0', '').replace('"run": 1', ''))
        self.assertEqual(again['described'], first['described'])

    def test_any_input_change_misses(self):
        compiler = compilers()[0]
        _, first = self.describe(compiler)
        self.module.write_text('module flint.cachetest;\n\nstruct Thing\n{\n    long value;\n}\n')
        _, edited = self.describe(compiler)
        self.assertEqual((edited['run'], edited['reused']), (1, 0))
        self.assertNotEqual(edited['described'], first['described'])
        (self.root / 'flint' / 'other.d').write_text('module flint.other;\n')  # a new file in the root
        _, added = self.describe(compiler)
        self.assertEqual((added['run'], added['reused']), (1, 0))
        self.assertEqual(added['described'], edited['described'])
        _, symbols = self.describe(compiler, 'flint.cachetest.Thing', 'flint.other')
        self.assertEqual((symbols['run'], symbols['reused']), (1, 0))
        if len(compilers()) > 1:
            _, other = self.describe(compilers()[1])
            self.assertEqual((other['run'], other['reused']), (1, 0))

    def test_a_failing_probe_is_replayed_with_its_error(self):
        compiler = compilers()[0]
        self.module.write_text('module flint.cachetest;\n\nstruct Thing\n{\n    Missing value;\n}\n')
        _, first = self.describe(compiler)
        _, again = self.describe(compiler)
        self.assertEqual((first['run'], again['reused']), (1, 1))
        self.assertIn('Missing', first['error'])
        # The error names each run's own probe file: the reused one is the recorded error with this run's path.
        scratch = re.compile(r'flint-porter-gate-cache-\d+')
        self.assertEqual(len(set(scratch.findall(first['error']))), 1)
        self.assertNotEqual(scratch.findall(again['error']), scratch.findall(first['error']))
        self.assertEqual(scratch.sub('SCRATCH', again['error']), scratch.sub('SCRATCH', first['error']))

    def test_prune_keeps_the_newest_within_the_limit(self):
        self.describe(compilers()[0])
        done = subprocess.run([str(porter_gate.PORTER), 'gate-cache', 'prune', '--result-cache', str(self.cache)],
                              cwd=porter_gate.ROOT, capture_output=True, text=True, check=True)
        self.assertGreater(json.loads(done.stdout)['kept'], 0)
        entries = list(self.cache.rglob('*.json.gz'))
        self.assertEqual(len(entries), 1)
        old = entries[0].stat().st_mtime - 30 * 24 * 3600
        os.utime(entries[0], (old, old))
        done = subprocess.run([str(porter_gate.PORTER), 'gate-cache', 'prune', '--result-cache', str(self.cache)],
                              cwd=porter_gate.ROOT, capture_output=True, text=True, check=True)
        self.assertEqual(json.loads(done.stdout)['kept'], 0)
        self.assertFalse(list(self.cache.rglob('*.json.gz')))


if __name__ == '__main__':
    unittest.main()
