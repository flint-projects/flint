import json
import tempfile
import unittest
from pathlib import Path

import canonical_names


def package(root, name, module, files):
    """A fake framework package `name` with source files {relative path: text}."""
    policy = root / 'policy/framework.json'
    document = json.loads(policy.read_text()) if policy.is_file() else {'modules': {}}
    document['modules'][name] = {'directory': f'framework/{name}', 'module': module}
    policy.parent.mkdir(parents=True, exist_ok=True)
    policy.write_text(json.dumps(document))
    for relative, text in files.items():
        path = root / 'framework' / name / 'source' / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)


LEAF = '''module flint.demo.internal.leaf;

import flint.engine.aot.name : CanonicalName;

@safe:

/// Moved.
@CanonicalName("flint.demo.Moved")
final class Moved
{
    /// Nested, moved with it.
    @CanonicalName("flint.demo.Moved.Inner")
    static class Inner
    {
    }

    void method() nothrow @nogc
    {
    }
}

/// An interface.
@CanonicalName("flint.demo.Contract")
interface Contract
{
}

/// A struct has no TypeInfo_Class: not listed.
@CanonicalName("flint.demo.Record")
struct Record
{
}

version (unittest)
{
    @CanonicalName
    private class Bare
    {
    }
}
'''


class CanonicalNamesTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary.name)

    def tearDown(self):
        self.temporary.cleanup()

    def test_lists_classes_and_interfaces_with_their_typeid_names(self):
        package(self.root, 'demo', 'flint.demo', {'flint/demo/internal/leaf.d': LEAF})
        files, problems = canonical_names.expected(self.root)
        self.assertEqual(problems, [])
        (path, text), = files.items()
        self.assertEqual(path, self.root / 'framework/demo/source/flint/demo/internal/canonical_names.d')
        self.assertIn('module flint.demo.internal.canonical_names;', text)
        rows = [line.strip() for line in text.splitlines() if line.startswith('    [')]
        self.assertEqual(rows, ['["flint.demo.internal.leaf.Contract", "flint.demo.Contract"],',
                                '["flint.demo.internal.leaf.Moved", "flint.demo.Moved"],',
                                '["flint.demo.internal.leaf.Moved.Inner", "flint.demo.Moved.Inner"],'])

    def test_lists_templates_in_their_own_table_once_per_overload_set(self):
        leaf = '''module flint.demo.list;

import flint.engine.aot.name : CanonicalName;

/// Moved template, two constrained overloads.
@CanonicalName("flint.demo.List")
class List(T) if (is(T == int)) : Object
{
}

/// ditto
@CanonicalName("flint.demo.List")
class List(T) if (!is(T == int))
{
}

/// A moved interface template.
@CanonicalName("flint.demo.Seq")
interface Seq(T)
{
}
'''
        package(self.root, 'demo', 'flint.demo', {'flint/demo/list.d': leaf})
        files, problems = canonical_names.expected(self.root)
        self.assertEqual(problems, [])
        (_, text), = files.items()
        lines = text.splitlines()
        start = lines.index('static immutable string[2][] canonicalTemplates = [')
        self.assertEqual(lines[start + 1:lines.index('// dfmt on')], [
            '    ["flint.demo.list.List!", "flint.demo.List!"],',
            '    ["flint.demo.list.Seq!", "flint.demo.Seq!"],',
            '];'])
        # No moved class: the class table is empty.
        self.assertIn('static immutable string[2][] canonicalNames = [\n];', text)

    def test_a_pair_over_the_line_limit_takes_one_line_per_name_outside_dfmt(self):
        long_leaf = ('''module flint.demo.internal.averyveryverylongleafmodulename;

import flint.engine.aot.name : CanonicalName;

@safe:

/// Moved.
@CanonicalName("flint.demo.AnExceptionalClassNameThatIsLong")
final class AnExceptionalClassNameThatIsLong
{
}
''')
        package(self.root, 'demo', 'flint.demo', {'flint/demo/internal/averyveryverylongleafmodulename.d': long_leaf})
        files, problems = canonical_names.expected(self.root)
        self.assertEqual(problems, [])
        (_, text), = files.items()
        lines = text.splitlines()
        self.assertTrue(all(len(line) <= canonical_names.LINE_LIMIT for line in lines))
        start, end = lines.index('// dfmt off'), lines.index('// dfmt on')
        self.assertEqual(lines[start + 1:end], [
            'static immutable string[2][] canonicalNames = [',
            '    [',
            '        "flint.demo.internal.averyveryverylongleafmodulename.AnExceptionalClassNameThatIsLong",',
            '        "flint.demo.AnExceptionalClassNameThatIsLong"',
            '    ],',
            '];'])

    def test_write_then_check_is_clean_and_drift_fails(self):
        package(self.root, 'demo', 'flint.demo', {'flint/demo/internal/leaf.d': LEAF})
        self.assertEqual(canonical_names.problems(self.root)[0].split(':')[0], 'FLINT-E0537')
        self.assertEqual(canonical_names.write(self.root), [])
        self.assertEqual(canonical_names.problems(self.root), [])
        leaf = self.root / 'framework/demo/source/flint/demo/internal/leaf.d'
        leaf.write_text(LEAF.replace('flint.demo.Contract', 'flint.demo.Renamed'))
        self.assertIn('is stale', canonical_names.problems(self.root)[0])

    def test_orphaned_list_fails_and_write_removes_it(self):
        package(self.root, 'demo', 'flint.demo', {'flint/demo/internal/leaf.d': LEAF})
        canonical_names.write(self.root)
        leaf = self.root / 'framework/demo/source/flint/demo/internal/leaf.d'
        leaf.write_text('module flint.demo.internal.leaf;\n')
        self.assertIn('no longer declare', canonical_names.problems(self.root)[0])
        canonical_names.write(self.root)
        self.assertEqual(canonical_names.problems(self.root), [])
        self.assertFalse((leaf.parent / 'canonical_names.d').exists())

    def test_rejects_what_cannot_be_listed(self):
        cases = {
            'function-local': 'void f()\n{\n    @CanonicalName("a.B") class B {}\n}\n',
            'nested template': 'class A\n{\n    @CanonicalName("a.B") class B(T) {}\n}\n',
            'enum': '@CanonicalName("a.B") enum B { x }\n',
            'alias': '@CanonicalName("a.B") alias B = int;\n',
            'no name': '@CanonicalName class B {}\n',
        }
        for label, body in cases.items():
            with self.subTest(label):
                root = self.root / label.replace(' ', '-')
                package(root, 'demo', 'flint.demo', {'flint/demo/x.d': 'module flint.demo.x;\n' + body})
                _files, problems = canonical_names.expected(root)
                self.assertEqual(len(problems), 1, problems)
                self.assertTrue(problems[0].startswith('FLINT-E0537'), problems)

    def test_a_package_module_deeper_than_the_generator_looks_fails(self):
        package(self.root, 'deep', 'a.b.c.d.e.f.g', {
            'a/b/c/d/e/f/g/x.d': 'module a.b.c.d.e.f.g.x;\n@CanonicalName("a.T") class T {}\n'})
        files, problems = canonical_names.expected(self.root)
        self.assertEqual(files, {})
        self.assertIn('more than 6 directories', problems[0])

    def test_one_canonical_name_claimed_twice_fails_across_packages(self):
        package(self.root, 'one', 'flint.one', {
            'flint/one/a.d': 'module flint.one.a;\n@CanonicalName("flint.shared.T") class T {}\n'})
        package(self.root, 'two', 'flint.two', {
            'flint/two/b.d': 'module flint.two.b;\n@CanonicalName("flint.shared.T") class T {}\n'})
        _files, problems = canonical_names.expected(self.root)
        self.assertEqual(len(problems), 1)
        self.assertIn('claimed by both flint.one.a.T and flint.two.b.T', problems[0])


if __name__ == '__main__':
    unittest.main()
