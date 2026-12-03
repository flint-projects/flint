"""Regression tests for the JDK link-closure gate."""
import contextlib
import io
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import jdk_link_closure as closure


class LinkClosureTests(unittest.TestCase):
    def test_leaf_budget_controls_must_be_local_sources_for_registered_probes(self):
        with tempfile.TemporaryDirectory() as temporary:
            package = Path(temporary)
            leaf = 'flint.java.sample'
            entries = {leaf: {'sample': {'source': 'closure/sample.d'}}}
            file = package / 'leaf-budgets.json'
            self.assertEqual(closure.read_leaf_budgets(package, entries), {})
            caps = {'incremental_linked_bytes': 100, 'template_instances': 2}
            file.write_text(json.dumps({leaf: caps}))
            self.assertEqual(closure.read_leaf_budgets(package, entries), {leaf: caps})
            control = package / 'closure-controls/parent.d'
            control.parent.mkdir()
            control.write_text('module app;')
            caps['control'] = 'closure-controls/parent.d'
            file.write_text(json.dumps({leaf: caps}))
            with patch.object(closure, 'ROOT', package):
                self.assertEqual(closure.read_leaf_budgets(package, entries), {leaf: caps})
            caps['control'] = '../outside.d'
            file.write_text(json.dumps({leaf: caps}))
            with self.assertRaisesRegex(ValueError, 'invalid leaf budget control'):
                closure.read_leaf_budgets(package, entries)
            caps.pop('control')
            caps['template_instances'] = True
            file.write_text(json.dumps({leaf: caps}))
            with self.assertRaisesRegex(ValueError, 'template_instances'):
                closure.read_leaf_budgets(package, entries)

    def test_leaf_budget_fails_either_profile_and_templates_independently(self):
        budget = {
            'limits': {'incremental_linked_bytes': 100, 'template_instances': 2},
            'profiles': {
                'O3': {'incremental_linked_bytes': 100},
                'Oz': {'incremental_linked_bytes': 101},
            },
            'template_instances': 3,
        }
        report = {'flint.java.sample': {'sample': budget}}
        problems = closure.leaf_budget_violations(report)
        self.assertEqual(len(problems), 2)
        self.assertIn('Oz', problems[0])
        self.assertIn('101', problems[0])
        self.assertIn('3', problems[1])
        budget['profiles']['Oz']['incremental_linked_bytes'] = 100
        budget['template_instances'] = 2
        self.assertEqual(closure.leaf_budget_violations(report), [])

    def test_module_records_split_from_hard_violations_for_a_budgeted_probe(self):
        problems = {
            'banned Phobos std.conv': '_D3std4conv4testFZv',
            'undeclared data flint.java.data.table': '_D5flint4java4data5table6valuesyG6i',
            'undeclared leaf flint.java.util': '_D5flint4java4util4workFZv',
            'undeclared module records flint.java.util': '_D5flint4java4util11__moduleRefZ',
            'undeclared module records flint.java.time': '_D5flint4java4time12__ModuleInfoZ',
        }
        kept, records = closure.budgeted_module_records(problems)
        self.assertEqual(set(kept), {'banned Phobos std.conv', 'undeclared data flint.java.data.table',
                                     'undeclared leaf flint.java.util'})
        self.assertEqual(records, {'flint.java.util': '_D5flint4java4util11__moduleRefZ',
                                   'flint.java.time': '_D5flint4java4time12__ModuleInfoZ'})

    def test_module_record_rows_of_budgeted_leaves_are_stale(self):
        leaf = 'flint.java.util.stringjoiner'
        row = f'link|java-util|{leaf}|full|O3|undeclared module records flint.java.util.hexformat'
        other = row.replace(leaf, 'flint.java.util.scanner')
        undeclared_leaf = row.replace('module records', 'leaf')
        imported = 'import|java-util|flint.java.util.stringjoiner|std.conv'
        rows = {row, other, undeclared_leaf, imported}
        self.assertEqual(closure.stale_budgeted_rows(rows, {('java-util', leaf)}), [row])
        self.assertEqual(closure.stale_budgeted_rows(rows, {('java-net', leaf)}), [])
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / 'policy').mkdir()
            (root / 'policy/framework.json').write_text(json.dumps({'modules': {
                'java-util': {'directory': 'framework/java-util'}, 'web': {'directory': 'framework/web'}}}))
            for package in ('java-util', 'web'):
                (root / 'framework' / package).mkdir(parents=True)
                (root / 'framework' / package / 'leaf-budgets.json').write_text(json.dumps({leaf: {}}))
            self.assertEqual(closure.budgeted_leaves(root), {('java-util', leaf)})

    def test_retired_first_object_allowances_are_all_byte_budgeted(self):
        # ADR-036 retired the live first-object allowances because each leaf's budget caps the placed bytes.
        budgeted = closure.budgeted_leaves(closure.ROOT)
        for row in closure.FIRST_OBJECT_ROWS:
            record = closure.LEGACY_RECORD.fullmatch(row)
            self.assertIsNotNone(record, row)
            self.assertIn(record.group(1, 2), budgeted, row)

    def budgeted_audit(self, root, symbols, budget=None, baseline=()):
        """Run main() on a synthetic package whose probe links `symbols` at 300 bytes over the control."""
        package = root / 'framework/java'
        if budget is not None:
            (package / 'leaf-budgets.json').write_text(json.dumps({'flint.java.sample': budget}))
        elif (package / 'leaf-budgets.json').exists():
            (package / 'leaf-budgets.json').unlink()
        (root / closure.BASELINE).write_text(json.dumps({'schema': closure.BASELINE_SCHEMA, 'source_commit': 'a' * 40,
                                                         'violations': sorted(baseline)}))

        def build(workspace, directory, package_name, source, flags, evidence):
            return (1000, set(), '') if directory.name.startswith('.jdk-control-') else (1300, set(symbols), '')

        def templates(workspace, package_name, entries, budgets, evidence):
            for leaf, row in budgets.items():
                yield leaf, 'sample', {'limits': {key: row[key] for key in sorted(closure.LEAF_BUDGET_METRICS)},
                                       'control': None, 'profiles': {}, 'template_compile': 'joint',
                                       'template_instances': 7, 'template_detail': {'joint': 7}}

        output = io.StringIO()
        with (patch.object(closure, 'ROOT', root), patch.object(closure, 'copy_workspace', lambda dest: None),
              patch.object(closure, 'native_profiles', return_value={'O3': [], 'Oz': []}),
              patch.object(closure, 'build_probe', build), patch.object(closure, 'measure_leaf_templates', templates),
              patch.object(sys, 'argv', ['jdk_link_closure.py', '--package', 'java']),
              contextlib.redirect_stdout(output)):
            code = closure.main()
        return code, json.loads(output.getvalue())

    def test_budgeted_probe_passes_with_module_records_counted_in_bytes(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            package = root / 'framework/java'
            modules = package / 'source/flint/java'
            for directory in (root / 'policy', modules / 'internal', package / 'closure'):
                directory.mkdir(parents=True)
            (root / 'policy/framework.json').write_text('{"modules":{"java":{"directory":"framework/java"}}}')
            (modules / 'sample.d').write_text('module flint.java.sample;\n@safe:\nint run() { return 1; }\n')
            (modules / 'internal/shared.d').write_text('module flint.java.internal.shared;\n@safe:\n')
            (package / 'closure/sample.d').write_text('module sample_probe;\nimport flint.java.sample;\n')
            entry = {'source': 'closure/sample.d', 'leaves': [], 'data': []}
            fragment = package / closure.PROBE_DIRECTORY / 'flint.java.sample/sample.json'
            fragment.parent.mkdir(parents=True)
            fragment.write_text(json.dumps(entry))
            own = closure.mangle_prefix('flint.java.sample') + '3runFZi'
            record = closure.mangle_prefix('flint.java.internal.shared') + '11__moduleRefZ'
            code = closure.mangle_prefix('flint.java.internal.shared') + '4workFZv'
            row = 'link|java|flint.java.sample|sample|{}|undeclared module records flint.java.internal.shared'
            cap = {'incremental_linked_bytes': 300, 'template_instances': 7}

            # Positive: the sibling's module records are capped in bytes, not reported as violations.
            status, result = self.budgeted_audit(root, {own, record}, cap)
            self.assertEqual((status, result['problems']), (0, []))
            for profile in ('O3', 'Oz'):
                self.assertEqual(result['probes']['flint.java.sample']['sample'][profile]['violations'], {})
                self.assertEqual(result['probes']['flint.java.sample']['sample'][profile]['budgeted_module_records'],
                                 {'flint.java.internal.shared': record})
                measured = result['budgets']['flint.java.sample']['sample']['profiles'][profile]
                self.assertEqual((measured['incremental_linked_bytes'], measured['module_records']),
                                 (300, ['flint.java.internal.shared']))
            # Their bytes count: one byte less of budget fails both profiles.
            status, result = self.budgeted_audit(root, {own, record}, dict(cap, incremental_linked_bytes=299))
            self.assertEqual(status, 1)
            self.assertEqual(len(result['problems']), 2)
            self.assertTrue(all('leaf budget: 300 loadable bytes > 299' in problem for problem in result['problems']))

            # Negative: code from an undeclared leaf stays a hard violation under a budget.
            status, result = self.budgeted_audit(root, {own, record, code}, cap)
            self.assertEqual(status, 1)
            self.assertEqual(result['problems'], [
                f'new violation: link|java|flint.java.sample|sample|{profile}|'
                'undeclared leaf flint.java.internal.shared' for profile in ('O3', 'Oz')])

            # A module-record row left in the baseline for the budgeted leaf is stale.
            status, result = self.budgeted_audit(root, {own, record}, cap, {row.format('O3'), row.format('Oz')})
            self.assertEqual(status, 1)
            self.assertEqual(result['problems'], [
                f'baseline row is stale, its leaf has a byte budget (ADR-036): {row.format(profile)}'
                for profile in ('O3', 'Oz')])

            # Without a budget row nothing becomes unguarded: the records are violations again.
            status, result = self.budgeted_audit(root, {own, record})
            self.assertEqual(status, 1)
            self.assertEqual(result['problems'], [f'new violation: {row.format(profile)}' for profile in ('O3', 'Oz')])
            status, result = self.budgeted_audit(root, {own, record}, None, {row.format('O3'), row.format('Oz')})
            self.assertEqual((status, result['problems']), (0, []))

    def test_only_exact_stringjoiner_metadata_profiles_can_seed_new_probe(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            subprocess.run(['git', 'init', '-q', root], check=True)
            closure.git(root, '-c', 'user.name=Test', '-c', 'user.email=test@example.test',
                        'commit', '-qm', 'Seed', '--allow-empty')
            leaf = 'flint.java.util.stringjoiner'
            path = root / 'framework/java-util/closure-probes' / leaf / 'full.json'
            path.parent.mkdir(parents=True)
            path.write_text(json.dumps({'leaves': ['flint.java.lang']}))
            edge = f'link|java-util|{leaf}|full|O3|undeclared module records flint.java.util.hexformat'
            def approved(row):
                return closure.may_seed_module_record(root, None, row, set())

            self.assertTrue(approved(edge))
            self.assertTrue(approved(edge.replace('|O3|', '|Oz|')))
            self.assertFalse(approved(edge.replace('|O3|', '|O2|')))
            self.assertFalse(approved(edge.replace('|full|', '|other|')))
            self.assertFalse(approved(edge.replace('module records', 'leaf')))
            closure.git(root, 'add', '.')
            closure.git(root, '-c', 'user.name=Test', '-c', 'user.email=test@example.test',
                        'commit', '-qm', 'Add probe without exemption')
            self.assertFalse(approved(edge))

    def test_reviewed_existing_probe_admits_only_its_unchanged_exact_edge(self):
        leaf = 'flint.java.io.unsupportedencodingexception'
        module = 'flint.java.io.interruptedioexception'
        row = f'link|java-io|{leaf}|throw-catch|O3|undeclared module records {module}'
        oz_row = row.replace('|O3|', '|Oz|')
        with tempfile.TemporaryDirectory() as temporary, patch.dict(closure.FIRST_OBJECT_ROWS, {row: True, oz_row: True}):
            root = Path(temporary)
            subprocess.run(['git', 'init', '-q', root], check=True)

            def commit(message):
                closure.git(root, 'add', '.')
                closure.git(root, '-c', 'user.name=Test', '-c', 'user.email=test@example.test',
                            'commit', '-qm', message)

            probe = root / 'framework/java-io/closure-probes' / leaf / 'throw-catch.json'
            probe.parent.mkdir(parents=True)
            entry = {'source': 'closure/unsupported.d', 'leaves': ['flint.java.io', 'flint.java.lang'], 'data': []}
            probe.write_text(json.dumps(entry))
            self.assertFalse(closure.may_seed_module_record(root, None, row, set()))
            baseline = root / closure.BASELINE
            baseline.parent.mkdir(parents=True)
            header = {'schema': closure.BASELINE_SCHEMA, 'source_commit': 'a' * 40}

            def write_baseline(violations):
                baseline.write_text(json.dumps(dict(header, violations=violations)))

            write_baseline([])
            commit('Seed the original probe')
            self.assertTrue(closure.may_seed_module_record(root, None, row, set()))
            self.assertTrue(closure.may_seed_module_record(root, None, oz_row, set()))
            self.assertFalse(closure.may_seed_module_record(root, None, row.replace('|O3|', '|O2|'), set()))
            self.assertFalse(closure.may_seed_module_record(root, None, row.replace('|throw-catch|', '|other|'), set()))
            self.assertFalse(closure.may_seed_module_record(root, None, row.replace('module records', 'leaf'), set()))
            legacy = row.replace(module, 'flint.java.util')
            self.assertFalse(closure.may_seed_module_record(root, None, legacy, {'flint.java.util'}))
            probe.write_text(json.dumps(dict(entry, source='closure/changed.d')))
            self.assertFalse(closure.may_seed_module_record(root, None, row, set()))
            probe.write_text(json.dumps(entry))
            write_baseline([row])
            commit('Approve this exact first-object edge')
            self.assertEqual(closure.baseline_growth(root, {row}), [])
            self.assertTrue(closure.check_violations({row}, {row}, release=True))
            self.assertTrue(closure.check_violations(set(), {row}))
            write_baseline([])
            commit('Retire the active debt')
            self.assertEqual(closure.baseline_growth(root, set()), [])
            self.assertTrue(closure.baseline_growth(root, {row}))

    def test_baseline_compares_each_commit_and_rejects_readded_violations(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            subprocess.run(['git', 'init', '-q', root], check=True)
            path = root / closure.BASELINE
            path.parent.mkdir(parents=True)
            violation = 'import|java|flint.java.lang|std.conv'

            def commit_baseline(violations):
                path.write_text(json.dumps({'schema': closure.BASELINE_SCHEMA,
                                            'source_commit': 'a' * 40, 'violations': violations}))
                closure.git(root, 'add', closure.BASELINE)
                closure.git(root, '-c', 'user.name=Test', '-c', 'user.email=test@example.test',
                            'commit', '-qm', 'Update baseline')

            commit_baseline([violation])
            self.assertEqual(closure.baseline_growth(root, {violation}), [])
            commit_baseline([])
            self.assertEqual(closure.baseline_growth(root, set()), [])
            self.assertIn('violation added in working tree', closure.baseline_growth(root, {violation})[0])
            self.assertEqual(len(closure.check_violations(set(), {violation})), 1)
            self.assertEqual(closure.check_violations({violation}, {violation}), [])
            self.assertEqual(len(closure.check_violations({violation}, {violation}, release=True)), 1)

    def test_baseline_groups_validate_their_rows(self):
        row = 'link|java-nio-numeric-buffers|flint.java.nio.intbuffer|cursor|O3|undeclared module records flint.java.nio.longbuffer'
        header = {'schema': closure.BASELINE_SCHEMA, 'source_commit': 'a' * 40, 'violations': []}

        def document(**group):
            body = {'decision': 'c' * 40, 'reason': 'batch scope', 'violations': [row]}
            body.update(group)
            return json.dumps(dict(header, groups={'batch-placement': body}))

        self.assertEqual(closure.baseline_entries(document()), {row})
        rows, grouped = closure.baseline_document(document())
        self.assertEqual((rows, grouped), (set(), {row: ('batch-placement', 'c' * 40)}))
        # Only module-record rows, a commit id, a reason, sorted unique rows and nothing listed twice.
        with self.assertRaises(ValueError):
            closure.baseline_entries(document(violations=['import|java|flint.java.lang|std.conv']))
        with self.assertRaises(ValueError):
            closure.baseline_entries(document(decision='latest'))
        with self.assertRaises(ValueError):
            closure.baseline_entries(document(reason=' '))
        with self.assertRaises(ValueError):
            closure.baseline_entries(document(violations=[row, row]))
        with self.assertRaises(ValueError):
            closure.baseline_entries(json.dumps(dict(header, violations=[row], groups={
                'batch-placement': {'decision': 'c' * 40, 'reason': 'batch scope', 'violations': [row]}})))
        with self.assertRaises(ValueError):
            closure.baseline_entries(json.dumps(dict(header, groups={'Batch': {}})))
        with self.assertRaises(ValueError):
            closure.baseline_entries(json.dumps(dict(header, extra=1)))

    def test_group_rows_need_their_decision_in_history_and_are_counted(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            subprocess.run(['git', 'init', '-q', root], check=True)
            path = root / closure.BASELINE
            path.parent.mkdir(parents=True)
            header = {'schema': closure.BASELINE_SCHEMA, 'source_commit': 'a' * 40, 'violations': []}

            def commit(message):
                closure.git(root, 'add', '.')
                closure.git(root, '-c', 'user.name=Test', '-c', 'user.email=test@example.test', 'commit', '-qm', message)
                return closure.git(root, 'rev-parse', 'HEAD').stdout.strip()

            path.write_text(json.dumps(header))
            decision = commit('Seed, and decide on batch placement')
            first = 'link|java-nio-numeric-buffers|flint.java.nio.intbuffer|cursor|O3|undeclared module records flint.java.nio.longbuffer'
            second = first.replace('|O3|', '|Oz|')

            def write(decided, rows):
                path.write_text(json.dumps(dict(header, groups={
                    'batch-placement': {'decision': decided, 'reason': 'batch scope', 'violations': rows}})))

            write(decision, [first, second])
            self.assertEqual(closure.baseline_growth(root, {first, second}), [])
            self.assertEqual(closure.baseline_group_counts(root), {'batch-placement': 2})
            write('d' * 40, [first])
            self.assertIn('not in history', closure.baseline_growth(root, {first})[0])
            write(decision, [first, second])
            commit('Seed the batch-placement group')
            self.assertEqual(closure.baseline_growth(root, {first, second}), [])
            # Dropping the group retires its rows; adding them back is new debt again.
            path.write_text(json.dumps(header))
            commit('Drop the group')
            self.assertEqual(closure.baseline_group_counts(root), {})
            write(decision, [first])
            self.assertIn('violation added in working tree', closure.baseline_growth(root, {first})[0])

    def test_legacy_module_records_can_seed_a_new_probe_only(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            subprocess.run(['git', 'init', '-q', root], check=True)
            path = root / closure.BASELINE
            path.parent.mkdir(parents=True)
            old = 'link|java|flint.java.lang|integer|O3|undeclared module records flint.java.util'
            new = 'link|java-time|flint.java.time.period|parse|O3|undeclared module records flint.java.util'
            path.write_text(json.dumps({'schema': closure.BASELINE_SCHEMA, 'source_commit': 'a' * 40,
                                        'violations': [old]}))
            closure.git(root, 'add', '.')
            closure.git(root, '-c', 'user.name=Test', '-c', 'user.email=test@example.test', 'commit', '-qm', 'Seed')
            manifest = root / 'framework/java-time/closure.json'
            manifest.parent.mkdir()
            manifest.write_text(json.dumps({'probes': {'flint.java.time.period': {
                'parse': {'leaves': ['flint.java.lang']},
            }}}))
            self.assertEqual(closure.baseline_growth(root, {old, new}), [])
            self.assertTrue(closure.baseline_growth(root, {old, new.replace('module records', 'leaf')}))
            closure.git(root, 'add', '.')
            closure.git(root, '-c', 'user.name=Test', '-c', 'user.email=test@example.test',
                        'commit', '-qm', 'Add probe without exemption')
            self.assertTrue(closure.baseline_growth(root, {old, new}))

    def test_discarded_sections_are_ignored_but_local_data_is_checked(self):
        linker_map = """Discarded input sections
 .text._D3std5regex4testFZv
                0x00000000 0x5 discarded.o
Linker script and memory map
.text           0x00000010 0x5
 .text._D3std4conv4testFZv
                0x00000010 0x5 retained.o
 .text._D5flint4java4time10__functionFZv
                0x00000018 0x5 retained.o
"""
        symbols = """0000000000000020 r _D5flint4java4time4data5zonesyG200h
0000000000000030 T _D5flint4java4time5parseFZv
0000000000000040 T _D5flint4java4time6format5printFZv
"""
        modules = {'flint.java.time', 'flint.java.time.format', 'flint.java.time.data'}
        retained = closure.map_symbols(linker_map) | closure.defined_symbols(symbols)
        problems = closure.violations(retained, modules, {'flint.java.time'}, set())
        self.assertEqual(list(problems), ['banned Phobos std.conv', 'undeclared data flint.java.time.data',
                                          'undeclared leaf flint.java.time.format'])
        problems = closure.violations(retained, modules, modules - {'flint.java.time.data'}, {'flint.java.time.data'})
        self.assertEqual(list(problems), ['banned Phobos std.conv'])

    def test_lld_map_and_malformed_map(self):
        self.assertEqual(closure.map_symbols('VMA LMA Size Align Out In Symbol\n'
                                             ' 40 40 3 1          _D3std3uni4testFZv\n'),
                         {'_D3std3uni4testFZv'})
        with self.assertRaisesRegex(ValueError, 'linker map'):
            closure.map_symbols('Discarded input sections\n .text._D3std3uni4testFZv')

    def test_archive_trigger_follows_weak_instance_back_to_the_probe(self):
        linker_map = """Archive member included to satisfy reference by file (symbol)

libphobos.a(uni.o)
                /tmp/probe.o (symbol from plugin) (_D3std3uni4testFZv)
libphobos.a(curl.o)
                libphobos.a(uni.o) (_D4core8internal17arrayResizeSymbolFZv)
libphobos.a(curl.o)
                libphobos.a(uni.o) (_D3std3net4curl4testFZv)

Discarded input sections
"""
        triggers = closure.phobos_triggers(linker_map, {'std.uni', 'std.net'})
        self.assertEqual(triggers['std.net']['object'], 'probe.o')
        self.assertEqual(triggers['std.net']['symbol'], '_D3std3uni4testFZv')
        self.assertEqual(triggers['std.net']['archive_member'], 'libphobos.a(curl.o)')

    def test_module_record_exception_does_not_allow_code_from_same_leaf(self):
        module = 'flint.java.time'
        record = '_D5flint4java4time11__moduleRefZ'
        function = '_D5flint4java4time5parseFZv'
        existing = closure.violations({record}, {module}, set(), set())
        self.assertEqual(existing, {'undeclared module records flint.java.time': record})
        leaking = closure.violations({record, function}, {module}, set(), set())
        self.assertEqual(closure.check_violations(set(leaking), set(existing)),
                         ['new violation: undeclared leaf flint.java.time'])

    def test_only_exact_fixture_module_records_are_exempt(self):
        aggregate = 'flint.java'
        other = 'flint.java.text'
        module = 'flint.java.nio.buffer_state_probe'
        prefix = closure.mangle_prefix(module)
        own = prefix + '11__moduleRefZ'
        own_info = prefix + '12__ModuleInfoZ.llvm.0'
        helper = prefix + '6helperFZv'
        aggregate_record = closure.mangle_prefix(aggregate) + '11__moduleRefZ'
        other_record = closure.mangle_prefix(other) + '11__moduleRefZ'
        phobos = '_D3std3uni4testFZv'
        modules = {aggregate, other}
        symbols = {own, own_info, helper, aggregate_record, other_record, phobos}

        findings = closure.violations(symbols, modules, set(), set(), probe_module=module)
        self.assertEqual(findings, {
            'banned Phobos std.uni': phobos,
            'undeclared leaf flint.java': helper,
            'undeclared module records flint.java': aggregate_record,
            'undeclared module records flint.java.text': other_record,
        })
        with self.assertRaisesRegex(ValueError, 'probe module is a registered JDK module'):
            closure.violations(symbols, modules, set(), set(), probe_module=aggregate)

    def test_repeated_module_segments_resolve_identifier_backreferences(self):
        root = 'flint.java.util.regex'
        internal = root + '.internal.regex'
        function = '_D5flint4java4util5regex8internalQp10FrameStack4pushMFZv'
        record = '_D5flint4java4util5regex8internalQp11__moduleRefZ.llvm.0'
        modules = {root, internal}
        self.assertEqual(closure.violations({function, record}, modules, {root}, set()),
                         {f'undeclared leaf {internal}': function, f'undeclared module records {internal}': record})
        self.assertEqual(closure.violations({function, record}, modules, {internal}, set()), {})

        nested = root + '.abcdefghijklmnopqrstuvwxy.regex'
        long_backref = '_D5flint4java4util5regex25abcdefghijklmnopqrstuvwxyQBh4testFZv'
        self.assertEqual(closure.violations({long_backref}, {root, nested}, {root}, set()),
                         {f'undeclared leaf {nested}': long_backref})

    def test_loadable_sections_exclude_padding_and_thread_local_bss(self):
        sections = """
  [ 1] .text            PROGBITS 00004000 004000 000020 00 AX  0   0  8
  [ 2] .rodata          PROGBITS 00009000 009000 000012 00  A  0   0  8
  [ 3] .bss             NOBITS   0000a000 00a000 000fff 00 WA  0   0  8
  [ 4] .tbss            NOBITS   0000b000 00a000 000800 00 WAT 0   0  8
  [ 5] .debug_info      PROGBITS 00000000 00a000 000080 00     0   0  1
"""
        self.assertEqual(closure.loadable_section_bytes(sections), 0x1031)
        with self.assertRaisesRegex(ValueError, 'loadable'):
            closure.loadable_section_bytes('no section headers')

    def test_structural_bans_match_import_families(self):
        self.assertEqual(closure.banned_imports('module flint.java.a;\n'
                                               'static import n = std.net.curl;\n'
                                               'void render() { import std.format : format; }\n'
                                               'alias Convert = imported!("std.conv");\n'
                                               '// import std.file;\n'
                                               'import std.utf : decode;\n'),
                         ['std.conv', 'std.format', 'std.net.curl'])

    def test_new_public_leaf_cannot_be_omitted_from_manifest(self):
        with tempfile.TemporaryDirectory() as directory:
            package = Path(directory)
            source = package / 'source/flint/java'
            source.mkdir(parents=True)
            (source / 'package.d').write_text('module flint.java;\npublic import flint.java.sample;\n@safe:\n')
            (source / 'sample.d').write_text('module flint.java.sample;\n@safe:\nint example() { return 1; }\n')
            (package / 'closure.json').write_text('{"schema": "flint.jdk-closure/1", "probes": {}}')
            modules = closure.source_modules(package)
            with self.assertRaisesRegex(ValueError, 'missing probes for flint.java.sample'):
                closure.read_manifest(package, modules)

    def test_independent_probe_files_can_share_a_leaf_with_legacy_entries(self):
        with tempfile.TemporaryDirectory() as directory:
            package = Path(directory)
            leaf = 'flint.java.sample'
            fragments = package / 'closure-probes' / leaf
            fragments.mkdir(parents=True)
            fixtures = package / 'closure'
            fixtures.mkdir()
            first = {'source': 'closure/first.d', 'leaves': [], 'data': []}
            second = {'source': 'closure/second.d', 'leaves': [], 'data': []}
            for name in ('first', 'second'):
                (fixtures / f'{name}.d').write_text(f'import {leaf};\n')
            (fragments / 'second.json').write_text(json.dumps(second))
            self.assertEqual(closure.read_manifest(package, {leaf: True}), {leaf: {'second': second}})

            manifest = package / 'closure.json'
            manifest.write_text(json.dumps({'schema': closure.SCHEMA, 'probes': {leaf: {'first': first}}}))
            self.assertEqual(closure.read_manifest(package, {leaf: True}), {leaf: {'first': first, 'second': second}})

            (fragments / 'first.json').write_text(json.dumps(first))
            with self.assertRaisesRegex(ValueError, 'duplicate probe record'):
                closure.read_manifest(package, {leaf: True})
            (fragments / 'first.json').unlink()
            (fragments / 'second.json').write_text(json.dumps(first))
            with self.assertRaisesRegex(ValueError, 'duplicate probe source'):
                closure.read_manifest(package, {leaf: True})

    def test_probe_files_preserve_identity_in_baseline_history(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            subprocess.run(['git', 'init', '-q', root], check=True)
            package = root / 'framework/java-time'
            leaf = 'flint.java.time.sample'
            path = package / 'closure-probes' / leaf / 'sample.json'
            path.parent.mkdir(parents=True)
            entry = {'source': 'closure/sample.d', 'leaves': ['flint.java.lang'], 'data': []}
            legacy = package / 'closure.json'
            legacy.write_text(json.dumps({'schema': closure.SCHEMA, 'probes': {leaf: {'sample': entry}}}))
            closure.git(root, 'add', '.')
            closure.git(root, '-c', 'user.name=Test', '-c', 'user.email=test@example.test',
                        'commit', '-qm', 'Add legacy probe')
            legacy.unlink()
            path.write_text(json.dumps(entry))
            self.assertEqual(closure.probe_record(root, None, 'java-time', leaf, 'sample'), entry)
            row = f'link|java-time|{leaf}|sample|O3|undeclared module records flint.java.util'
            self.assertFalse(closure.may_seed_module_record(root, None, row, {'flint.java.util'}))

            closure.git(root, 'add', '-A')
            closure.git(root, '-c', 'user.name=Test', '-c', 'user.email=test@example.test',
                        'commit', '-qm', 'Move probe to its own file')
            self.assertEqual(closure.probe_record(root, 'HEAD', 'java-time', leaf, 'sample'), entry)
            self.assertFalse(closure.may_seed_module_record(root, 'HEAD', row, {'flint.java.util'}))

    def test_selective_reexport_from_a_leaf_still_needs_a_probe(self):
        with tempfile.TemporaryDirectory() as temporary:
            package = Path(temporary)
            source = package / 'source/flint/java'
            source.mkdir(parents=True)
            (source / 'object.d').write_text('module flint.java.object;\n'
                                            'public import flint.engine.aot.any : Any;\n@safe:\n')
            self.assertEqual(closure.source_modules(package), {'flint.java.object': True})

    @unittest.skipUnless(sys.platform.startswith('linux') and all(shutil.which(tool)
                         for tool in ('dub', 'ldc2', 'readelf', 'nm')), 'requires the ELF probe toolchain')
    def test_abstract_leaf_can_use_a_concrete_probe_only_with_real_coverage(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            package = root / 'framework/java'
            modules = package / 'source/flint/java'
            for directory in (root / 'policy', modules, package / 'closure'):
                directory.mkdir(parents=True)
            (root / 'dub.sdl').write_text('name "flint"\ntargetType "none"\nsubPackage "framework/java"\n')
            (package / 'dub.sdl').write_text('name "java"\ntargetType "library"\n')
            (root / 'policy/framework.json').write_text('{"modules":{"java":{"directory":"framework/java"}}}')
            base, child = 'flint.java.buffer', 'flint.java.bytebuffer'
            base_source = modules / 'buffer.d'
            abstract_base = (
                f'module {base};\n@safe:\nabstract class Buffer {{\n'
                '    protected this() {}\n'
                '    int position(int n) { return n + stride(); }\n'
                '    int snapshot()() { return stride(); }\n'
                '    abstract int stride();\n'
                '}\n'
            )
            base_source.write_text(abstract_base)
            child_source = modules / 'bytebuffer.d'
            concrete_child = (
                f'module {child};\nimport {base} : Buffer;\n@safe:\n'
                'final class ByteBuffer : Buffer {\n'
                '    override int stride() { return 1; }\n'
                '    static ByteBuffer allocate() { return new ByteBuffer; }\n'
                '}\n'
            )
            child_source.write_text(concrete_child)
            fixture = package / 'closure/cursor.d'
            use_buffer = (f'module cursor;\nimport {child} : ByteBuffer;\n@safe:\n'
                          'int main(string[] args) { return ByteBuffer.allocate().position(cast(int) args.length); }\n')
            fixture.write_text(use_buffer)
            covering = {'leaf': child, 'probe': 'cursor', 'abstract_type': 'Buffer', 'concrete_type': 'ByteBuffer'}
            fragments = {
                base: {'covered_by': covering},
                child: {'source': 'closure/cursor.d', 'leaves': [base], 'data': []},
            }
            for leaf, entry in fragments.items():
                path = package / closure.PROBE_DIRECTORY / leaf / 'cursor.json'
                path.parent.mkdir(parents=True)
                path.write_text(json.dumps(entry))
            with patch.object(closure, 'ROOT', root), patch.object(closure, 'copy_workspace',
                                                                  lambda dest: shutil.copytree(root, dest)):
                report = closure.audit('java', None)
                concrete = report[child]['cursor']
                self.assertEqual(set(concrete), {'O3', 'Oz'})
                self.assertTrue(all(not result['violations'] for result in concrete.values()))
                for result in concrete.values():
                    self.assertTrue(result['covers'][base + '/cursor'].startswith(closure.mangle_prefix(base)))

                base_source.write_text(abstract_base.replace('protected this()', 'public this()'))
                with self.assertRaisesRegex(closure.BuildError, 'public constructor'):
                    closure.audit('java', None)

                base_source.write_text(abstract_base.replace('    abstract int stride();',
                    '    abstract int stride();\n    static Buffer factory() { return null; }'))
                with self.assertRaisesRegex(closure.BuildError, 'public factory'):
                    closure.audit('java', None)

                base_source.write_text(abstract_base.replace('    abstract int stride();',
                    '    abstract int stride();\n    static Buffer factory()() { return null; }'))
                with self.assertRaisesRegex(closure.BuildError, 'public factory'):
                    closure.audit('java', None)

                base_source.write_text(abstract_base)
                child_source.write_text(concrete_child.replace('class ByteBuffer : Buffer', 'class ByteBuffer')
                                                     .replace('override int stride', 'int stride'))
                with self.assertRaisesRegex(closure.BuildError, 'needs a concrete subclass'):
                    closure.audit('java', None)

                child_source.write_text(concrete_child)
                fixture.write_text(use_buffer.replace('@safe:', f'import {base} : Buffer;\n@safe:'))
                with self.assertRaisesRegex(ValueError, 'probe must import only the JDK leaf'):
                    closure.audit('java', None)

                fixture.write_text(use_buffer.replace('ByteBuffer.allocate().position(cast(int) args.length)',
                                                      'cast(int) args.length'))
                with self.assertRaisesRegex(closure.BuildError, 'no retained Buffer'):
                    closure.audit('java', None)

    @unittest.skipUnless(sys.platform.startswith('linux') and all(shutil.which(tool)
                         for tool in ('dub', 'dmd', 'ldc2', 'readelf', 'nm')), 'requires the ELF probe toolchain')
    def test_real_thinlto_links_report_undeclared_data_in_both_profiles(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary) / 'workspace'
            package = root / 'framework/java'
            modules = package / 'source/flint/java'
            for directory in (root / 'policy', modules / 'data', package / 'closure'):
                directory.mkdir(parents=True)
            (root / 'dub.sdl').write_text('name "flint"\ntargetType "none"\nsubPackage "framework/java"\n')
            (package / 'dub.sdl').write_text('name "java"\ntargetType "library"\n'
                                             'versions "FlintNativeWitness" platform="linux"\n')
            (root / 'policy/framework.json').write_text(
                '{"modules":{"java":{"directory":"framework/java","dependencies":[]}}}')
            (root / 'policy/packages.json').write_text('{"packages":{}}')
            (modules / 'data/table.d').write_text('module flint.java.data.table;\n@safe:\n'
                                                  'immutable int[6] values = [7, 5, 2, 8, 4, 0];\n')
            (modules / 'package.d').write_text('module flint.java;\npublic import flint.java.sample;\n@safe:\n')
            (modules / 'sample.d').write_text('module flint.java.sample;\n@safe:\n'
                'version (FlintNativeWitness) {} else static assert(0, "missing native DUB version");\n'
                'int lookup(size_t index) { import flint.java.data.table : values; return values[index % values.length]; }\n')
            (package / 'closure/sample.d').write_text('module flint.java.sample_probe;\n'
                                                      'import flint.java.sample : lookup;\n@safe:\n'
                                                      'int main(string[] args) { return lookup(args.length); }\n')
            entry = {'source': 'closure/sample.d', 'leaves': [], 'data': []}
            document = {'schema': closure.SCHEMA, 'probes': {'flint.java.sample': {'sample': entry}}}
            manifest = package / 'closure.json'
            with patch.object(closure, 'ROOT', root), patch.object(closure, 'copy_workspace',
                                                                  lambda dest: shutil.copytree(root, dest)):
                manifest.write_text(json.dumps(document))
                report = closure.audit('java', None)['flint.java.sample']['sample']
                self.assertEqual(set(report), {'O3', 'Oz'})
                for profile in report.values():
                    self.assertIn('undeclared data flint.java.data.table', profile['violations'])
                    self.assertGreater(profile['loadable_bytes'], 0)
                entry['data'].append('flint.java.data.table')
                fragment = package / 'closure-probes/flint.java.sample/sample.json'
                fragment.parent.mkdir(parents=True)
                fragment.write_text(json.dumps(entry))
                manifest.unlink()
                report = closure.audit('java', None)['flint.java.sample']['sample']
                for profile in report.values():
                    self.assertFalse(profile['violations'])
                control_dir = package / 'closure-controls'
                control_dir.mkdir()
                (control_dir / 'minimal.d').write_text(
                    'module app;\n@safe:\nint main(string[] args) { return cast(int) args.length & 127; }\n')
                (package / 'leaf-budgets.json').write_text(json.dumps({
                    'flint.java.sample': {'control': 'framework/java/closure-controls/minimal.d',
                                          'incremental_linked_bytes': 0, 'template_instances': 100}}))
                output = io.StringIO()
                with (patch.object(sys, 'argv', ['jdk_link_closure.py', '--package', 'java']),
                      patch.object(closure, 'baseline_at', return_value=set()),
                      patch.object(closure, 'baseline_growth', return_value=[]),
                      contextlib.redirect_stdout(output)):
                    self.assertEqual(closure.main(), 1)
                result = json.loads(output.getvalue())
                budget = result['budgets']['flint.java.sample']['sample']
                self.assertEqual(budget['control'], 'framework/java/closure-controls/minimal.d')
                self.assertEqual(len(result['problems']), 2)
                self.assertEqual(result['budget_problems'], result['problems'])
                for profile, actual in budget['profiles'].items():
                    self.assertGreater(actual['incremental_linked_bytes'], 0)
                    self.assertTrue(any(profile in problem for problem in result['problems']))


class CommittedBlobsTests(unittest.TestCase):
    def test_batched_lookups_read_what_git_show_reads(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            subprocess.run(['git', 'init', '-q'], cwd=root, check=True)
            (root / 'dir').mkdir()
            (root / 'dir/a.json').write_bytes('{"x": "\u00e9"}\r\nend\n'.encode())
            (root / 'b.txt').write_text('')
            subprocess.run(['git', 'add', '.'], cwd=root, check=True)
            subprocess.run(['git', '-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'one'], cwd=root,
                           check=True)
            head = subprocess.run(['git', 'rev-parse', 'HEAD'], cwd=root, capture_output=True, text=True).stdout.strip()
            blobs = closure.CommittedBlobs()
            try:
                for commit, path in ((head, 'dir/a.json'), (head, 'b.txt'), (head, 'missing'), (head + '^', 'b.txt'),
                                     (head, 'dir'), ('HEAD', 'dir/a.json')):
                    shown = subprocess.run(['git', 'show', f'{commit}:{path}'], cwd=root, capture_output=True,
                                           text=True)
                    self.assertEqual(blobs.text(root, commit, path), shown.stdout if shown.returncode == 0 else None,
                                     (commit, path))
                (root / 'b.txt').write_text('two')
                subprocess.run(['git', '-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qam', 'two'], cwd=root,
                               check=True)
                self.assertEqual(blobs.text(root, 'HEAD', 'b.txt'), 'two')  # a moving name is never cached
            finally:
                blobs.close()


class ParallelProbeBuildTests(unittest.TestCase):
    """FLINT_PROBE_JOBS > 1 builds probes on workers with workspaces of their own (coordinator, 2026-12-03)."""

    def plan(self, count=6):
        return [closure.ProbeBuild(f'.jdk-{profile}-{index}', None if index == 0 else 'java', Path(f'{index}.d'),
                                   profile) for profile in ('O3', 'Oz') for index in range(count)]

    def builds(self, plan, jobs, fail=(), delay=None):
        import threading
        import time as clock
        lock = threading.Lock()
        log, made = [], []

        def build(item, workspace):
            if delay:
                clock.sleep(delay(item))
            with lock:
                log.append((item.directory, workspace))
            if item.directory in fail:
                raise closure.BuildError(f'{item.directory} failed')
            return item.directory.upper(), workspace

        def new_workspace():
            with lock:
                made.append(Path(f'/w{len(made) + 1}'))
                return made[-1]
        return closure.ProbeBuilds(plan, build, jobs, Path('/w0'), new_workspace), log, made

    def test_one_job_builds_lazily_in_the_audit_workspace(self):
        plan = self.plan()
        built, log, made = self.builds(plan, 1)
        built.start()
        self.assertEqual(log, [])
        for item in plan:
            self.assertEqual(built.result(item.directory), (item.directory.upper(), Path('/w0')))
        self.assertEqual([directory for directory, _ in log], [item.directory for item in plan])
        self.assertEqual(made, [])

    def test_workers_each_build_in_their_own_workspace_and_results_keep_plan_order(self):
        plan = self.plan(12)
        built, log, made = self.builds(plan, 4, delay=lambda item: 0.01 * (hash(item.directory) % 3))
        built.start()
        self.assertEqual(len(made), 3)  # the first worker builds in the audit's workspace
        self.assertEqual(sorted(directory for directory, _ in log), sorted(item.directory for item in plan))
        self.assertEqual([built.result(item.directory)[0] for item in plan], [item.directory.upper() for item in plan])
        by_workspace = {}
        for directory, workspace in log:
            by_workspace.setdefault(workspace, []).append(directory)
        self.assertEqual(set(by_workspace), {Path('/w0'), *made})

    def test_workers_prefer_a_profile_in_proportion(self):
        built, _, _ = self.builds(self.plan(10), 5)
        self.assertEqual(built.homes(), ['O3', 'Oz', 'O3', 'Oz', 'O3'])
        built, _, _ = self.builds(self.plan(10)[:15], 3)  # ten O3 builds, five Oz
        self.assertEqual(built.homes(), ['O3', 'O3', 'Oz'])
        built, _, _ = self.builds(self.plan(10)[:12], 3)  # ten O3 builds, two Oz: one closure each
        self.assertEqual(built.homes(), ['O3', 'O3', 'O3'])

    def test_the_first_failure_in_plan_order_is_raised_whatever_failed_first(self):
        plan = self.plan(8)
        late, early = plan[3].directory, plan[10].directory
        # The later item in plan order fails at once, the earlier one only after a while.
        built, _, _ = self.builds(plan, 4, fail={late, early},
                                  delay=lambda item: 0.2 if item.directory == late else 0.0)
        built.start()
        for item in plan[:3]:
            built.result(item.directory)
        with self.assertRaisesRegex(closure.BuildError, late):
            built.result(late)

    def test_a_failure_stops_the_workers_and_the_rest_builds_lazily(self):
        plan = self.plan(8)
        built, log, _ = self.builds(plan, 2, fail={plan[0].directory, plan[1].directory})
        built.start()
        self.assertLess(len(log), len(plan))
        with self.assertRaisesRegex(closure.BuildError, plan[0].directory):
            built.result(plan[0].directory)

    def test_directories_are_unique(self):
        with self.assertRaises(ValueError):
            self.builds(self.plan()[:2] * 2, 2)

    def test_probe_jobs_follows_the_environment(self):
        with patch.dict('os.environ', {'FLINT_PROBE_JOBS': '1'}):
            self.assertEqual(closure.probe_jobs(400), 1)
        with patch.dict('os.environ', {'FLINT_PROBE_JOBS': '7'}):
            self.assertEqual(closure.probe_jobs(400), 7)

    def test_the_audit_report_does_not_depend_on_the_job_count(self):
        """The whole audit with a fake build whose bytes and symbols depend only on the probe and profile, and whose
        timing varies: the JSON output for one job and for four is byte for byte the same."""
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            package = root / 'framework/java'
            modules = package / 'source/flint/java'
            for directory in (root / 'policy', modules / 'internal', package / 'closure'):
                directory.mkdir(parents=True)
            (root / 'policy/framework.json').write_text('{"modules":{"java":{"directory":"framework/java"}}}')
            (modules / 'internal/shared.d').write_text('module flint.java.internal.shared;\n@safe:\n')
            budgets = {}
            for index in range(6):
                leaf = f'flint.java.sample{index}'
                (modules / f'sample{index}.d').write_text(f'module {leaf};\n@safe:\nint run() {{ return 1; }}\n')
                (package / f'closure/sample{index}.d').write_text(f'module probe{index};\nimport {leaf};\n')
                fragment = package / closure.PROBE_DIRECTORY / leaf / 'case.json'
                fragment.parent.mkdir(parents=True)
                fragment.write_text(json.dumps({'source': f'closure/sample{index}.d', 'leaves': [], 'data': []}))
                if index % 2:
                    budgets[leaf] = {'incremental_linked_bytes': 400, 'template_instances': 9}
            (package / 'leaf-budgets.json').write_text(json.dumps(budgets))
            (root / closure.BASELINE).write_text(json.dumps({'schema': closure.BASELINE_SCHEMA,
                                                             'source_commit': 'a' * 40, 'violations': []}))
            record = closure.mangle_prefix('flint.java.internal.shared') + '11__moduleRefZ'
            code = closure.mangle_prefix('flint.java.internal.shared') + '4workFZv'

            def build(workspace, directory, package_name, source, flags, evidence):
                import random
                import time as clock
                clock.sleep(random.random() / 50)
                name = directory.name
                if name.startswith('.jdk-control-'):
                    return 1000 + len(flags), set(), ''
                index = int(name.split('sample')[1][0])
                own = closure.mangle_prefix(f'flint.java.sample{index}') + '3runFZi'
                return 1100 + 37 * index + len(flags), {own, record} | ({code} if index == 4 else set()), ''

            def templates(workspace, package_name, entries, budgets, evidence):
                for leaf, row in budgets.items():
                    yield leaf, 'case', {'limits': {key: row[key] for key in sorted(closure.LEAF_BUDGET_METRICS)},
                                         'control': None, 'profiles': {}, 'template_compile': 'joint',
                                         'template_instances': 7, 'template_detail': {'joint': 7}}
            outputs = []
            for jobs in ('1', '4'):
                output = io.StringIO()
                with (patch.object(closure, 'ROOT', root), patch.object(closure, 'copy_workspace', lambda dest: None),
                      patch.object(closure, 'native_profiles', return_value={'O3': ['-O3'], 'Oz': ['-Oz', '-x']}),
                      patch.object(closure, 'build_probe', build),
                      patch.object(closure, 'measure_leaf_templates', templates),
                      patch.dict('os.environ', {'FLINT_PROBE_JOBS': jobs}),
                      patch.object(sys, 'argv', ['jdk_link_closure.py', '--package', 'java']),
                      contextlib.redirect_stdout(output)):
                    outputs.append((closure.main(), output.getvalue()))
            self.assertEqual(outputs[0], outputs[1])
            self.assertEqual(outputs[0][0], 1)  # sample4 links shared code: a real violation in both
            report = json.loads(outputs[0][1])
            self.assertEqual(list(report['probes']), [f'flint.java.sample{index}' for index in range(6)])


if __name__ == '__main__':
    unittest.main()
