"""The merge train resolves conflicts in the registries every new package appends to (coordinator, 2026-12-03:
fork/join and porter round 4 bounced on dub.sdl, policy/framework.json and api/framework/mapping.json), and still
refuses a real conflict."""
import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import merge_train as mt  # noqa: E402


class RegistryTests(unittest.TestCase):
    def test_subpackage_lines_union_in_sorted_order(self):
        conflicted = ('subPackage "a"\n<<<<<<< HEAD\nsubPackage "framework/pool"\n=======\n'
                      'subPackage "framework/forkjoin"\n>>>>>>> c262 (forkjoin)\nsubPackage "z"\n')
        self.assertEqual(mt.merge_subpackages('', conflicted, ''),
                         'subPackage "a"\nsubPackage "framework/forkjoin"\nsubPackage "framework/pool"\nsubPackage "z"\n')
        other = '<<<<<<< HEAD\nversion "1"\n=======\nversion "2"\n>>>>>>> x\n'
        self.assertIsNone(mt.merge_subpackages('', other, ''))

    def test_framework_modules_added_by_the_submission_are_spliced_in(self):
        base = '{\n "schema": 1,\n "modules": {\n  "a": {\n   "d": 1\n  },\n  "z": {\n   "d": 9\n  }\n }\n}\n'
        # The train added "p" (and formats one line oddly); the submission added "f" before "z".
        ours = base.replace('  "z": {', '  "p": {\n    "d":  2\n  },\n  "z": {')
        theirs = base.replace('  "z": {', '  "f": {\n   "d": 3\n  },\n  "z": {')
        merged = mt.merge_section_additions(base, ours, theirs)
        self.assertEqual(json.loads(merged)['modules'], {'a': {'d': 1}, 'p': {'d': 2}, 'f': {'d': 3}, 'z': {'d': 9}})
        self.assertIn('    "d":  2', merged)  # the train's text stays verbatim
        changed = theirs.replace('"d": 1', '"d": 7')  # the submission also edits an existing module
        self.assertIsNone(mt.merge_section_additions(base, ours, changed))

    def test_mapping_rows_merge_three_way(self):
        head, tail = '{"rulebook":2,\n"elements":{\n', '}}\n'
        base = head + '"a":{"s":1},\n"b":{"s":1}\n' + tail
        ours = head + '"a":{"s":1},\n"b":{"s":1},\n"p":{"s":1}\n' + tail
        theirs = head + '"a":{"s":2},\n"b":{"s":1},\n"f":{"s":1}\n' + tail
        merged = mt.merge_element_rows(base, ours, theirs)
        self.assertEqual(json.loads(merged)['elements'], {'a': {'s': 2}, 'b': {'s': 1}, 'f': {'s': 1}, 'p': {'s': 1}})
        both = head + '"a":{"s":3},\n"b":{"s":1},\n"p":{"s":1}\n' + tail  # the train changed "a" differently
        self.assertIsNone(mt.merge_element_rows(base, both, theirs))

    def test_resolvers_by_path(self):
        self.assertIs(mt.registry_resolver('dub.sdl'), mt.merge_subpackages)
        self.assertIs(mt.registry_resolver('policy/framework.json'), mt.merge_section_additions)
        self.assertIs(mt.registry_resolver('api/framework/mapping.json'), mt.merge_element_rows)
        self.assertIsNone(mt.registry_resolver('framework/java/source/x.d'))


if __name__ == '__main__':
    unittest.main()
