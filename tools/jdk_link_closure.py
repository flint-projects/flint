#!/usr/bin/env python3
"""Audit JDK public API probes under the canonical O3 and Oz ThinLTO profiles."""
import argparse
import atexit
import collections
import functools
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
from pathlib import Path
from typing import NamedTuple

from d_source import declared_module, imported_modules, tokens
from measure_builds import (copy_workspace, dub_invocation, elf_loadable_bytes, native_profiles, probe_jobs,
                            template_instances)
from request_allocation_ratchet import git
from workspace import dependencies, package_repos

ROOT = Path(__file__).resolve().parents[1]
SCHEMA = 'flint.jdk-closure/1'
PROBE_DIRECTORY = 'closure-probes'
LEAF_BUDGET_METRICS = {'incremental_linked_bytes', 'template_instances'}
BANNED_PHOBOS = tuple('std.' + family for family in (
    'format', 'conv', 'uni', 'regex', 'socket', 'net', 'process', 'file', 'path',
    'datetime', 'json', 'parallelism', 'concurrency',
))
JDK_ROOTS = ('flint.java', 'flint.javax')
DATA_COMPONENT = 'data'
PRIVATE_COMPONENTS = {'ffi', 'internal', 'sys'}
BASELINE = 'framework/java/closure-baseline.json'
BASELINE_SCHEMA = 'flint.jdk-closure-baseline/1'
LEGACY_RECORD = re.compile(r'link\|(java(?:-[a-z0-9-]+)?)\|(flint\.java\w*(?:\.\w+)+)\|'
                           r'([a-z][a-z0-9-]*)\|(?:O3|Oz)\|undeclared module records (flint\.java(?:\.\w+)+)')
# First-object placement rows reviewed before ADR-036. The live allowances (exact archive admission and section
# receipts) are retired: every one of these leaves has a byte budget, so the placed module records are no longer
# violations and their bytes are capped in incremental_linked_bytes. The rows stay so the baseline ratchet can
# replay the history that seeded them; True marks a row admitted for an existing, unchanged probe.
FIRST_OBJECT_ROWS = {
    f'link|{package}|{leaf}|{probe}|{profile}|undeclared module records {module}': existing
    for package, leaf, probe, module, existing in (
        ('java-concurrent-exec', 'flint.java.util.concurrent.executor', 'dispatch',
         'flint.java.util.concurrent.executionexception', False),
        ('java-concurrent-sync', 'flint.java.util.concurrent.atomic.doubleadder', 'operations',
         'flint.java.util.concurrent.atomic.atomicmarkablereference', False),
        ('java-concurrent-sync', 'flint.java.util.concurrent.atomic.longadder', 'operations',
         'flint.java.util.concurrent.atomic.atomicmarkablereference', False),
        ('java-concurrent-sync', 'flint.java.util.concurrent.brokenbarrierexception', 'construct',
         'flint.java.util.concurrent.atomic.atomicmarkablereference', True),
        # The barrier probe's first archive object was AtomicReference until AtomicMarkableReference sorted first.
        ('java-concurrent-sync', 'flint.java.util.concurrent.brokenbarrierexception', 'construct',
         'flint.java.util.concurrent.atomic.atomicreference', True),
        ('java-io', 'flint.java.io.unsupportedencodingexception', 'throw-catch',
         'flint.java.io.interruptedioexception', True),
        ('java-net', 'flint.java.net.urldecoder', 'named-charset', 'flint.java.io.interruptedioexception', False),
        ('java-net', 'flint.java.net.urlencoder', 'named-charset', 'flint.java.io.interruptedioexception', False),
        ('java-nio', 'flint.java.nio.bufferunderflowexception', 'underflow',
         'flint.java.nio.bufferoverflowexception', True),
        ('java-nio', 'flint.java.nio.invalidmarkexception', 'reset-without-mark',
         'flint.java.nio.bufferoverflowexception', False),
        ('java-nio', 'flint.java.nio.readonlybufferexception', 'write-read-only',
         'flint.java.nio.bufferoverflowexception', False),
        ('java-security', 'flint.java.security.providerexception', 'message',
         'flint.java.security.generalsecurityexception', False),
        ('java-util', 'flint.java.util.scanner', 'tokens', 'flint.java.util.hexformat', False),
        ('java-util', 'flint.java.util.stringjoiner', 'full', 'flint.java.util.hexformat', False),
        ('java-zip', 'flint.java.util.zip.dataformatexception', 'catch', 'flint.java.util.zip.checksum', False),
    )
    for profile in ('O3', 'Oz')
}
# The original Character generator keeps these tables beside the public functions.
# New tables belong in data modules so the checker can identify them by module owner.
CHARACTER_TABLES = {f'flint.java.character.{name}' for name in (
    'lowerRuns', 'upperRuns', 'upperCaseRanges', 'letterRanges',
    'uppercaseLetterRanges', 'lowercaseLetterRanges', 'numberRanges',
)}
SYMBOL = re.compile(r'(?<![\w])_D[0-9][\w$]*(?:\.[\w$]+)*')
IDENTIFIER = re.compile(r'[0-9]+|Q([A-Z]*[a-z])')


class BuildError(RuntimeError):
    """A probe did not produce the evidence the audit needs."""


def is_jdk_package(name):
    return name == 'java' or name.startswith('java-')


def under(name, prefix):
    return name == prefix or name.startswith(prefix + '.')


def is_jdk_module(name):
    return any(under(name, root) for root in JDK_ROOTS)


def is_data(name):
    return name in CHARACTER_TABLES or DATA_COMPONENT in name.split('.')[2:]


def source_imports(source):
    stream = list(tokens(source))
    names = set(imported_modules(stream))
    # D's imported!"module.name" idiom uses a string literal in place of an import declaration.
    values = [token.value for token in stream]
    for index in range(len(stream) - 2):
        if values[index:index + 2] != ['imported', '!']:
            continue
        literal = index + 2 + (values[index + 2] == '(')
        if literal < len(stream) and values[literal] == '<literal>':
            match = re.match(r'r?(["`])([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)\1', source[stream[literal].offset:])
            if match:
                names.add(match[2])
    return names


def banned_imports(source):
    return sorted(name for name in source_imports(source)
                  if name in ('std', 'std.all') or any(under(name, family) for family in BANNED_PHOBOS))


