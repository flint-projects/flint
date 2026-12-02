"""Check the porter's JDK mode: one leaf module per JDK type (docs/spring/phase2/jdk-port.md rule 1), the package
module's re-exports, the licence matrix's destination rule for OpenJDK's GPL-CE source port, Java `char` under R14,
HotSpot and qualified annotations, and druntime types never imported."""

import collections
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import accessors  # noqa: E402
import skeletons  # noqa: E402

GPL_CE = 'GPL-2.0-only WITH Classpath-exception-2.0'


class FakeUniverse:
    def __init__(self):
        self.pins = {('openjdk', '21'): {'project': 'openjdk', 'version': '21', 'matrix': 'openjdk'},
                     ('spring', '7'): {'project': 'spring', 'version': '7'}}
        self.types = {
            'java.security.spec.KeySpec': ('openjdk', '21', {'package': 'java.security.spec'}),
            'java.lang.Long': ('openjdk', '21', {'package': 'java.lang'}),
            'java.util.Map.Entry': ('openjdk', '21', {'package': 'java.util'}),
            'org.springframework.core.Foo': ('spring', '7', {'package': 'org.springframework.core'}),
            'org.springframework.core.Bar': ('spring', '7', {'package': 'org.springframework.core'}),
        }
        self.rows = {'org.springframework.core.Bar': {'status': 'ported', 'd': 'flint.core.Bar'}}
        self.predict = True

    def exclusion(self, type_id):
        return None

    predicted = accessors.Universe.predicted


class Scope:
    def __init__(self, package):
        self.package, self.type_variables = package, set()


