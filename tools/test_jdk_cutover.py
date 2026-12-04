"""Tests for tools/jdk_cutover.py: a compiled package's sources are the compiler's output, byte for byte."""
import contextlib
import io
import json
import os
import tempfile
import unittest
from unittest.mock import patch

import jdk_cutover


def module_text(name, imports=()):
    return 'module %s;\n\n%s\n@safe:\n\nclass X {}\n' % (name, ''.join('import %s : X;\n' % i for i in imports))


class CutoverTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.root = self.temporary.name
        self.tree = os.path.join(self.root, 'tree')
        self.modules = []
        os.makedirs(os.path.join(self.root, 'policy'))
        self.framework = {'leaf': {'dependencies': []}, 'other': {'dependencies': []}}
        self.policy = {'leaf': {'types': ['java.util.A']}}
        self.add('java.util.A', 'flint.jdk.java.util.a')
        self.add('java.util.B', 'flint.jdk.java.util.b')
        self.patch = patch.object(jdk_cutover, 'ROOT', self.root)
        self.patch.start()

    def tearDown(self):
        self.patch.stop()
        self.temporary.cleanup()

    def add(self, java, module, imports=()):
        rel = 'packages/core/source/' + module.replace('.', '/') + '.d'
        os.makedirs(os.path.dirname(os.path.join(self.tree, rel)), exist_ok=True)
        with open(os.path.join(self.tree, rel), 'w', encoding='utf-8') as f:
            f.write(module_text(module, imports))
        self.modules = [m for m in self.modules if m['java'] != java]
        self.modules.append({'module': module, 'java': java, 'path': rel})

    def save(self):
        with open(os.path.join(self.tree, 'census.json'), 'w', encoding='utf-8') as f:
            json.dump({'prefix': 'flint.jdk', 'modules': {'list': self.modules},
                       'types': {'refusedTypes': {'java.util.R': 'a Java record'}}}, f)
        with open(os.path.join(self.root, 'policy', 'compiled-packages.json'), 'w', encoding='utf-8') as f:
            json.dump({'schema': jdk_cutover.SCHEMA, 'packages': self.policy}, f)
        with open(os.path.join(self.root, 'policy', 'framework.json'), 'w', encoding='utf-8') as f:
            json.dump({'modules': self.framework}, f)

    def run_command(self, *argv):
        self.save()
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(io.StringIO()) as err:
            code = jdk_cutover.main(list(argv) + ['--tree', self.tree])
        return code, out.getvalue() + err.getvalue()

    def committed(self, package, module):
        return os.path.join(self.root, 'framework', package, 'source', *module.split('.')) + '.d'

    def test_write_copies_the_listed_types_and_check_accepts_them(self):
        self.assertEqual(self.run_command('write')[0], 0)
        self.assertTrue(os.path.isfile(self.committed('leaf', 'flint.jdk.java.util.a')))
        self.assertFalse(os.path.exists(self.committed('leaf', 'flint.jdk.java.util.b')))
        code, out = self.run_command('check')
        self.assertEqual(code, 0, out)
        self.assertEqual(json.loads(out)['packages'], {'leaf': ['flint.jdk.java.util.a']})

    def test_a_hand_edit_fails_the_check(self):
        self.run_command('write')
        with open(self.committed('leaf', 'flint.jdk.java.util.a'), 'a', encoding='utf-8') as f:
            f.write('// a hand fix\n')
        code, out = self.run_command('check')
        self.assertEqual(code, 1)
        self.assertIn("differs from the compiler's output", out)

    def test_a_module_no_listed_type_compiles_to_fails_the_check(self):
        self.run_command('write')
        stray = self.committed('leaf', 'flint.jdk.java.util.hand')
        with open(stray, 'w', encoding='utf-8') as f:
            f.write(module_text('flint.jdk.java.util.hand'))
        code, out = self.run_command('check')
        self.assertEqual(code, 1)
        self.assertIn('is not compiler output for a listed type', out)
        # write removes it again
        self.assertEqual(self.run_command('write')[0], 0)
        self.assertFalse(os.path.exists(stray))

    def test_a_compiler_change_fails_the_check_until_written(self):
        self.run_command('write')
        self.add('java.util.A', 'flint.jdk.java.util.a', imports=())
        with open(os.path.join(self.tree, self.modules[-1]['path']), 'a', encoding='utf-8') as f:
            f.write('// the compiler grew\n')
        self.assertEqual(self.run_command('check')[0], 1)
        self.assertEqual(self.run_command('write')[0], 0)
        self.assertEqual(self.run_command('check')[0], 0)

    def test_the_closure_stays_compiled_and_declared(self):
        self.add('java.util.A', 'flint.jdk.java.util.a', imports=['flint.jdk.java.util.b'])
        code, out = self.run_command('check')
        self.assertEqual(code, 1)
        self.assertIn('imports flint.jdk.java.util.b, which no compiled package holds', out)
        self.policy['other'] = {'types': ['java.util.B']}
        code, out = self.run_command('write')
        self.assertEqual(code, 1)
        self.assertIn('from other, not a declared dependency', out)
        self.framework['leaf']['dependencies'] = ['other']
        self.assertEqual(self.run_command('write')[0], 0)
        self.assertEqual(self.run_command('check')[0], 0)

    def test_the_generated_runtime_counts_as_compiled_code(self):
        # the tree's runtime (flint.jdk.internal.*) is no census type, but a listed module that imports it leaves the
        # compiled packages all the same
        rel = 'packages/core/source/flint/jdk/internal/throwables.d'
        os.makedirs(os.path.dirname(os.path.join(self.tree, rel)))
        with open(os.path.join(self.tree, rel), 'w', encoding='utf-8') as f:
            f.write(module_text('flint.jdk.internal.throwables'))
        self.add('java.util.A', 'flint.jdk.java.util.a', imports=['flint.jdk.internal.throwables'])
        code, out = self.run_command('check')
        self.assertEqual(code, 1)
        self.assertIn('imports flint.jdk.internal.throwables, which no compiled package holds', out)

    def test_the_runtime_holder_takes_the_runtime_its_listed_types_reach(self):
        for name, imports in (('throwables', ['flint.java.internal.compiled.names']), ('names', []),
                              ('division', [])):
            rel = 'packages/core/source/flint/java/internal/compiled/%s.d' % name
            os.makedirs(os.path.dirname(os.path.join(self.tree, rel)), exist_ok=True)
            with open(os.path.join(self.tree, rel), 'w', encoding='utf-8') as f:
                f.write(module_text('flint.java.internal.compiled.' + name, imports))
        self.add('java.util.A', 'flint.java.util.a', imports=['flint.java.internal.compiled.throwables'])
        self.assertEqual(self.run_command('check')[0], 1)  # no package holds the runtime yet
        self.policy['leaf']['runtime'] = True
        code, out = self.run_command('write')
        self.assertEqual(code, 0, out)
        self.assertTrue(os.path.isfile(self.committed('leaf', 'flint.java.internal.compiled.throwables')))
        self.assertTrue(os.path.isfile(self.committed('leaf', 'flint.java.internal.compiled.names')))
        self.assertFalse(os.path.exists(self.committed('leaf', 'flint.java.internal.compiled.division')))
        self.assertEqual(json.loads(self.run_command('check')[1])['packages']['leaf'], [
            'flint.java.internal.compiled.names', 'flint.java.internal.compiled.throwables', 'flint.java.util.a'])
        self.policy['other'] = {'types': ['java.util.B'], 'runtime': True}
        code, out = self.run_command('check')
        self.assertIn('only one package holds the generated runtime: leaf, other', out)

    def test_a_type_the_compiler_refuses_or_two_packages_claim_fails(self):
        self.policy['leaf']['types'].append('java.util.R')
        code, out = self.run_command('check')
        self.assertEqual(code, 1)
        self.assertIn('java.util.R is not emitted by the compiler (a Java record)', out)
        self.policy['leaf']['types'].remove('java.util.R')
        self.policy['other'] = {'types': ['java.util.A']}
        code, out = self.run_command('check')
        self.assertEqual(code, 1)
        self.assertIn('already held by leaf', out)

    def test_missing_inputs_are_errors_the_train_reads_as_could_not_run(self):
        self.save()
        os.remove(os.path.join(self.tree, 'census.json'))
        with contextlib.redirect_stderr(io.StringIO()) as err:
            self.assertEqual(jdk_cutover.main(['check', '--tree', self.tree]), 2)
            self.assertEqual(jdk_cutover.main(['check', '--jtree', os.path.join(self.root, 'no-jtree')]), 2)
        self.assertIn('census.json is missing', err.getvalue())
        self.assertIn('no-jtree is missing', err.getvalue())

    def test_a_symlinked_corpus_reaches_the_compiler_resolved(self):
        # The train's worktree links the shared corpus; flint-porter's WalkDir does not descend into a symlinked root.
        real = os.path.join(self.root, 'corpus')
        os.makedirs(real)
        link = os.path.join(self.root, 'jtree-full')
        os.symlink(real, link)
        porter = os.path.join(jdk_cutover.ROOT, '.flint', 'bin', 'flint-porter')
        done = type('Done', (), {'returncode': 0, 'stderr': ''})()
        with patch('os.path.isfile', side_effect=lambda p: p == porter or os.path.exists(p)), \
                patch('subprocess.run', return_value=done) as run:
            jdk_cutover.emit(link, os.path.join(self.root, 'out'))
        argv = run.call_args[0][0]
        self.assertEqual(argv[argv.index('--jtree') + 1], os.path.realpath(real))

    def test_hand_names_from_the_prefix_map_are_compiled_modules_too(self):
        # C7: a cut-over type's module takes the hand module's name; its closure is still checked
        self.add('java.util.A', 'flint.java.util.a', imports=['flint.java.util.b'])
        self.add('java.util.B', 'flint.java.util.b')
        code, out = self.run_command('check')
        self.assertEqual(code, 1)
        self.assertIn('imports flint.java.util.b, which no compiled package holds', out)
        self.add('java.util.A', 'flint.java.util.a', imports=['flint.java.util.b', 'flint.java.lang.hand'])
        self.policy['leaf']['types'].append('java.util.B')
        self.assertEqual(self.run_command('write')[0], 0)  # a hand module the tree doesn't hold is not its concern
        self.assertTrue(os.path.isfile(self.committed('leaf', 'flint.java.util.b')))
        self.assertEqual(self.run_command('check')[0], 0)


if __name__ == '__main__':
    unittest.main()