def map_symbols(text):
    """Use the live part of an ELF linker map. GNU ld lists discarded sections above it."""
    marker = 'Linker script and memory map\n'
    if marker in text:
        contents = text.split(marker, 1)[1]
    elif re.match(r'^\s*VMA\s+LMA\s+Size\s+Align\s+Out\s+In\s+Symbol\s*$', text.split('\n', 1)[0]):
        contents = text.split('\n', 1)[-1]
    else:
        raise ValueError('unrecognized ELF linker map')
    if not contents.strip():
        raise ValueError('empty ELF linker map')
    return set(SYMBOL.findall(contents))


def phobos_triggers(text, families):
    """Trace GNU ld's archive selection back to the first referring object and symbol."""
    heading = 'Archive member included to satisfy reference by file (symbol)\n'
    if not families or not text.startswith(heading):
        return {}
    section = text[len(heading):].lstrip('\n').split('\n\n', 1)[0]
    records = re.findall(r'^([^\s].*\([^()]+\))\n[ \t]+(.+) \(([^()\s]+)\)$', section, re.MULTILINE)
    prefixes = {mangle_prefix(family): family for family in families}
    causes, triggers = {}, {}
    for member, referring, symbol in records:
        referring = referring.removesuffix(' (symbol from plugin)')
        origin = causes.get(referring, (Path(referring).name, symbol))
        origin = causes.setdefault(member, origin)
        # LLVMgold sometimes names the referring archive member without the archive's path.
        causes.setdefault(member.rsplit('(', 1)[1][:-1], origin)
        for prefix, family in prefixes.items():
            if symbol.startswith(prefix):
                triggers.setdefault(family, {'object': origin[0], 'symbol': origin[1],
                                             'archive_member': Path(member).name})
    return triggers


def defined_symbols(text):
    """GNU ld's map can omit local symbols after ThinLTO internalizes them."""
    rows = re.findall(r'^\s*[\da-fA-F]+\s+\w\s+(\S+)$', text, re.MULTILINE)
    if not rows:
        raise ValueError('missing defined symbols in probe executable')
    return {name for name in rows if SYMBOL.fullmatch(name)}


def mangle_prefix(name):
    return '_D' + ''.join(f'{len(part)}{part}' for part in name.split('.'))


def symbol_owner(symbol, modules):
    """Find the longest module in the leading D ABI name, without parsing the signature."""
    parts, emitted = [], {}
    cursor, owner = 2, None  # Skip the _D linkage prefix.
    while token := IDENTIFIER.match(symbol, cursor):
        end = token.end()
        if backreference := token[1]:
            distance = 0
            for digit in backreference:
                distance = 26 * distance + ord(digit.lower()) - ord('a')
            identifier = emitted.get(cursor - distance)
            if identifier is None:
                break  # Type backreferences do not name a module component.
        else:
            start = end
            end += int(token[0])
            if start == end or end > len(symbol):
                break
            identifier = symbol[start:end]
            emitted[cursor] = identifier
        cursor = end
        parts.append(identifier)
        name = '.'.join(parts)
        if name in modules:
            owner = name, cursor
    return owner


def is_module_record(symbol, end):
    return symbol[end:].partition('.')[0] in ('11__moduleRefZ', '12__ModuleInfoZ')


def violations(symbols, modules, leaves, data, *, probe_module=None):
    """Attribute to the longest known module. A type name in a signature is only a reference."""
    if probe_module in modules:
        raise ValueError(f'{probe_module}: probe module is a registered JDK module')
    owners = set(modules) | {probe_module} if probe_module else modules
    families = {mangle_prefix(name): name for name in BANNED_PHOBOS}
    roots = tuple(mangle_prefix(name) for name in JDK_ROOTS)
    problems = {}
    for symbol in sorted(symbols):
        if symbol.startswith('_D3std'):
            family = next((name for prefix, name in families.items() if symbol.startswith(prefix)), None)
            if family:
                problems.setdefault(f'banned Phobos {family}', symbol)
        if not symbol.startswith(roots):
            continue
        owner = symbol_owner(symbol, owners)
        if owner is not None and owner[0] == probe_module:
            if is_module_record(symbol, owner[1]):
                continue
            owner = symbol_owner(symbol, modules)
        if owner is None:
            problems.setdefault('unrecognized JDK symbol owner', symbol)
            continue
        module, end = owner
        if is_data(module):
            if module not in data:
                problems.setdefault(f'undeclared data {module}', symbol)
        elif module not in leaves:
            kind = 'module records' if is_module_record(symbol, end) else 'leaf'
            problems.setdefault(f'undeclared {kind} {module}', symbol)
    return dict(sorted(problems.items()))


MODULE_RECORDS = 'undeclared module records '


def budgeted_module_records(problems):
    """Split a budgeted probe's findings into hard violations and the module records its byte budget caps (ADR-036).

    Batch-scope compilation places a package's shared ModuleInfo references in its first-sorted object, so a probe
    can retain records of sibling modules. For a leaf with a leaf-budgets.json row those bytes are already part of
    incremental_linked_bytes, which the budget caps in O3 and Oz. Undeclared leaves, banned Phobos and undeclared
    data are returned unchanged as violations.
    """
    kept, records = {}, {}
    for issue, symbol in problems.items():
        if issue.startswith(MODULE_RECORDS):
            records[issue.removeprefix(MODULE_RECORDS)] = symbol
        else:
            kept[issue] = symbol
    return kept, records


def budgeted_leaves(root):
    """{(package, leaf)} for every row of every JDK package's leaf-budgets.json."""
    path = root / 'policy/framework.json'
    if not path.is_file():
        return set()
    found = set()
    for name, entry in json.loads(path.read_text())['modules'].items():
        file = root / entry['directory'] / 'leaf-budgets.json'
        if is_jdk_package(name) and file.is_file():
            found.update((name, leaf) for leaf in json.loads(file.read_text(), object_pairs_hook=unique_object))
    return found


def stale_budgeted_rows(rows, budgeted):
    """Baseline module-record rows whose leaf has a byte budget. ADR-036 makes them stale: remove them."""
    return sorted(row for row in rows if (record := LEGACY_RECORD.fullmatch(row)) and record.group(1, 2) in budgeted)