class JdkModeTests(unittest.TestCase):
    def test_jdk_types_get_one_leaf_module_each(self):
        self.assertEqual(accessors.jdk_leaf('java.security.spec', 'KeySpec'),
                         ('flint.java.security.spec.keyspec', 'flint.java.security.spec.keyspec.KeySpec'))
        # R19: a D keyword takes an underscore, as the hand port flint.java.lang.long_ does.
        self.assertEqual(accessors.jdk_leaf('java.lang', 'Long'),
                         ('flint.java.lang.long_', 'flint.java.lang.long_.Long'))

    def test_prediction_places_jdk_types_in_leaves_and_leaves_others_alone(self):
        universe = FakeUniverse()
        self.assertTrue(accessors.is_jdk(universe, 'java.lang.Long'))
        self.assertFalse(accessors.is_jdk(universe, 'org.springframework.core.Foo'))
        self.assertEqual(universe.predicted('java.security.spec.KeySpec')['d'],
                         'flint.java.security.spec.keyspec.KeySpec')
        self.assertIsNone(universe.predicted('java.util.Map.Entry'))  # nested: R13 inside Map's port
        self.assertEqual(universe.predicted('org.springframework.core.Foo')['d'], 'flint.core.Foo')

    def test_java_char_is_a_utf16_unit_in_the_jdk_only(self):
        rules = set()
        self.assertEqual(accessors.d_type('char', False, Scope('java.io'), rules), 'wchar')
        self.assertEqual(rules, {'R14'})
        self.assertEqual(accessors.d_type('char[]', False, Scope('java.io'), set()), 'wchar[]')
        with self.assertRaisesRegex(accessors.Unsupported, 'char'):
            accessors.d_type('char', False, Scope('org.springframework.util'), set())

    def test_every_jdk_annotation_is_translated_or_has_a_reason(self):
        decl = {'annotations': [{'name': 'java.io.Serial'}, {'name': 'IntrinsicCandidate'},
                                {'name': 'jdk.internal.vm.annotation.ForceInline'}, {'name': 'DontInline'}]}
        skeletons.check_annotations(decl, 'method')
        self.assertEqual(skeletons.INLINE, {'ForceInline': 'pragma(inline, true)',
                                            'DontInline': 'pragma(inline, false)'})
        self.assertNotIn('ForceInline', skeletons.IGNORED)  # translated, never dropped
        for name, reason in skeletons.NO_EFFECT.items():
            self.assertIn(name, skeletons.IGNORED)
            self.assertTrue(reason)
        with self.assertRaisesRegex(accessors.Unsupported, 'PreviewFeature'):
            skeletons.check_annotations({'annotations': [{'name': 'PreviewFeature'}]}, 'type')

    def test_druntime_types_are_never_imported(self):
        text = 'class X : Exception\n{\n    this(Throwable cause) {}\n    Y y;\n}\n'
        out = skeletons.with_imports(text, 'module flint.java.a.x;\n',
                                     {'Throwable': 'flint.java.lang.throwable.Throwable', 'Y': 'flint.java.a.y.Y'})
        self.assertNotIn('flint.java.lang.throwable', out)
        self.assertIn('import flint.java.a.y : Y;', out)

    def test_gpl_ce_goes_only_into_gpl_ce_packages(self):
        jdk = {'name': 'openjdk', 'use': 'gpl-ce-module', 'licence': GPL_CE}
        apache = {'name': 'spring', 'use': 'port-source', 'licence': 'Apache-2.0'}
        self.assertEqual(skeletons.licence_line(jdk), '')  # OpenJDK's own header carries the licence
        path = Path('/x/framework/java-security/source/flint/java/security/spec/keyspec.d')
        with mock.patch.object(skeletons, 'package_licence', return_value=GPL_CE):
            skeletons.check_destination(jdk, path)
            with self.assertRaisesRegex(accessors.Unsupported, 'may not be ported'):
                skeletons.check_destination(apache, path)
        with mock.patch.object(skeletons, 'package_licence', return_value='Apache-2.0'):
            skeletons.check_destination(apache, path)
            with self.assertRaisesRegex(accessors.Unsupported, 'may not be ported'):
                skeletons.check_destination(jdk, path)

    def test_package_module_re_exports_each_leaf(self):
        leaves = [('flint.java.a.y', 'Y'), ('flint.java.a.x', 'X')]
        fresh = skeletons.package_module_text(None, 'flint.java.a', 'java.a', leaves)
        self.assertIn(f'// SPDX-License-Identifier: {GPL_CE}\n', fresh)
        self.assertIn('module flint.java.a;\n\npublic import flint.java.a.x : X;\npublic import flint.java.a.y : Y;\n',
                      fresh)
        existing = ('module flint.java.a;\n\npublic import flint.java.a.w : W;\npublic import flint.java.a.x : X;\n'
                    '\n@safe:\n')
        merged = skeletons.package_module_text(existing, 'flint.java.a', 'java.a', leaves)
        self.assertEqual(merged.count('public import flint.java.a.x : X;'), 1)
        self.assertLess(merged.index('flint.java.a.w'), merged.index('flint.java.a.y'))
        self.assertLess(merged.index('flint.java.a.y'), merged.index('@safe:'))
        self.assertEqual(skeletons.package_module_text(merged, 'flint.java.a', 'java.a', leaves), merged)

    def test_jdk_package_modules_group_the_batch_leaves(self):
        items = [{'jdk': True, 'module': 'flint.java.a.x', 'symbol': 'flint.java.a.x.X'},
                 {'jdk': True, 'module': 'flint.java.a.b.y', 'symbol': 'flint.java.a.b.y.Y'},
                 {'jdk': False, 'module': 'flint.core', 'symbol': 'flint.core.Z'}]
        self.assertEqual(dict(skeletons.jdk_package_modules(items)),
                         {'flint.java.a': [('flint.java.a.x', 'X')], 'flint.java.a.b': [('flint.java.a.b.y', 'Y')]})

    def test_a_type_declared_by_hand_outside_its_leaf_is_refused(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            package = root / 'package.d'
            package.write_text('module flint.java.io;\n\nabstract class Writer\n{\n}\n', encoding='utf-8')
            other = root / 'other.d'
            other.write_text('module flint.java.nio.writer;\n\nclass Writer\n{\n}\n', encoding='utf-8')
            index = {'flint.java.io': [(root, package)], 'flint.java.nio.writer': [(root, other)]}
            self.assertEqual(skeletons.jdk_hand_declaration(index, 'flint.java.io.writer', 'Writer',
                                                            'java.io.Writer'), 'flint.java.io')
            self.assertIsNone(skeletons.jdk_hand_declaration(index, 'flint.java.io.reader', 'Reader',
                                                             'java.io.Reader'))


if __name__ == '__main__':
    unittest.main()
