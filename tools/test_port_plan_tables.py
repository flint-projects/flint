"""Tests for tools/port_plan.py --check --tables: the porter's rule tables against their schemas (ADR-037 B2)."""
import copy
import json
import unittest

import port_plan


def load(name):
    return json.loads((port_plan.COMPILER / name).read_text(encoding='utf-8'))


def errors(document, schema_name):
    schema = load('schema/' + schema_name)
    return port_plan.schema_errors(document, schema, '$', schema.get('$defs', {}))


class TableTests(unittest.TestCase):
    def test_the_checked_in_tables_pass(self):
        self.assertEqual(port_plan.check_tables(), [])

    def test_an_unknown_key_or_a_missing_field_is_refused(self):
        type_map = load('type-map.json')
        broken = copy.deepcopy(type_map)
        broken['types'].append({'java': 'x.Y', 'arity': 1, 'colour': 'red'})
        found = errors(broken, 'type-map-1.json')
        self.assertIn('$.types[%d]: unknown key "colour"' % (len(broken['types']) - 1), found)
        self.assertTrue(any('needs "raw"' in e for e in found), found)
        self.assertEqual(errors(type_map, 'type-map-1.json'), [])

    def test_a_binding_item_must_be_one_of_the_v2_forms_and_a_doc_row_keeps_its_prose(self):
        schema = 'engine-bindings-2.json'
        good = {'schema': 'flint.engine-bindings/2', 'bindings': {
            'a.B#c(int)': {'d': 'f', 'module': 'flint.m', 'args': ['$1', {'long': 0}, {'cast': 'Thread', 'of': '$1'},
                                                                     {'call': 'LocaleId.of', 'args': ['$1']},
                                                                     {'field': 'fd'}, True, None]}}}
        self.assertEqual(errors(good, schema), [])
        bad = copy.deepcopy(good)
        bad['bindings']['a.B#c(int)']['args'].append({'feld': 'fd'})
        bad['bindings']['a.B#d()'] = {'d': 'f', 'module': 'flint.m', 'status': 'doc'}
        found = errors(bad, schema)
        self.assertTrue(any('matches none of its forms' in e for e in found), found)
        self.assertTrue(any('a.B#d(): needs "prose"' in e for e in found), found)

    def test_an_annotation_pragma_needs_its_text(self):
        table = load('annotations.json')
        table['annotations'].append({'name': 'ForceInlineToo', 'effect': 'pragma', 'reason': 'x'})
        self.assertTrue(any('needs "pragma"' in e for e in errors(table, 'annotations-1.json')))

    def test_plan_v2_takes_the_optimizer_options(self):
        plan = {'schema': 'flint.port-plan/2', 'upstream': 'x-1', 'types': {'p.T': {
            'kind': 'final class', 'module': 'flint.p', 'extensible': False, 'value': True,
            'optimize': {'O3': False}, 'overlay': {'p.T#f()': 'needs the engine'}}}}
        self.assertEqual(errors(plan, 'port-plan-2.json'), [])
        plan['types']['p.T']['optimize'] = {'escape': False}
        self.assertTrue(errors(plan, 'port-plan-2.json'))


if __name__ == '__main__':
    unittest.main()
