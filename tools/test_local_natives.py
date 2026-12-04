#!/usr/bin/env python3
"""tools/local_natives.py: apply records exactly what the emit changed, revert restores it and refuses later edits."""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import local_natives  # noqa: E402

BLOCK = '\n// BEGIN FLINT NATIVE\nversions "FlintNativeOpenssl" platform="linux-x86_64"\n// END FLINT NATIVE\n'


def emit_into(*recipes):
    def emit(root):
        for recipe in recipes:
            path = root / recipe
            path.write_text(path.read_text().rstrip() + '\n' + BLOCK)
    return emit


class LocalNativesTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        for recipe, text in {'framework/java-security/dub.sdl': 'name "java-security"\n',
                             'framework/java-security/bench/baseline/dub.sdl': 'name "b"\n',
                             'framework/java/dub.sdl': 'name "java"\n',
                             '.flint/ignored/dub.sdl': 'name "hidden"\n'}.items():
            (self.root / recipe).parent.mkdir(parents=True, exist_ok=True)
            (self.root / recipe).write_text(text)
        self.log = open('/dev/null', 'w')
        self.addCleanup(self.log.close)
        self.addCleanup(self.temp.cleanup)

    def text(self, recipe):
        return (self.root / recipe).read_text()

    def test_apply_then_revert_restores_only_what_changed(self):
        changed = local_natives.apply(self.root, 'linux-x86_64-glibc', self.log,
                                      emit_into('framework/java-security/dub.sdl',
                                                'framework/java-security/bench/baseline/dub.sdl'))
        self.assertEqual(changed, ['framework/java-security/bench/baseline/dub.sdl', 'framework/java-security/dub.sdl'])
        self.assertIn(local_natives.MARKER, self.text('framework/java-security/dub.sdl'))
        self.assertEqual(set(local_natives.status(self.root)['recipes'].values()), {'applied'})
        # An unrelated recipe edited while the blocks are applied is not touched by revert.
        (self.root / 'framework/java/dub.sdl').write_text('name "java"\ndependency "flint:conc" version="*"\n')
        local_natives.revert(self.root, self.log)
        self.assertEqual(self.text('framework/java-security/dub.sdl'), 'name "java-security"\n')
        self.assertEqual(self.text('framework/java-security/bench/baseline/dub.sdl'), 'name "b"\n')
        self.assertIn('flint:conc', self.text('framework/java/dub.sdl'))
        self.assertFalse((self.root / local_natives.STATE_DIR).exists())

    def test_reapply_keeps_the_first_original(self):
        emit = emit_into('framework/java-security/dub.sdl')
        local_natives.apply(self.root, 'linux-x86_64-glibc', self.log, emit)
        local_natives.apply(self.root, 'linux-x86_64-glibc', self.log, lambda root: None)
        local_natives.revert(self.root, self.log)
        self.assertEqual(self.text('framework/java-security/dub.sdl'), 'name "java-security"\n')

    def test_revert_refuses_a_recipe_edited_since_apply(self):
        local_natives.apply(self.root, 'linux-x86_64-glibc', self.log, emit_into('framework/java-security/dub.sdl'))
        edited = self.text('framework/java-security/dub.sdl') + 'dependency "flint:conc" version="*"\n'
        (self.root / 'framework/java-security/dub.sdl').write_text(edited)
        with self.assertRaises(SystemExit):
            local_natives.revert(self.root, self.log)
        self.assertEqual(self.text('framework/java-security/dub.sdl'), edited)
        self.assertEqual(local_natives.status(self.root)['recipes'], {'framework/java-security/dub.sdl': 'edited'})

    def test_status_names_blocks_it_did_not_apply(self):
        (self.root / 'framework/java/dub.sdl').write_text('name "java"\n' + BLOCK)
        self.assertEqual(local_natives.status(self.root)['blocks_not_applied_here'], ['framework/java/dub.sdl'])


class FlagsTest(unittest.TestCase):
    def test_block_flags_reads_the_closures_blocks_once_each(self):
        blocks = {'framework/java-security/dub.sdl': '\n// BEGIN FLINT NATIVE\nversions "FlintNativeOpenssl" '
                  'platform="linux-x86_64"\nlflags "/i/libssl.a" platform="linux-x86_64"\nlflags "-lm" '
                  'platform="linux-x86_64"\n// END FLINT NATIVE\n',
                  'packages/conc/dub.sdl': '\n// BEGIN FLINT NATIVE\nversions "FlintNativeLibyaml" '
                  'platform="linux-x86_64"\nlflags "/i/libyaml.a" platform="linux-x86_64"\nlflags "-lm" '
                  'platform="linux-x86_64"\n// END FLINT NATIVE\n',
                  'framework/other/dub.sdl': '\nversions "FlintNativeCurl" platform="linux-x86_64"\n'}
        got = local_natives.block_flags(blocks, ['framework/java-security/dub.sdl', 'packages/conc/dub.sdl',
                                                 'framework/java/dub.sdl'])
        self.assertEqual(got, {'versions': ['FlintNativeOpenssl', 'FlintNativeLibyaml'],
                               'lflags': ['/i/libssl.a', '-lm', '/i/libyaml.a']})


if __name__ == '__main__':
    unittest.main()
