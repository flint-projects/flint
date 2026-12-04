#!/usr/bin/env python3
"""Port plans: the per-type decisions the mechanical porter reads (docs/spring/phase2/porter-plan.md).

api/port-plan/<project>-<version>.json holds, for each Java type, the D kind, the destination module, the rules
with their IDs and, where known, whether storage is templated and whether a GC-free path is required, and the
function attributes of its generated getters and setters (`"accessors": {"getter": [...], "setter": [...]}`). A lane
edits the plan, not D code, for a mechanical shape.

  --seed   writes the plans from every exact, mapped type row in api/*/mapping.json. The module and rules come
           from the row and the D kind from compiling the hand port. A lane's kind and storage choices are kept;
           module, name, status and rules follow the mapping row on every seed. Mapped types it can't classify go
           under "unresolved" with the reason.
  --check  verifies every plan: the schema, a known kind, that a mapped type's module and rules agree with its
           mapping row, and that no entry names a type its upstream manifest doesn't declare.
  --check --tables
           validates every rule table the porter reads (docs/spring/phase2/compiler-ir.md section 3): each
           api/compiler/*.json, api/port-plan/engine-bindings.json and every plan against its JSON schema in
           api/compiler/schema, and what the schemas can't say: rule IDs name rules.json's rules, helper modules
           declare their functions, rows are unique.

Plans are schema flint.port-plan/2: v1's keys plus the optimizer options ("extensible", "value", "optimize",
"overlay") and a file-level "defaults" (the accessor attributes of an upstream's types whose entry gives none).

Seeding compiles, so run it under tools/measure_queue.py hold on venus.
"""
import argparse
import collections
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from api_differences import Classifier  # noqa: E402
import porter_gate  # noqa: E402

PLANS = ROOT / 'api' / 'port-plan'
SCHEMA = 'flint.port-plan/2'
BINDINGS_SCHEMA = 'flint.engine-bindings/2'
COMPILER = ROOT / 'api' / 'compiler'
# Function attributes a plan may give the R6 accessors it generates (tools/port-spring/accessors.py).
ACCESSOR_ATTRIBUTES = {'const', 'inout', 'pure', 'nothrow', '@nogc', 'scope', 'return', 'ref', '@trusted', '@system'}
KINDS = ('struct', 'final class', 'class', 'abstract class', 'interface', 'enum', 'uda', 'functions')

PROBE = '''
string porterKind(alias S)()
{
    static if (is(S == enum))
        return "enum";
    else static if (is(S == struct) || is(S == union))
        return "struct";
    else static if (is(S == interface))
        return "interface";
    else static if (is(S == class))
        return __traits(isFinalClass, S) ? "final class" : __traits(isAbstractClass, S) ? "abstract class" : "class";
    else static if (__traits(isTemplate, S))
        return "template";
    else
        return "functions";
}
'''


def mapped_types():
    """(plan file stem, type id, row) for every exact type row that is ported or adapted with a D symbol."""
    pins = {(u['project'], u['version']): u for u in porter_gate.load_json(ROOT / 'api' / 'upstreams.json')['upstreams']}
    mappings = {p.parent.name: porter_gate.load_json(p)['elements'] for p in (ROOT / 'api').glob('*/mapping.json')}
    classifiers = {repo: Classifier(elements) for repo, elements in mappings.items()}
    for path in sorted((ROOT / 'api' / 'upstream').glob('*.json')):
        manifest = porter_gate.load_json(path)
        pin = pins.get((manifest['project'], manifest['version']))
        if pin is None or pin.get('repo') not in classifiers:
            continue
        for t in manifest['types']:
            found = classifiers[pin['repo']].classify(t['id'])
            if found and found[0] == t['id'] and found[1]['status'] in ('ported', 'adapted') and '.' in found[1].get('d', ''):
                yield f"{manifest['project']}-{manifest['version']}", t, found[1]