def loadable_section_bytes(text):
    """Use the package budget's ELF metric and reject missing evidence."""
    total = elf_loadable_bytes(text)
    if not total:
        raise ValueError('missing loadable ELF sections in probe executable')
    return total


def is_namespace(stream):
    """Package modules can consist of public re-exports only."""
    values = [token.value for token in stream]
    index = values.index(';') + 1
    while index < len(values):
        if values[index:index + 3] == ['@', 'safe', ':']:
            index += 3
        elif values[index:index + 2] == ['public', 'import']:
            index = values.index(';', index) + 1
        else:
            return False
    return True


def source_modules(package):
    modules = {}
    for path in sorted((package / 'source').rglob('*.d')):
        stream = list(tokens(path.read_text()))
        name = declared_module(stream)
        if not is_jdk_module(name) or name in modules:
            raise ValueError(f'{path}: invalid or duplicate JDK module {name}')
        private = is_data(name) or PRIVATE_COMPONENTS.intersection(name.split('.')[2:])
        aggregate = path.name == 'package.d' and is_namespace(stream)
        modules[name] = not (private or aggregate)
    if not modules:
        raise ValueError(f'{package}: no JDK source modules')
    return modules


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f'duplicate manifest key {key}')
        result[key] = value
    return result


BASELINE_KEYS = {'schema', 'source_commit', 'violations'}
GROUP_KEYS = {'decision', 'reason', 'violations'}


def baseline_document(text):
    """The baseline's ungrouped rows, and {row: (group, decision)} for its labelled groups.

    A group (coordinator, 2026-11-27 18:54Z) holds module-record rows admitted together by one decision, such as
    batch-placement references, so they stay visible as a block and can be dropped as one.
    """
    document = json.loads(text, object_pairs_hook=unique_object)
    keys = set(document) if isinstance(document, dict) else set()
    if (not BASELINE_KEYS <= keys or keys - BASELINE_KEYS - {'groups'}
            or document['schema'] != BASELINE_SCHEMA or not isinstance(document['source_commit'], str)
            or not re.fullmatch(r'[0-9a-f]{40}', document['source_commit'])):
        raise ValueError(f'invalid {BASELINE_SCHEMA} document')
    rows = document['violations']
    if not isinstance(rows, list) or any(not isinstance(row, str) or not row for row in rows) or rows != sorted(set(rows)):
        raise ValueError('JDK baseline violations must be unique sorted strings')
    groups = document.get('groups', {})
    if not isinstance(groups, dict):
        raise ValueError('JDK baseline groups must be an object')
    grouped = {}
    for name, group in groups.items():
        if not re.fullmatch(r'[a-z][a-z0-9-]*', name) or not isinstance(group, dict) or set(group) != GROUP_KEYS:
            raise ValueError(f'JDK baseline group {name!r} needs exactly {sorted(GROUP_KEYS)}')
        decision, reason, members = group['decision'], group['reason'], group['violations']
        if not isinstance(decision, str) or not re.fullmatch(r'[0-9a-f]{9,40}', decision):
            raise ValueError(f'JDK baseline group {name}: decision must be a commit id')
        if not isinstance(reason, str) or not reason.strip():
            raise ValueError(f'JDK baseline group {name}: reason must be non-empty')
        if (not isinstance(members, list) or not members or any(not isinstance(row, str) for row in members)
                or members != sorted(set(members))):
            raise ValueError(f'JDK baseline group {name}: violations must be unique sorted strings')
        for row in members:
            if not LEGACY_RECORD.fullmatch(row):
                raise ValueError(f'JDK baseline group {name}: only module-record rows may be grouped: {row}')
            if row in grouped or row in rows:
                raise ValueError(f'JDK baseline row is listed twice: {row}')
            grouped[row] = (name, decision)
    return set(rows), grouped


def baseline_entries(text):
    rows, grouped = baseline_document(text)
    return rows | set(grouped)


def baseline_at(root):
    path = root / BASELINE
    return baseline_entries(path.read_text()) if path.is_file() else set()


def baseline_group_counts(root):
    """{group: row count}, so the cost each group carries stays visible in the ratchet's report."""
    path = root / BASELINE
    if not path.is_file():
        return {}
    counts = {}
    for name, _ in baseline_document(path.read_text())[1].values():
        counts[name] = counts.get(name, 0) + 1
    return dict(sorted(counts.items()))


