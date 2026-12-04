"""Tests for tools/rewrite_imports.py: imports of cut-over types move to each type's own module."""
import contextlib
import io
import json
import os
import tempfile
import unittest

import rewrite_imports as ri

AGGREGATE = 'flint.java.lang.runtimeexception'


class RewriteTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.root = self.temporary.name
        self.tree = os.path.join(self.root, 'tree')
        modules = []
        for java, leaf, d in (('java.lang.RuntimeException', 'runtimeexception', 'RuntimeException'),
                              ('java.lang.IllegalArgumentException', 'illegalargumentexception',
                               'IllegalArgumentException'),
                              ('java.lang.IllegalStateException', 'illegalstateexception', 'IllegalStateException')):
            rel = 'packages/core/source/flint/jdk/java/lang/%s.d' % leaf
            os.makedirs(os.path.dirname(os.path.join(self.tree, rel)), exist_ok=True)
            with open(os.path.join(self.tree, rel), 'w', encoding='utf-8') as f:
                f.write('module flint.jdk.java.lang.%s;\n\n@safe:\n\nclass %s : Exception {}\n' % (leaf, d))
            modules.append({'java': java, 'module': 'flint.jdk.java.lang.' + leaf, 'path': rel})
        with open(os.path.join(self.tree, 'census.json'), 'w', encoding='utf-8') as f:
            json.dump({'prefix': 'flint.jdk', 'modules': {'list': modules}}, f)
        elements = {j: {'d': AGGREGATE + '.' + j.rsplit('.', 1)[1]} for j in
                    ('java.lang.RuntimeException', 'java.lang.IllegalArgumentException',
                     'java.lang.IllegalStateException')}
        self.write('api/framework/mapping.json', json.dumps({'elements': elements}))
        self.write('policy/framework.json', json.dumps({'modules': {'java-throwables': {
            'directory': 'framework/java-throwables'}}}))
        self.write('policy/compiled-packages.json', json.dumps({'packages': {'java-throwables': {'types': sorted(
            elements)}}}))

    def tearDown(self):
        self.temporary.cleanup()

    def write(self, rel, text):
        path = os.path.join(self.root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, 'w', encoding='utf-8') as f:
            f.write(text)

    def read(self, rel):
        with open(os.path.join(self.root, rel), encoding='utf-8') as f:
            return f.read()

    def run_tool(self, *extra):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = ri.main(['--root', self.root, '--tree', self.tree, '--package', 'java-throwables', *extra])
        return code, json.loads(out.getvalue())

    def test_names_move_to_their_own_modules_and_the_rest_stays(self):
        self.write('framework/web/source/flint/web/a.d', (
            'module flint.web.a;\n\n'
            'import flint.java.lang.runtimeexception : IllegalArgumentException, IllegalStateException,\n'
            '    RuntimeException, javaToString;\n'
            'import flint.java.util.list : List;\n\n'
            'void f()\n{\n    import flint.java.lang.runtimeexception : IAE = IllegalArgumentException;\n}\n'))
        code, report = self.run_tool()
        self.assertEqual(code, 0)
        self.assertEqual(report['files'], 1)
        self.assertEqual(report['imports'], 3)
        self.assertIn('IllegalArgumentException', self.read('framework/web/source/flint/web/a.d'))  # not written
        self.run_tool('--write')
        self.assertEqual(self.read('framework/web/source/flint/web/a.d'), (
            'module flint.web.a;\n\n'
            'import flint.java.lang.runtimeexception : RuntimeException, javaToString;\n'
            'import flint.java.lang.illegalargumentexception : IllegalArgumentException;\n'
            'import flint.java.lang.illegalstateexception : IllegalStateException;\n'
            'import flint.java.util.list : List;\n\n'
            'void f()\n{\n    import flint.java.lang.illegalargumentexception : IAE = IllegalArgumentException;\n}\n'))
        # rerunnable: nothing left to change
        code, report = self.run_tool('--write', '--check')
        self.assertEqual((code, report['files']), (0, 0))

    def test_reexports_keep_public_and_an_emptied_import_is_replaced(self):
        self.write('framework/java/source/flint/java/lang/package.d', (
            'module flint.java.lang;\n\npublic import flint.java.lang.runtimeexception : IllegalArgumentException,'
            ' IllegalStateException;\n'))
        self.assertEqual(self.run_tool('--check')[0], 1)
        self.run_tool('--write')
        self.assertEqual(self.read('framework/java/source/flint/java/lang/package.d'), (
            'module flint.java.lang;\n\n'
            'public import flint.java.lang.illegalargumentexception : IllegalArgumentException;\n'
            'public import flint.java.lang.illegalstateexception : IllegalStateException;\n'))

    def test_lazy_and_qualified_spellings_move_too(self):
        self.write('framework/x/source/x.d', (
            'module x;\n\nvoid f()\n{\n'
            '    throw new imported!"flint.java.lang.runtimeexception".IllegalStateException("s");\n}\n'
            'alias A = flint.java.lang.runtimeexception.IllegalArgumentException;\n'
            'alias R = flint.java.lang.runtimeexception.RuntimeException;\n'
            'enum s = "flint.java.lang.runtimeexception.IllegalStateException";\n'))
        code, report = self.run_tool('--write')
        self.assertEqual(report['imports'], 2)
        self.assertEqual(self.read('framework/x/source/x.d'), (
            'module x;\n\nvoid f()\n{\n'
            '    throw new imported!"flint.java.lang.illegalstateexception".IllegalStateException("s");\n}\n'
            'alias A = flint.java.lang.illegalargumentexception.IllegalArgumentException;\n'
            'alias R = flint.java.lang.runtimeexception.RuntimeException;\n'
            'enum s = "flint.java.lang.runtimeexception.IllegalStateException";\n'))
        self.assertEqual(self.run_tool('--check')[0], 0)

    def test_a_whole_module_import_gains_the_types_the_file_names(self):
        self.write('boot/x/source/x.d', 'module x;\n\nimport flint.java.lang.runtimeexception;\n\n'
                                        'void g() { throw new IllegalStateException("s"); }\n')
        self.run_tool('--write')
        self.assertIn('import flint.java.lang.runtimeexception;\n'
                      'import flint.java.lang.illegalstateexception : IllegalStateException;\n',
                      self.read('boot/x/source/x.d'))
        self.assertEqual(self.run_tool('--check')[0], 0)

    def test_compiled_sources_and_test_data_are_never_touched(self):
        line = 'module m;\nimport flint.java.lang.runtimeexception : IllegalStateException;\n'
        self.write('framework/java-throwables/source/flint/m.d', line)
        self.write('framework/web/testdata/m.d', line)
        self.assertEqual(self.run_tool('--write')[1]['files'], 0)
        self.assertEqual(self.read('framework/java-throwables/source/flint/m.d'), line)

    def test_long_imports_wrap_at_120_columns(self):
        names = ['RuntimeException'] + ['helperNumber%02d' % i for i in range(12)] + ['IllegalStateException']
        self.write('framework/web/source/w.d', 'module w;\nimport %s : %s;\n' % (AGGREGATE, ', '.join(names)))
        self.run_tool('--write')
        lines = self.read('framework/web/source/w.d').splitlines()
        self.assertTrue(all(len(line) <= 120 for line in lines))
        self.assertTrue(lines[2].startswith('    '))
        self.assertEqual(lines[-1], 'import flint.java.lang.illegalstateexception : IllegalStateException;')

    def test_a_type_the_tree_lacks_is_a_problem(self):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            code = ri.main(['--root', self.root, '--tree', self.tree, '--types', 'java.lang.Missing'])
        self.assertEqual(code, 1)
        self.assertIn('java.lang.Missing: the compiled tree has no module for it', out.getvalue())


if __name__ == '__main__':
    unittest.main()