def probe_kinds(package, symbols, scratch):
    """{symbol: D kind} for the symbols that resolve in the package's import closure."""
    roots = porter_gate.import_paths(package)
    modules = sorted({s.rsplit('.', 1)[0] for s in symbols})
    lines = ['module porter_kinds;', PROBE]
    lines += [f'static import {m};' for m in modules]
    for symbol in symbols:
        lines.append(f'static if (__traits(compiles, {symbol})) pragma(msg, "PORTER-KIND {symbol} " ~ porterKind!({symbol}));')
    path = scratch / 'porter_kinds.d'
    path.write_text('\n'.join(lines) + '\n', encoding='utf-8')
    result = subprocess.run(['dmd', '-o-', '-d', '-preview=dip1000', *(f'-I{r}' for r in roots), str(path)],
                            cwd=scratch, capture_output=True, text=True, env=porter_gate.compiler_env(), check=False)
    found = dict(re.findall(r'PORTER-KIND (\S+) (\S.*)', result.stdout + result.stderr))
    if result.returncode and len(modules) > 1:
        # One module that doesn't compile in this closure shouldn't hide the others.
        found = {}
        for module in modules:
            found.update(probe_kinds(package, [s for s in symbols if s.rsplit('.', 1)[0] == module], scratch))
    return found


def entry_for(t, row, kind):
    rules = row.get('rules', [])
    entry = {'kind': 'uda' if 'R2' in rules and kind == 'struct' else kind, 'module': row['d'].rsplit('.', 1)[0],
             'd': row['d'].rsplit('.', 1)[1], 'status': row['status']}
    if rules:
        entry['rules'] = rules
    if t.get('typeParameters'):
        entry['storage'] = 'unset'
    return entry


def seed():
    index = porter_gate.module_index(porter_gate.import_roots())
    by_package = collections.defaultdict(list)
    rows, owner = {}, {}
    for stem, t, row in mapped_types():
        rows[t['id']] = (stem, t, row)
        module = row['d'].rsplit('.', 1)[0]
        owners = [porter_gate.package_of(p) for _, p in index.get(module, ())]
        by_package[owners[0] if owners and owners[0] else None].append(row['d'])
        owner[row['d']] = owners[0] if owners and owners[0] else None
    kinds = {}
    with tempfile.TemporaryDirectory(prefix='flint-port-plan-') as directory:
        for package, symbols in sorted(by_package.items(), key=lambda item: str(item[0])):
            if package is not None:
                kinds.update(probe_kinds(package, sorted(set(symbols)), Path(directory)))
    plans = collections.defaultdict(dict)
    pending = collections.defaultdict(dict)
    for type_id, (stem, t, row) in sorted(rows.items()):
        kind = kinds.get(row['d'])
        if kind in KINDS:
            plans[stem][type_id] = entry_for(t, row, kind)
            continue
        module = row['d'].rsplit('.', 1)[0]
        if owner[row['d']] is None:
            pending[stem][type_id] = f'no registered package declares {module}'
        elif kind is None:
            pending[stem][type_id] = f'{row["d"]} does not resolve in :{owner[row["d"]]}\'s import closure'
        else:
            pending[stem][type_id] = f'{row["d"]} is a D {kind}, which a plan kind does not describe yet'
    unresolved = sum(len(v) for v in pending.values())
    PLANS.mkdir(parents=True, exist_ok=True)
    written = {}
    for stem in sorted(set(plans) | set(pending)):
        path = PLANS / f'{stem}.json'
        existing = porter_gate.load_json(path)['types'] if path.is_file() else {}
        merged = dict(existing)
        for type_id, fresh in plans[stem].items():
            # The mapping row owns module, name, status and rules; a lane's kind and storage choices stay.
            kept = {k: v for k, v in existing.get(type_id, {}).items() if k not in ('module', 'd', 'status', 'rules')}
            merged[type_id] = {**fresh, **kept}
            if 'rules' not in fresh:
                merged[type_id].pop('rules', None)
        merged = dict(sorted(merged.items()))
        # Mapped types the seed couldn't classify stay listed with the reason, so a lane resolves them.
        waiting = {k: v for k, v in sorted(pending[stem].items()) if k not in merged}
        document = {'schema': SCHEMA, 'upstream': stem}
        previous = porter_gate.load_json(path) if path.is_file() else {}
        if 'defaults' in previous:
            document['defaults'] = previous['defaults']
        document['types'] = merged
        if waiting:
            document['unresolved'] = waiting
        path.write_text(json.dumps(document, indent=0) + '\n', encoding='utf-8')
        written[stem] = len(merged)
    return written, unresolved