class CommittedBlobs:
    """`<commit>:<path>` contents from one `git cat-file --batch` process per checkout. The ratchet reads about 11,000
    of them (each baseline version, and the probe records before and after each row it admits): one `git show` each
    took 40 of the link-closure step's seconds on 2026-12-03."""

    def __init__(self):
        self.processes = {}
        self.texts = {}
        self.lock = threading.Lock()

    def text(self, root, commit, path):
        key = (str(root), f'{commit}:{path}')
        with self.lock:
            if not re.fullmatch(r'[0-9a-f]{40}\^?', str(commit)):
                return self.read(root, key[1])  # HEAD and other names can move: never cached
            if key not in self.texts:
                self.texts[key] = self.read(root, key[1])
            return self.texts[key]

    def read(self, root, revision):
        process = self.processes.get(str(root))
        if process is None or process.poll() is not None:
            process = subprocess.Popen(['git', 'cat-file', '--batch'], cwd=root, stdin=subprocess.PIPE,
                                       stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            self.processes[str(root)] = process
        process.stdin.write(revision.encode() + b'\n')
        process.stdin.flush()
        header = process.stdout.readline().decode().split()
        if len(header) != 3:  # '<revision> missing' or 'ambiguous'
            return None
        content = process.stdout.read(int(header[2]))
        process.stdout.read(1)
        if header[1] != 'blob':
            result = git(root, 'show', revision, check=False)
            return result.stdout if result.returncode == 0 else None
        # As `git show` read in text mode: UTF-8, universal newlines.
        return content.decode().replace('\r\n', '\n').replace('\r', '\n')

    def close(self):
        for process in self.processes.values():
            if process.poll() is None:
                process.stdin.close()
                process.wait()
        self.processes.clear()


BLOBS = CommittedBlobs()
atexit.register(BLOBS.close)


def committed_text(root, commit, path):
    return BLOBS.text(root, commit, path)


def probe_record(root, commit, package, leaf, probe):
    def read(path):
        if commit is not None:
            return committed_text(root, commit, path)
        file = root / path
        return file.read_text() if file.is_file() else None

    prefix = f'framework/{package}'
    legacy = read(f'{prefix}/closure.json')
    record = json.loads(legacy, object_pairs_hook=unique_object)['probes'].get(leaf, {}).get(probe) if legacy else None
    fragment = read(f'{prefix}/{PROBE_DIRECTORY}/{leaf}/{probe}.json')
    if fragment is None:
        return record
    if record is not None:
        raise ValueError(f'{prefix}: duplicate probe record {leaf}/{probe}')
    return json.loads(fragment, object_pairs_hook=unique_object)


def may_seed_module_record(root, commit, row, existing_modules):
    # Decision 523bd5bd allows a new probe to inherit the known flint.java.lang module metadata debt.
    record = LEGACY_RECORD.fullmatch(row)
    if not record:
        return False
    package, leaf, probe, module = record.groups()
    placement = row in FIRST_OBJECT_ROWS
    if module not in existing_modules and not placement:
        return False
    previous = commit + '^' if commit else 'HEAD'
    prior_probe = probe_record(root, previous, package, leaf, probe)
    current = probe_record(root, commit, package, leaf, probe)
    if current is None:
        return False
    leaves = current.get('leaves', [])
    if placement and FIRST_OBJECT_ROWS[row]:
        return prior_probe == current and module not in leaves
    if prior_probe is not None:
        return False
    return module not in leaves if placement else 'flint.java.lang' in leaves


@functools.lru_cache(maxsize=None)
def decision_in_history(root, decision):
    return git(root, 'merge-base', '--is-ancestor', decision, 'HEAD', check=False).returncode == 0


def baseline_growth(root, current):
    """Reject new debt, except approved module records for exact probes and rows of a decided group."""
    if not (root / '.git').exists():
        return []
    if git(root, 'rev-parse', '--is-shallow-repository').stdout.strip() == 'true':
        return ['JDK closure ratchet requires full git history']
    commits = git(root, 'log', '--first-parent', '--reverse', '--format=%H', 'HEAD', '--', BASELINE).stdout.split()
    versions = []
    for commit in commits:
        document = committed_text(root, commit, BASELINE)
        rows, grouped = baseline_document(document) if document is not None else (set(), {})
        versions.append((commit, rows | set(grouped), grouped))
    if not versions:
        return []
    path = root / BASELINE
    working = baseline_document(path.read_text())[1] if path.is_file() else {}
    versions.append((None, current, {row: group for row, group in working.items() if row in current}))
    seed = versions[0][1]
    existing_modules = {match[4] for row in seed if (match := LEGACY_RECORD.fullmatch(row)) and match[1] == 'java'}
    seen, problems = set(seed), []
    for (_, previous, _), (commit, entries, grouped) in zip(versions, versions[1:]):
        label = commit[:12] if commit else 'working tree'
        for row in sorted(entries - previous):
            if row in seen:
                problems.append(f'{BASELINE}: violation added in {label}: {row}')
            elif row in grouped:
                name, decision = grouped[row]
                if not decision_in_history(root, decision):
                    problems.append(f'{BASELINE}: group {name} cites {decision}, which is not in history: {row}')
            elif not may_seed_module_record(root, commit, row, existing_modules):
                problems.append(f'{BASELINE}: violation added in {label}: {row}')
        seen.update(entries)
    return problems


def import_violations(package, module, source):
    return {f'import|{package}|{module}|{name}' for name in banned_imports(source)}


def package_import_violations(package, directory):
    found = set()
    for path in sorted((directory / 'source').rglob('*.d')):
        source = path.read_text()
        found.update(import_violations(package, declared_module(tokens(source)), source))
    return found


def link_violations(package, report):
    return {f'link|{package}|{leaf}|{probe}|{profile}|{issue}' for leaf, probes in report.items()
            for probe, profiles in probes.items() for profile, result in profiles.items() for issue in result['violations']}


def check_violations(observed, baseline, release=False):
    allowed = set() if release else baseline
    label = 'release violation' if release else 'new violation'
    return ([f'{label}: {entry}' for entry in sorted(observed - allowed)]
            + [f'baseline violation is gone: {entry}' for entry in sorted(baseline - observed)])


def check_names(names, modules, want_data):
    if not isinstance(names, list) or any(not isinstance(name, str) for name in names):
        raise ValueError('expected an array of module names')
    if len(names) != len(set(names)):
        raise ValueError('duplicate module names')
    for name in names:
        if name not in modules or is_data(name) != want_data:
            raise ValueError(f'unknown or wrongly classified module {name}')


def manifest_entries(package):
    manifest = package / 'closure.json'
    directory = package / PROBE_DIRECTORY
    fragments = sorted(directory.rglob('*.json'))
    entries = {}
    if manifest.is_file():
        document = json.loads(manifest.read_text(), object_pairs_hook=unique_object)
        if (not isinstance(document, dict) or set(document) != {'schema', 'probes'}
                or document['schema'] != SCHEMA or not isinstance(document['probes'], dict)):
            raise ValueError(f'{manifest}: expected {SCHEMA} and a probes object')
        entries = document['probes']
    elif not fragments:
        raise ValueError(f'{package}: missing JDK closure manifest')
    for fragment in fragments:
        relative = fragment.relative_to(directory)
        if len(relative.parts) != 2:
            raise ValueError(f'{fragment}: expected {PROBE_DIRECTORY}/<leaf>/<probe>.json')
        leaf, probe = relative.parts[0], fragment.stem
        probes = entries.setdefault(leaf, {})
        if not isinstance(probes, dict):
            raise ValueError(f'{manifest}: {leaf} needs at least one probe')
        if probe in probes:
            raise ValueError(f'{fragment}: duplicate probe record {leaf}/{probe}')
        probes[probe] = json.loads(fragment.read_text(), object_pairs_hook=unique_object)
    return entries


def read_manifest(package, own_modules, all_modules=None):
    modules = own_modules if all_modules is None else all_modules
    entries = manifest_entries(package)
    expected = {name for name, public_leaf in own_modules.items() if public_leaf}
    missing, extra = sorted(expected - entries.keys()), sorted(entries.keys() - expected)
    if missing:
        raise ValueError(f'{package}: missing probes for {", ".join(missing)}')
    if extra or not expected:
        raise ValueError(f'{package}: expected probes for public API leaves only; extra: {", ".join(extra)}')
    seen = set()
    for module, probes in entries.items():
        if not isinstance(probes, dict) or not probes:
            raise ValueError(f'{package}: {module} needs at least one probe')
        for name, entry in probes.items():
            if not re.fullmatch(r'[a-z][a-z0-9-]*', name) or not isinstance(entry, dict):
                raise ValueError(f'{package}: invalid probe record {module}/{name}')
            if set(entry) == {'covered_by'}:
                check_covering_probe(package, entries, module, name, entry['covered_by'])
                continue
            if set(entry) != {'source', 'leaves', 'data'} or not isinstance(entry['source'], str):
                raise ValueError(f'{package}: invalid probe record {module}/{name}')
            check_names(entry['leaves'], modules, want_data=False)
            check_names(entry['data'], modules, want_data=True)
            source = (package / entry['source']).resolve()
            relative = source.relative_to(package.resolve()) if source.is_relative_to(package.resolve()) else None
            if not relative or relative.parts[0] not in ('closure', 'bench') or source.suffix != '.d' or not source.is_file():
                raise ValueError(f'{package}: missing or invalid probe source {entry["source"]}')
            if source in seen:
                raise ValueError(f'{package}: duplicate probe source {entry["source"]}')
            seen.add(source)
            text = source.read_text()
            imports = source_imports(text)
            jdk_imports = {name for name in imports if is_jdk_module(name)}
            if jdk_imports != {module} or banned_imports(text):
                raise ValueError(f'{source}: probe must import only the JDK leaf {module} and no banned Phobos')
    return entries


def read_leaf_budgets(package, entries):
    file = package / 'leaf-budgets.json'
    if not file.is_file():
        return {}
    rows = json.loads(file.read_text(), object_pairs_hook=unique_object)
    if not isinstance(rows, dict):
        raise ValueError(f'{file}: expected a leaf budget object')
    for leaf, budget in rows.items():
        label = f'{file}: {leaf}'
        if not any('source' in probe for probe in entries.get(leaf, {}).values()):
            raise ValueError(f'{label}: leaf budget requires a registered executable probe')
        if not isinstance(budget, dict) or set(budget) - LEAF_BUDGET_METRICS - {'control', 'template_compile'}:
            raise ValueError(f'{label}: invalid leaf budget fields')
        for metric in sorted(LEAF_BUDGET_METRICS):
            value = budget.get(metric)
            if type(value) is not int or value < 0:
                raise ValueError(f'{label}: {metric} must be a nonnegative integer')
        if budget.get('template_compile', 'joint') not in ('joint', 'separate'):
            raise ValueError(f'{label}: invalid template_compile mode')
        if 'control' in budget:
            control = budget['control']
            if not isinstance(control, str) or Path(control).is_absolute():
                raise ValueError(f'{label}: invalid leaf budget control')
            source = (ROOT / control).resolve()
            shared = (ROOT / 'tools/jdk-closure-controls').resolve()
            if (not (source.is_relative_to(package.resolve()) or source.is_relative_to(shared))
                    or source.suffix != '.d' or not source.is_file()
                    or leaf in source_imports(source.read_text())):
                raise ValueError(f'{label}: invalid leaf budget control {control}')
    return rows


def leaf_budget_violations(report):
    problems = []
    for leaf, probes in report.items():
        for name, budget in probes.items():
            label = f'{leaf}/{name}'
            limits = budget['limits']
            byte_limit = limits['incremental_linked_bytes']
            for profile, result in budget['profiles'].items():
                actual = result['incremental_linked_bytes']
                if actual > byte_limit:
                    problems.append(f'{label} ({profile}) leaf budget: {actual} loadable bytes > {byte_limit}')
            actual = budget['template_instances']
            template_limit = limits['template_instances']
            if actual > template_limit:
                problems.append(f'{label} (DMD) leaf budget: {actual} template instances > {template_limit}')
    return problems


def check_covering_probe(package, entries, leaf, name, covering):
    label = f'{package}: {leaf}/{name}'
    if (not isinstance(covering, dict) or set(covering) != {'leaf', 'probe', 'abstract_type', 'concrete_type'}
            or any(not isinstance(value, str) for value in covering.values())
            or any(not re.fullmatch(r'[A-Za-z_][A-Za-z_0-9]*', covering[key])
                   for key in ('abstract_type', 'concrete_type'))):
        raise ValueError(f'{label}: invalid covered_by record')
    probes = entries.get(covering['leaf'])
    target = probes.get(covering['probe']) if isinstance(probes, dict) else None
    if covering['leaf'] == leaf or not isinstance(target, dict) or 'source' not in target:
        raise ValueError(f'{label}: covered_by must name an existing concrete leaf probe')
    if not isinstance(target.get('leaves'), list) or leaf not in target['leaves']:
        raise ValueError(f'{label}: covering probe must declare {leaf} in its leaves')


def coverage_witness(leaf, covering):
    base, subclass = covering['abstract_type'], covering['concrete_type']
    # Keep these semantic checks out of the measured fixture. A witness import
    # must never introduce symbols into the concrete probe's closure.
    return f'''module app;
import std.traits : Unqual;
static import {leaf};
static import {covering['leaf']};
alias Base = {leaf}.{base};
alias Subclass = {covering['leaf']}.{subclass};

static assert(__traits(isAbstractClass, Base) && __traits(isSame, __traits(parent, Base), {leaf}),
              "covered_by needs an abstract class declared in its leaf");
static assert(is(Subclass : Base) && !is(Subclass == Base) && !__traits(isAbstractClass, Subclass)
              && __traits(isSame, __traits(parent, Subclass), {covering['leaf']}),
              "covered_by needs a concrete subclass declared in the covering leaf");

template IsFactory(alias candidate)
{{
    static if (is(typeof(candidate) Result == return))
        enum IsFactory = is(Unqual!Result : Base);
    else
        enum IsFactory = true; // An unconstrained return type cannot prove absence of a factory.
}}

static foreach (member; __traits(derivedMembers, Base))
    static foreach (method; __traits(getOverloads, Base, member, true))
        static if (__traits(getProtection, method) == "public" || __traits(getProtection, method) == "export")
        {{
            static assert(member != "__ctor", "covered_by abstract leaf has a public constructor");
            static if (__traits(isTemplate, method))
            {{
                static if (__traits(compiles, method!()))
                    static assert(!__traits(isStaticFunction, method!()),
                                  "covered_by abstract leaf has a possible public factory");
                else
                    static assert(false, "covered_by cannot rule out a public factory template");
            }}
            else static if (__traits(isStaticFunction, method))
                static assert(!IsFactory!method, "covered_by abstract leaf has a public factory");
        }}

static foreach (member; __traits(allMembers, {leaf}))
    static foreach (factory; __traits(getOverloads, {leaf}, member, true))
        static if (__traits(getProtection, factory) == "public" || __traits(getProtection, factory) == "export")
            static assert(!IsFactory!factory, "covered_by abstract leaf has a public factory");

@safe int main() {{ return 0; }}
'''


def covered_symbols(symbols, leaf, covering):
    base_type = f"{leaf}.{covering['abstract_type']}"
    concrete_type = f"{covering['leaf']}.{covering['concrete_type']}"
    seen = {}
    for symbol in sorted(symbols):
        owner = symbol_owner(symbol, {base_type, concrete_type})
        if owner:
            seen.setdefault(owner[0], symbol)
    for qualified_type in (base_type, concrete_type):
        if qualified_type not in seen:
            raise BuildError(f'covered_by has no retained {qualified_type.rsplit(".", 1)[1]} symbols')
    return seen[base_type]


def run(command, cwd, env=None):
    result = subprocess.run(command, cwd=cwd, env=env, text=True, capture_output=True)
    if result.returncode:
        output = (result.stdout + '\n' + result.stderr).strip().splitlines()
        raise BuildError(f'{command[0]} exited {result.returncode} in {cwd}:\n' + '\n'.join(output[-18:]))
    return result.stdout


def write_probe_recipe(directory, package, link_map=None):
    dependency = f'dependency "flint:{package}" path=".."\n' if package else ''
    link_flag = f'lflags "-Map={link_map}"\n' if link_map is not None else ''
    (directory / 'dub.sdl').write_text('name "jdk-closure-probe"\ntargetName "probe"\n'
        'targetType "executable"\nsourcePaths "."\nimportPaths "."\ntargetPath "build"\n'
        + link_flag + dependency)


def build_probe(workspace, directory, package, source, flags, evidence):
    directory.mkdir()
    shutil.copyfile(source, directory / 'app.d')
    link_map = directory / 'link.map'
    write_probe_recipe(directory, package, link_map)
    command, cwd, env = dub_invocation('dub', workspace, directory.name, 'ldc2', flags, os.environ)
    build_log = run(command + ['-v'], cwd, env)
    binary = directory / 'build' / 'probe'
    if not link_map.is_file() or not binary.is_file():
        raise BuildError(f'{directory.name}: missing linker map or executable')
    sections = run(['readelf', '-SW', str(binary)], cwd)
    symbols = run(['nm', '--defined-only', '-a', str(binary)], cwd)
    if evidence:
        destination = evidence / directory.name
        destination.mkdir()
        for filename, text in (('build.log', build_log), ('sections.txt', sections), ('symbols.txt', symbols)):
            (destination / filename).write_text(text)
        shutil.copyfile(link_map, destination / link_map.name)
    map_text = link_map.read_text()
    return loadable_section_bytes(sections), map_symbols(map_text) | defined_symbols(symbols), map_text


def probe_findings(symbols, map_text, leaf, entry, fixture_module, all_modules, budgeted, covered):
    """(violations, budgeted module records, Phobos archive triggers, covers) of one built probe."""
    problems = violations(symbols, all_modules, {leaf, *entry['leaves']}, set(entry['data']),
                          probe_module=fixture_module)
    records = None
    if budgeted:
        problems, records = budgeted_module_records(problems)
    families = {issue.removeprefix('banned Phobos ') for issue in problems if issue.startswith('banned Phobos ')}
    triggers = phobos_triggers(map_text, families)
    covers = {f'{base}/{case}': covered_symbols(symbols, base, covering)
              for base, case, covering in covered} if covered else None
    return problems, records, triggers, covers


class ProbeBuild(NamedTuple):
    directory: str  # the probe's directory name inside the workspace, unique per build
    package: str | None  # the package it depends on by path; None for the plain control
    source: Path
    profile: str


class ProbeBuilds:
    """The probe builds of one audit, by directory name, taken in the plan's (the serial loop's) order.

    One job builds them lazily in the audit's workspace, each when the audit asks for it, as the serial loop did.
    With more jobs, each worker builds in a workspace of its own: a probe build is not confined to its directory even
    when its dependency closure is already built. DUB hard-links every dependency library from its build cache into
    the package's directory (unlink, then link: two builds at once race on the same package file) and records each
    build in the shared DUB_HOME. So workers share nothing but the read-only sources and toolchains, and /tmp files
    the compilers name uniquely. Each extra workspace is a fresh copy of the checkout at a path of the same length as
    the audit's, so the paths compiled into a probe (bounds-check messages) keep their length and the measured bytes
    do not depend on which worker built it. A worker prefers one profile, so most workers build one dependency
    closure, and takes the other profile's builds once its own queue is empty. Results and failures are read in plan
    order, so the report, and the first error raised, do not depend on the job count. FLINT_PROBE_JOBS sets the
    count (one per six hardware threads by default; 1 is the serial loop).
    """

    def __init__(self, plan, build, jobs, workspace, new_workspace):
        self.plan = {item.directory: item for item in plan}
        if len(self.plan) != len(plan):
            raise ValueError('two probe builds share a directory')
        self.build = build  # build(item, workspace) -> result
        self.jobs = jobs
        self.workspace = workspace
        self.new_workspace = new_workspace  # () -> a fresh workspace copy, for a worker other than the first
        self.done = {}

    def run(self, item, workspace):
        try:
            self.done[item.directory] = (True, self.build(item, workspace))
        except Exception as error:  # noqa: BLE001 - kept and raised in plan order by result()
            self.done[item.directory] = (False, error)
        return self.done[item.directory][0]

    def homes(self):
        """Each worker's preferred profile, in proportion to the builds of each profile."""
        profiles = list(dict.fromkeys(item.profile for item in self.plan.values()))
        counts = collections.Counter(item.profile for item in self.plan.values())
        homes = []
        for index in range(self.jobs):
            # The profile whose builds per assigned worker are most numerous so far, earliest profile first.
            homes.append(max(profiles, key=lambda p: (counts[p] / (homes.count(p) + 1), -profiles.index(p))))
        return homes

    def start(self):
        if self.jobs <= 1 or not self.plan:
            return
        queues = collections.OrderedDict()
        for item in self.plan.values():
            queues.setdefault(item.profile, collections.deque()).append(item)
        lock = threading.Lock()
        failed = threading.Event()

        def take(home):
            with lock:
                for profile in [home, *(p for p in queues if p != home)]:
                    if queues[profile]:
                        return queues[profile].popleft()
            return None

        def worker(index, home):
            workspace = self.workspace if index == 0 else self.new_workspace()
            while not failed.is_set() and (item := take(home)) is not None:
                if not self.run(item, workspace):
                    failed.set()  # result() builds what is left lazily, up to the failure in plan order

        from concurrent.futures import ThreadPoolExecutor
        with ThreadPoolExecutor(self.jobs) as pool:
            for future in [pool.submit(worker, index, home) for index, home in enumerate(self.homes())]:
                future.result()

    def result(self, directory):
        if directory not in self.done:
            self.run(self.plan[directory], self.workspace)
        ok, value = self.done.pop(directory)
        if not ok:
            raise value
        return value


def template_imports(package, owners):
    edges = dependencies(ROOT)
    pending = [package]
    seen = set()
    while pending:
        name = pending.pop()
        if name not in seen:
            seen.add(name)
            pending.extend(edges[name])
    return [owners[name][1] + '/source' for name in sorted(seen)]


def native_template_flags(workspace, package):
    directory = workspace / '.jdk-template-settings'
    directory.mkdir()
    (directory / 'app.d').write_text('module app;\nint main() { return 0; }\n')
    write_probe_recipe(directory, package)
    command, cwd, env = dub_invocation('dub', workspace, directory.name, 'dmd', [], os.environ)
    command[1] = 'describe'
    settings = json.loads(run(command, cwd, env))
    # Direct DMD compilation still semantically imports the checked provider bindings.
    versions = {version for target in settings['targets'] for version in target['buildSettings'].get('versions', [])
                if version.startswith('FlintNative')}
    return ['-version=' + version for version in sorted(versions)]


def count_source_templates(workspace, sources, flags, evidence, name):
    command = ['dmd', '-preview=dip1000', '-vtemplates', '-c', '-o-',
               *flags, *(str(source) for source in sources)]
    result = subprocess.run(command, cwd=workspace, text=True, capture_output=True)
    output = result.stdout + result.stderr
    if evidence:
        (evidence / f'{name}-dmd.log').write_text(json.dumps(command) + '\n' + output)
    if result.returncode:
        raise BuildError(f'{name}: DMD template probe exited {result.returncode}:\n'
                         + '\n'.join(output.splitlines()[-18:]))
    return template_instances(output)


def measure_leaf_templates(workspace, package, entries, budgets, evidence):
    owners = package_repos(ROOT)
    flags = ['-I' + path for path in template_imports(package, owners)]
    flags += native_template_flags(workspace, package)
    directory = workspace / owners[package][1]
    for leaf, budget in budgets.items():
        path = directory / 'source' / leaf.replace('.', '/')
        implementation = path.with_suffix('.d')
        if not implementation.is_file():
            implementation = path / 'package.d'
        mode = budget.get('template_compile', 'joint')
        if mode == 'separate':
            leaf_count = count_source_templates(workspace, [implementation], flags, evidence, leaf)
        for name, entry in entries[leaf].items():
            if 'source' not in entry:
                continue
            fixture = directory / entry['source']
            label = f'{leaf}-{name}'
            if mode == 'separate':
                probe_count = count_source_templates(workspace, [fixture], flags, evidence, label)
                detail = {'leaf': leaf_count, 'probe': probe_count}
            else:
                detail = {'joint': count_source_templates(workspace, [implementation, fixture], flags,
                                                          evidence, label)}
            yield leaf, name, {
                'limits': {key: budget[key] for key in sorted(LEAF_BUDGET_METRICS)},
                'control': budget.get('control'),
                'profiles': {},
                'template_compile': mode,
                'template_instances': sum(detail.values()),
                'template_detail': detail,
            }

def audit(package, evidence, *, budget_report=None):
    if not sys.platform.startswith('linux'):
        raise BuildError('JDK link-closure probes require the Linux ELF toolchain')
    policy = json.loads((ROOT / 'policy/framework.json').read_text())['modules']
    packages = {name: ROOT / entry['directory'] for name, entry in policy.items()
                if is_jdk_package(name) and (ROOT / entry['directory']).is_dir()}
    if package not in packages:
        raise ValueError(f'unknown JDK package flint:{package}')
    inventory = {name: source_modules(directory) for name, directory in packages.items()}
    all_modules = set()
    for modules in inventory.values():
        if all_modules.intersection(modules):
            raise ValueError('a JDK module is defined by more than one package')
        all_modules.update(modules)
    if 'flint.java.character' in all_modules:
        all_modules.update(CHARACTER_TABLES)
    entries = read_manifest(packages[package], inventory[package], all_modules)
    budgets = read_leaf_budgets(packages[package], entries) if budget_report is not None else {}
    if evidence:
        evidence.mkdir(parents=True, exist_ok=True)
    report = {}
    coverage = {}
    for leaf, probes in entries.items():
        for name, entry in probes.items():
            if covering := entry.get('covered_by'):
                coverage.setdefault((covering['leaf'], covering['probe']), []).append((leaf, name, covering))
    with tempfile.TemporaryDirectory(prefix='flint-jdk-closure-') as temporary:
        workspace = Path(temporary) / 'workspace'
        copy_workspace(workspace)
        control = Path(temporary) / 'control.d'
        control.write_text('module app;\n@safe:\nint main(string[] args) { return cast(int) args.length & 127; }\n')
        profiles = native_profiles()
        if budgets:
            for leaf, name, budget in measure_leaf_templates(workspace, package, entries, budgets, evidence):
                budget_report.setdefault(leaf, {})[name] = budget
        control_paths = sorted({row['control'] for row in budgets.values() if 'control' in row})
        # The serial loop's builds, in its order: the coverage witnesses, then per profile the control, the leaf
        # budgets' controls and the probes.
        plan = []
        for covered in coverage.values():
            for leaf, name, covering in covered:
                # One witness file each: the serial loop rewrote one file before each build, which builds running
                # at once cannot share (build_probe copies the source into the probe's own directory).
                witness = Path(temporary) / f'coverage-{len(plan)}.d'
                witness.write_text(coverage_witness(leaf, covering))
                plan.append(ProbeBuild(f'.jdk-{leaf}-{name}-coverage', package, witness, 'O3'))
        witnesses = [item.directory for item in plan]
        probes = {}
        for profile in ('O3', 'Oz'):
            plan.append(ProbeBuild(f'.jdk-control-{profile}', None, control, profile))
            plan += [ProbeBuild(f'.jdk-budget-control-{index}-{profile}', package, ROOT / control_path, profile)
                     for index, control_path in enumerate(control_paths)]
            for leaf, cases in entries.items():
                for name, entry in cases.items():
                    if 'covered_by' not in entry:
                        item = ProbeBuild(f'.jdk-{leaf}-{name}-{profile}', package,
                                          packages[package] / entry['source'], profile)
                        probes[item.directory] = (leaf, name, entry)
                        plan.append(item)

        def build(item, where):
            loadable, symbols, map_text = build_probe(where, where / item.directory, item.package, item.source,
                                                      profiles[item.profile], evidence)
            if item.directory not in probes:
                return loadable, symbols
            # A probe's findings are worked out as soon as it is built, so no build keeps its symbols and linker map
            # while it waits for its turn in the report.
            leaf, name, entry = probes[item.directory]
            fixture_module = declared_module(tokens(item.source.read_text()))
            return (loadable, *probe_findings(symbols, map_text, leaf, entry, fixture_module, all_modules,
                                              leaf in budgets, coverage.get((leaf, name))))

        extra = []

        def new_workspace():
            # The audit's own prefix, so the path has the same length: tempfile names have a fixed length.
            copy = Path(tempfile.mkdtemp(prefix='flint-jdk-closure-')) / 'workspace'
            extra.append(copy.parent)
            copy_workspace(copy)
            return copy

        built = ProbeBuilds(plan, build, probe_jobs(len(plan)), workspace, new_workspace)
        try:
            built.start()
        finally:
            for directory in extra:
                shutil.rmtree(directory, ignore_errors=True)
        for directory in witnesses:
            built.result(directory)
        for profile in ('O3', 'Oz'):
            control_bytes, control_symbols = built.result(f'.jdk-control-{profile}')
            control_problems = violations(control_symbols, all_modules, set(), set())
            if control_problems:
                raise BuildError(f'{profile} control retained {", ".join(control_problems)}')
            controls = {}
            for index, control_path in enumerate(control_paths):
                controls[control_path], _ = built.result(f'.jdk-budget-control-{index}-{profile}')
            for leaf, cases in entries.items():
                for name, entry in cases.items():
                    if 'covered_by' in entry:
                        continue
                    source = packages[package] / entry['source']
                    declared_module(tokens(source.read_text()))  # raises first, as the serial loop's did
                    loadable, problems, records, triggers, covers = built.result(f'.jdk-{leaf}-{name}-{profile}')
                    result = {
                        'loadable_bytes': loadable, 'control_bytes': control_bytes,
                        'signed_delta_bytes': loadable - control_bytes, 'violations': problems,
                        'phobos_archive_triggers': triggers,
                    }
                    if leaf in budgets:
                        result['budgeted_module_records'] = records
                    if covers is not None:
                        result['covers'] = covers
                    report.setdefault(leaf, {}).setdefault(name, {})[profile] = result
                    if leaf in budgets:
                        budget = budget_report[leaf][name]
                        baseline_bytes = controls.get(budget['control'], control_bytes)
                        budget['profiles'][profile] = {
                            'loadable_bytes': loadable, 'control_bytes': baseline_bytes,
                            'incremental_linked_bytes': loadable - baseline_bytes,
                            'module_records': sorted(records),
                        }
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--package', required=True, help='DUB subpackage name, e.g. java')
    parser.add_argument('--evidence', type=Path, help='keep linker maps and build logs in this directory')
    parser.add_argument('--release', action='store_true', help='fail on all retained violations')
    # Preserve callers using the flag from the report-only rollout.
    parser.add_argument('--enforce-leaf-budgets', action='store_true', help=argparse.SUPPRESS)
    args = parser.parse_args()
    try:
        budgets = {}
        report = audit(args.package, args.evidence, budget_report=budgets)
        baseline = baseline_at(ROOT)
        own = {row for row in baseline if row.startswith(f'link|{args.package}|')}
        stale = stale_budgeted_rows(own, budgeted_leaves(ROOT))
        current = own - set(stale)
        problems = baseline_growth(ROOT, baseline)
        problems += [f'baseline row is stale, its leaf has a byte budget (ADR-036): {row}' for row in stale]
        problems += check_violations(link_violations(args.package, report), current, args.release)
        budget_problems = leaf_budget_violations(budgets)
        problems += budget_problems
        for leaf, probes in report.items():
            for probe, profiles in probes.items():
                for profile, result in profiles.items():
                    for family, trigger in result['phobos_archive_triggers'].items():
                        row = f'link|{args.package}|{leaf}|{probe}|{profile}|banned Phobos {family}'
                        if args.release or row not in current:
                            problems.append(f'{leaf}/{probe} ({profile}) {family}: '
                                            f'{trigger["object"]} requested {trigger["symbol"]}, '
                                            f'reaching {trigger["archive_member"]}')
        if args.release:
            policy = json.loads((ROOT / 'policy/framework.json').read_text())['modules']
            directory = ROOT / policy[args.package]['directory']
            problems.extend(f'banned import: {entry}' for entry in sorted(package_import_violations(args.package, directory)))
    except ValueError as error:
        print(error, file=sys.stderr)
        return 1
    except (BuildError, OSError) as error:
        print(error, file=sys.stderr)
        return 2
    print(json.dumps({'probes': report, 'budgets': budgets, 'budget_problems': budget_problems,
                      'baseline_groups': baseline_group_counts(ROOT), 'problems': problems}, indent=2))
    return int(bool(problems))


if __name__ == '__main__':
    sys.exit(main())