def check():
    failures = []
    pins = {(u['project'], u['version']): u for u in porter_gate.load_json(ROOT / 'api' / 'upstreams.json')['upstreams']}
    manifests = {f"{m['project']}-{m['version']}": m for m in
                 (porter_gate.load_json(p) for p in (ROOT / 'api' / 'upstream').glob('*.json'))}
    mappings = {p.parent.name: Classifier(porter_gate.load_json(p)['elements']) for p in (ROOT / 'api').glob('*/mapping.json')}
    for path in sorted(PLANS.glob('*.json')):
        plan = porter_gate.load_json(path)
        if plan.get('schema') == BINDINGS_SCHEMA:
            continue  # engine-bindings.json: the porter's engine binding table (docs/spring/phase2/jdk-engines.md)
        if plan.get('schema') != SCHEMA or plan.get('upstream') != path.stem:
            failures.append(f'{path.name}: needs schema {SCHEMA} and upstream {path.stem}')
            continue
        manifest = manifests.get(path.stem)
        if manifest is None:
            failures.append(f'{path.name}: no pinned manifest api/upstream/{path.stem}.json')
            continue
        declared = {t['id'] for t in manifest['types']}
        for type_id in set(plan.get('unresolved', {})) & set(plan['types']):
            failures.append(f'{path.name}: {type_id} is both planned and unresolved; remove it from "unresolved"')
        classifier = mappings.get(pins[(manifest['project'], manifest['version'])].get('repo'))
        for type_id, entry in plan['types'].items():
            where = f'{path.name}: {type_id}'
            if type_id not in declared:
                failures.append(f'{where}: not declared by the pinned manifest')
            if entry.get('kind') not in KINDS or not str(entry.get('module', '')).startswith('flint.'):
                failures.append(f'{where}: needs a kind ({", ".join(KINDS)}) and a flint.* module')
            for o in entry.get('optimize', {}):
                if not re.fullmatch(r'O[0-9]+', o):
                    failures.append(f'{where}: "optimize" names optimizer passes (O1, O2, ...), not {o}')
            for kind, attributes in entry.get('accessors', {}).items():
                if kind not in ('getter', 'setter') or not set(attributes) <= ACCESSOR_ATTRIBUTES:
                    failures.append(f'{where}: "accessors" maps getter or setter to attributes from '
                                    + ', '.join(sorted(ACCESSOR_ATTRIBUTES)))
            found = classifier.classify(type_id) if classifier else None
            if found and found[0] == type_id and found[1]['status'] in ('ported', 'adapted') and found[1].get('d'):
                row = found[1]
                if row['d'] != entry['module'] + '.' + entry.get('d', ''):
                    failures.append(f'{where}: plan says {entry["module"]}.{entry.get("d")}, mapping says {row["d"]}')
                if row.get('rules', []) != entry.get('rules', []):
                    failures.append(f'{where}: plan rules {entry.get("rules", [])} differ from mapping {row.get("rules", [])}')
    return failures


# ---- --tables: the rule tables against their schemas (a JSON Schema 2020-12 subset, so no dependency) ----

def schema_errors(value, schema, where, defs):
    """The places where value breaks schema: type, const, enum, pattern, length and count bounds, properties,
    required, additionalProperties, propertyNames, items, uniqueItems, anyOf, allOf, if/then/else and $ref."""
    if '$ref' in schema:
        return schema_errors(value, defs[schema['$ref'].rsplit('/', 1)[1]], where, defs)
    errors = []
    kinds = {'object': dict, 'array': list, 'string': str, 'boolean': bool, 'null': type(None)}
    t = schema.get('type')
    if t is not None:
        ok = (isinstance(value, int) and not isinstance(value, bool)) if t == 'integer' else \
            (isinstance(value, (int, float)) and not isinstance(value, bool)) if t == 'number' else isinstance(value, kinds[t])
        if not ok:
            return [f'{where}: expected {t}, found {json.dumps(value)[:60]}']
    if 'const' in schema and value != schema['const']:
        errors.append(f'{where}: must be {json.dumps(schema["const"])}')
    if 'enum' in schema and value not in schema['enum']:
        errors.append(f'{where}: {json.dumps(value)[:60]} is not one of {schema["enum"]}')
    if isinstance(value, str):
        if 'pattern' in schema and not re.search(schema['pattern'], value):
            errors.append(f'{where}: {value!r} does not match {schema["pattern"]}')
        if len(value) < schema.get('minLength', 0):
            errors.append(f'{where}: empty')
    if isinstance(value, (int, float)) and not isinstance(value, bool) and value < schema.get('minimum', value):
        errors.append(f'{where}: below {schema["minimum"]}')
    if isinstance(value, dict):
        for key in schema.get('required', ()):
            if key not in value:
                errors.append(f'{where}: needs "{key}"')
        props = schema.get('properties', {})
        for key, v in value.items():
            if 'propertyNames' in schema:
                errors += schema_errors(key, schema['propertyNames'], f'{where} key {key!r}', defs)
            if key in props:
                errors += schema_errors(v, props[key], f'{where}.{key}', defs)
            elif schema.get('additionalProperties') is False:
                errors.append(f'{where}: unknown key "{key}"')
            elif isinstance(schema.get('additionalProperties'), dict):
                errors += schema_errors(v, schema['additionalProperties'], f'{where}.{key}', defs)
    if isinstance(value, list):
        if len(value) < schema.get('minItems', 0) or len(value) > schema.get('maxItems', len(value)):
            errors.append(f'{where}: {len(value)} items')
        if schema.get('uniqueItems') and len({json.dumps(v, sort_keys=True) for v in value}) != len(value):
            errors.append(f'{where}: items repeat')
        if 'items' in schema:
            for i, v in enumerate(value):
                errors += schema_errors(v, schema['items'], f'{where}[{i}]', defs)
    if 'anyOf' in schema and all(schema_errors(value, s, where, defs) for s in schema['anyOf']):
        errors.append(f'{where}: {json.dumps(value)[:80]} matches none of its forms')
    for sub in schema.get('allOf', ()):
        errors += schema_errors(value, sub, where, defs)
    if 'if' in schema:
        branch = 'then' if not schema_errors(value, schema['if'], where, defs) else 'else'
        if branch in schema:
            errors += schema_errors(value, schema[branch], where, defs)
    return errors


# api/compiler file -> schema file; the bindings and plans are api/port-plan's.
TABLE_SCHEMAS = {'identifiers.json': 'identifiers-1.json', 'annotations.json': 'annotations-1.json',
                 'type-map.json': 'type-map-1.json', 'areas.json': 'areas-1.json', 'helpers.json': 'helpers-1.json',
                 'java-object.json': 'java-object-1.json', 'oracle.json': 'oracle-1.json',
                 'control-flow-exceptions.json': 'cfe-1.json', 'rules.json': 'rules-1.json',
                 'init-policy.json': 'init-policy-1.json',
                 'extension-policy.json': 'extension-policy-1.json',
                 'validation.json': 'validation-1.json',
                 'facades.json': 'facades-1.json',
                 'library.json': 'library-1.json'}


def check_tables():
    """Every rule table against its schema, then the cross-table facts a schema can't state."""
    failures = []
    documents = {}

    def validate(path, schema_name):
        schema = json.loads((COMPILER / 'schema' / schema_name).read_text(encoding='utf-8'))
        document = json.loads(path.read_text(encoding='utf-8'))
        rel = path.relative_to(ROOT)
        failures.extend(f'{rel}: {e}' for e in schema_errors(document, schema, '$', schema.get('$defs', {})))
        return document

    for name, schema_name in TABLE_SCHEMAS.items():
        documents[name] = validate(COMPILER / name, schema_name)
    listed = {p.name for p in COMPILER.glob('*.json')}
    for extra in sorted(listed - set(TABLE_SCHEMAS)):
        failures.append(f'api/compiler/{extra}: no schema in TABLE_SCHEMAS (tools/port_plan.py)')
    bindings = validate(PLANS / 'engine-bindings.json', 'engine-bindings-2.json')
    plans = {p.stem: validate(p, 'port-plan-2.json') for p in sorted(PLANS.glob('*.json')) if p.name != 'engine-bindings.json'}

    rules = {r['id']: r for r in documents['rules.json']['rules']}
    if len(rules) != len(documents['rules.json']['rules']):
        failures.append('api/compiler/rules.json: a rule ID repeats')
    for prefix, count in (('R', 28), ('B', 33), ('O', 13)):
        missing = [f'{prefix}{n}' for n in range(1, count + 1) if f'{prefix}{n}' not in rules]
        if missing:
            failures.append(f'api/compiler/rules.json: no row for {", ".join(missing)}')
    mapping_md = (ROOT / 'docs' / 'spring' / 'api-mapping.md').read_text(encoding='utf-8')
    for r in rules.values():
        doc, _, anchor = r['anchor'].partition('#')
        if not (ROOT / doc).is_file():
            failures.append(f'api/compiler/rules.json: {r["id"]}: {doc} does not exist')
        if r['kind'] == 'declaration' and f'### {r["id"]}:' not in mapping_md:
            failures.append(f'api/compiler/rules.json: {r["id"]} is not a heading of docs/spring/api-mapping.md')

    def cite(where, ids):
        for i in ids:
            if i not in rules:
                failures.append(f'{where}: rule {i} is not in api/compiler/rules.json')

    for row in documents['type-map.json']['types']:
        cite(f'api/compiler/type-map.json: {row["java"]}', row.get('rules', []) + ([row['rule']] if 'rule' in row else []))
    java = [row['java'] for row in documents['type-map.json']['types']]
    if len(set(java)) != len(java):
        failures.append('api/compiler/type-map.json: a Java type repeats')
    names = [a['name'] for a in documents['annotations.json']['annotations']]
    if len(set(names)) != len(names):
        failures.append('api/compiler/annotations.json: an annotation repeats')
    for a in documents['annotations.json']['annotations']:
        cite(f'api/compiler/annotations.json: {a["name"]}', a.get('rules', []))
    for name, h in documents['helpers.json']['helpers'].items():
        cite(f'api/compiler/helpers.json: {name}', [h['rule']])
        found = [p for p in (ROOT / 'framework').glob('*/source/' + h['module'].replace('.', '/') + '.d')]
        if not found:
            failures.append(f'api/compiler/helpers.json: {name}: no source declares module {h["module"]}')
        elif not re.search(r'\b' + re.escape(h['function']) + r'\s*\(', found[0].read_text(encoding='utf-8')):
            failures.append(f'api/compiler/helpers.json: {name}: {h["module"]} declares no {h["function"]}')
    for row in documents['identifiers.json']['replace']:
        cite('api/compiler/identifiers.json', [row['rule']])
    for key in ('reserved', 'digitGrouping'):
        cite('api/compiler/identifiers.json', [documents['identifiers.json'][key]['rule']])
    sibling = documents['areas.json']['licenceSibling']['package']
    if not (ROOT / sibling / 'LICENSE').is_file():
        failures.append(f'api/compiler/areas.json: {sibling}/LICENSE does not exist')
    for stem, plan in plans.items():
        if plan.get('upstream') != stem:
            failures.append(f'api/port-plan/{stem}.json: "upstream" must be {stem}')
        for type_id, entry in plan.get('types', {}).items():
            cite(f'api/port-plan/{stem}.json: {type_id}', list(entry.get('optimize', {})))
    for key, row in bindings['bindings'].items():
        if row.get('status') == 'doc' and 'v1Args' in row:
            failures.append(f'api/port-plan/engine-bindings.json: {key}: a doc row keeps v1\'s words in "prose"')
    return failures


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument('--seed', action='store_true')
    group.add_argument('--check', action='store_true')
    parser.add_argument('--tables', action='store_true', help='with --check: validate the rule tables instead')
    args = parser.parse_args(argv)
    if args.tables and not args.check:
        parser.error('--tables goes with --check')
    if args.seed:
        written, unresolved = seed()
        print(json.dumps({'plans': written, 'types': sum(written.values()), 'unresolved': unresolved}, indent=1))
        return 0
    failures = check_tables() if args.tables else check()
    for failure in failures:
        print('PORT PLAN:', failure, file=sys.stderr)
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main())
