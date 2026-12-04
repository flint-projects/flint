#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 The Flint authors
"""The whole-library compile's driver (ADR-038): emit the compiled JDK tree, then type-check it on DMD and LDC in
dependency-ordered waves with a content-hash cache per component, and merge the results into the census.

    python3 tools/compile_library.py emit  [--out DIR] [--jtree DIR]
    python3 tools/compile_library.py build [--out DIR] [--compilers dmd,ldc2] [--jobs N] [--no-cache]
    python3 tools/compile_library.py all   [...]
    python3 tools/compile_library.py surprises [--out DIR] [--unvalidated DIR]

`surprises` is G9's gate metric (graalvm-design.md section 8): every D error of the validated tree is a surprise (no
analysis rule predicted it), target 0. With --unvalidated DIR (a tree emitted with `--validate off` and built), each
of that tree's errors is classified against the validated tree's findings.json: predicted when a finding names the
member the error falls in, or a finding of the same module has a V-rule whose `predicts` patterns
(api/compiler/validation.json) match the message; otherwise it is a surprise too. It writes <out>/surprises.json
(flint.surprises/1) and exits 1 when any surprise remains.

The emit is `flint-porter compile-library` (whole-library: declaration facts are global, about 20 s). The build reads
the tree's module import graph, collapses its cycles into strongly connected components (Tarjan), and compiles the
condensed DAG wave by wave: a component starts once every component it imports has finished, up to --jobs at once
(default FLINT_PROBE_JOBS, else 24 of venus's 32 threads). Each component is one compiler run over its modules (and
the instantiation probes of its generic types) with `-o- -verrors=0`; an error counts against the module whose file it
names. A component's cache key is the compiler, its flags, its modules' text and the interface text of every module it
reaches (a module with a template contributes its whole text, since an instantiation compiles its bodies), so a
compiler fix rebuilds only the components whose emitted text, or whose dependencies' interfaces, changed. Results
stream to <out>/build-progress.jsonl as components finish, and land in census.json's "build" section in a fixed order,
so the census doesn't depend on the job count or completion order.
"""

import argparse
import collections
import concurrent.futures
import hashlib
import json
import os
import re
import subprocess
import sys
import threading
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_OUT = os.path.join(ROOT, '.flint', 'compile-lib', 'tree')
DEFAULT_JTREE = os.path.join(ROOT, '.flint', 'compile-lib', 'jtree-e07da191')
COMPILERS = {
    'dmd': os.path.join(ROOT, '.tools', 'dmd2', 'linux', 'bin64', 'dmd'),
    'ldc2': os.path.join(ROOT, '.tools', 'ldc2-1.43.0-linux-x86_64', 'bin', 'ldc2'),
}
FLAGS = ['-o-', '-verrors=0', '-preview=dip1000']
ERROR = re.compile(r'^(?P<file>[^\s(]+\.d)\((?P<line>\d+)(?:,\d+)?\): '
                   r'(?P<kind>Error|Deprecation|Warning): (?P<msg>.*)$')


def repo_import_roots():
    text = open(os.path.join(ROOT, 'dub.sdl'), encoding='utf-8').read()
    out = []
    for p in re.findall(r'subPackage "([^"]+)"', text):
        d = os.path.join(ROOT, p, 'source')
        if os.path.isdir(d):
            out.append(d)
    return out


def emit(args):
    porter = os.path.join(ROOT, '.flint', 'bin', 'flint-porter')
    cmd = [porter, 'compile-library', '--jtree', args.jtree, '--out', args.out, '--build-init',
           'false' if args.no_build_init else 'true']
    if getattr(args, 'validate', 'on') == 'off':
        cmd += ['--validate', 'off']
    if getattr(args, 'o4', 'off') != 'off':
        cmd += ['--o4', args.o4]
    start = time.monotonic()
    env = dict(os.environ, FLINT_ROOT=ROOT)
    env.setdefault('JAVA_TOOL_OPTIONS', '-Xmx2g')
    proc = subprocess.run(cmd, capture_output=True, text=True, env=env)
    sys.stderr.write(proc.stderr)
    if proc.returncode != 0:
        sys.exit(proc.returncode)
    print('emit: %.1f s' % (time.monotonic() - start))


# ---- the graph ----

def tarjan(nodes, edges):
    """Strongly connected components, each sorted, in reverse topological order (dependencies first)."""
    index, low, on, stack, comps = {}, {}, set(), [], []
    counter = [0]
    sys.setrecursionlimit(100000)

    def strong(v):
        index[v] = low[v] = counter[0]
        counter[0] += 1
        stack.append(v)
        on.add(v)
        for w in sorted(edges.get(v, ())):
            if w not in index:
                strong(w)
                low[v] = min(low[v], low[w])
            elif w in on:
                low[v] = min(low[v], index[w])
        if low[v] == index[v]:
            comp = []
            while True:
                w = stack.pop()
                on.discard(w)
                comp.append(w)
                if w == v:
                    break
            comps.append(sorted(comp))

    for v in sorted(nodes):
        if v not in index:
            strong(v)
    return comps


BODY_MARK = re.compile(r'^\s*// (port:translated|compiler:stub) ')


# A declaration whose body D reads for its attributes (inferred pure, nothrow, @safe, @nogc): a function template
# (`name(T)(...)`, O4's `name()(...)`) or an `auto` function. Its body stays in the interface text.
INFERRED = re.compile(r'\w\s*\([^()]*\)\s*\(|^\s*(?:[a-z@]+\s+)*auto\s+\w+\s*\(')

IMPORT = re.compile(r'(?<![\w.])import\s+([\w.\s,=]+?)\s*[:;]')
LAZY_IMPORT = re.compile(r'imported!"([\w.]+)"')


def text_imports(text):
    """The modules a D text imports anywhere: module-level, static and selective imports and those inside function
    bodies (`import a.b : C;`, `static import a.b;`, `import x = a.b;`, `import a.b, c.d;`)."""
    out = set()
    for match in IMPORT.finditer(text):
        for part in match.group(1).split(','):
            name = part.split('=')[-1].strip()
            if re.fullmatch(r'[A-Za-z_]\w*(\.[A-Za-z_]\w*)*', name):
                out.add(name)
    # a lazily imported spelling (G9's CL66) changes what an instantiating module's check reads
    out.update(LAZY_IMPORT.findall(text))
    return out


def interface_text(text):
    """A module's text without its function bodies (the lines from a body's opening brace, whose next line is the
    body marker, to the closing brace at the same indent): what a dependent's type check reads of it."""
    lines = text.split('\n')
    out = []
    i = 0
    while i < len(lines):
        line = lines[i]
        if line.strip() == '{' and i + 1 < len(lines) and BODY_MARK.match(lines[i + 1]) and \
                not (out and INFERRED.search(out[-1])):
            indent = line[:len(line) - len(line.lstrip())]
            j = i + 1
            while j < len(lines) and lines[j] != indent + '}':
                j += 1
            out.append(indent + '{}')
            i = j + 1
            continue
        if not line.startswith('import ') and not line.startswith('static import '):
            out.append(line)  # a module's private imports aren't its dependents' input
        i += 1
    return '\n'.join(out)


TEMPLATE = re.compile(r'^\s*(?:(?:final|abstract|static|private|package|protected|public)\s+)*'
                      r'(?:class|interface|struct)\s+\w+\(', re.M)


class Tree:
    def __init__(self, out, split=False):
        self.out = out
        census = json.load(open(os.path.join(out, 'census.json'), encoding='utf-8'))
        self.census = census
        self.modules = {}  # module -> path
        self.imports = {}
        for m in census['modules']['list']:
            self.modules[m['module']] = os.path.join(out, m['path'])
            self.imports[m['module']] = m.get('imports') or []
        for dirpath, _dirs, files in os.walk(os.path.join(out, 'packages')):
            for f in files:
                if f.endswith('.d'):
                    p = os.path.join(dirpath, f)
                    head = open(p, encoding='utf-8').read(65536)
                    mm = re.search(r'^module\s+([\w.]+);', head, re.M)
                    if mm and mm.group(1) not in self.modules:
                        self.modules[mm.group(1)] = p
                        self.imports[mm.group(1)] = []
        self.text = {m: open(p, encoding='utf-8').read() for m, p in self.modules.items()}
        # the cache key's dependencies are every module the text imports too: a runtime module the census doesn't
        # list, and an import a function body declares (G9's CL48), change what the module's check reads; the
        # components (the build's schedule) stay on the printed imports
        self.key_edges = {m: sorted((set(self.imports[m]) | text_imports(t)) & set(self.modules))
                          for m, t in self.text.items()}
        self.probes = collections.defaultdict(list)
        probes = json.load(open(os.path.join(out, 'probes.json'), encoding='utf-8'))
        for pr in probes:
            module = pr['import'].split(' : ')[0]
            self.probes[module].append(pr)
        edges = {m: [i for i in self.imports[m] if i in self.modules] for m in self.modules}
        self.edges = edges
        self.comps = tarjan(list(self.modules), edges)
        self.scc_sizes = sorted((len(c) for c in self.comps), reverse=True)
        if split:
            # each module its own job: D type-checks a module of a cycle alone (imports are analysed on demand),
            # so the cycle doesn't serialize the build; the cache key still reads the reached modules' interfaces
            self.comps = [[m] for m in sorted(self.modules)]
        self.comp_of = {}
        for i, c in enumerate(self.comps):
            for m in c:
                self.comp_of[m] = i
        self.deps = []
        for i, c in enumerate(self.comps):
            d = set()
            for m in c:
                for w in edges[m]:
                    if self.comp_of[w] != i:
                        d.add(self.comp_of[w])
            self.deps.append(sorted(d))
        if split:
            self.deps = [[] for _ in self.comps]  # no waits: a module's check reads its imports' sources
        self.depth = []
        for i in range(len(self.comps)):  # dependencies come first in Tarjan's order
            self.depth.append(1 + max((self.depth[d] for d in self.deps[i]), default=0))
        self.iface = {}
        for m, t in self.text.items():
            self.iface[m] = t if TEMPLATE.search(t) else interface_text(t)

    def reach(self, comp):
        """Every module a component's modules import, transitively, outside the component (the cache key's: printed
        imports, imports inside bodies, and a runtime module's own)."""
        seen, todo = set(), list(self.comps[comp])
        own = set(self.comps[comp])
        while todo:
            m = todo.pop()
            for w in self.key_edges[m]:
                if w not in seen and w not in own:
                    seen.add(w)
                    todo.append(w)
        return sorted(seen)

    def probe_text(self, comp):
        lines, n = [], 0
        for m in self.comps[comp]:
            for pr in self.probes.get(m, ()):
                lines.append('import %s;' % pr['import'])
                for st in pr.get('static') or ():
                    lines.append('static import %s;' % st)
                lines.append('alias Probe%d = %s;' % (n, pr['type']))
                lines.append('static if (is(Probe%d == class)) private __gshared Probe%d probeObject%d;' % (n, n, n))
                n += 1
        if not lines:
            return ''
        return 'module flint_compile_library_probe_%d;\n\n%s\n' % (comp, '\n'.join(lines))


def cache_key(tree, comp, head):
    """A component's build-cache key: the compiler, flags and tables (head), its modules' texts and probes, and the
    interface text of every module it reaches (attributes, constructors and the bodies D infers attributes from)."""
    h = hashlib.sha256()
    h.update(head)
    for m in tree.comps[comp]:
        h.update(m.encode() + b'\0' + tree.text[m].encode())
    h.update(tree.probe_text(comp).encode())
    for m in tree.reach(comp):
        h.update(m.encode() + b'\0' + tree.iface[m].encode())
    return h.hexdigest()


def compiler_id(path):
    proc = subprocess.run([path, '--version'], capture_output=True, text=True)
    return proc.stdout.split('\n')[0]


def normalize(msg):
    msg = re.sub(r'`[^`]*`', 'X', msg)
    msg = re.sub(r'\b\d+\b', 'N', msg)
    return msg


def build(args):
    tree = Tree(args.out, split=getattr(args, 'split', False))
    roots = repo_import_roots()
    includes = ['-I' + d for d in sorted(set(os.path.dirname(os.path.dirname(p)) for p in []))]
    tree_roots = sorted(set(os.path.join(args.out, 'packages', d, 'source')
                            for d in os.listdir(os.path.join(args.out, 'packages'))))
    includes = ['-I' + d for d in tree_roots + roots]
    jobs = args.jobs or int(os.environ.get('FLINT_PROBE_JOBS', '0') or 0) or 24
    cache_root = os.path.join(os.path.dirname(args.out), 'cache')
    probe_dir = os.path.join(os.path.dirname(args.out), 'probes')
    os.makedirs(probe_dir, exist_ok=True)
    progress = open(os.path.join(args.out, 'build-progress.jsonl'), 'w', encoding='utf-8')
    lock = threading.Lock()
    path_module = {os.path.realpath(p): m for m, p in tree.modules.items()}
    tables = hashlib.sha256()
    for name in sorted(os.listdir(os.path.join(ROOT, 'api', 'compiler'))):
        p = os.path.join(ROOT, 'api', 'compiler', name)
        if os.path.isfile(p):
            tables.update(open(p, 'rb').read())
    results = {}
    timing = {}
    for cname in args.compilers.split(','):
        path = COMPILERS[cname]
        cid = compiler_id(path)
        os.makedirs(os.path.join(cache_root, cname), exist_ok=True)
        done = {}
        hits = [0]

        head = (cid + '\0' + ' '.join(FLAGS) + '\0').encode() + tables.digest()

        def key(comp):
            return cache_key(tree, comp, head)

        def run(comp):
            k = key(comp)
            cached = os.path.join(cache_root, cname, k + '.json')
            if not args.no_cache and os.path.exists(cached):
                with lock:
                    hits[0] += 1
                return json.load(open(cached, encoding='utf-8'))
            files = [tree.modules[m] for m in tree.comps[comp]]
            probe = tree.probe_text(comp)
            if probe:
                pp = os.path.join(probe_dir, '%s-%d.d' % (cname, comp))
                with open(pp, 'w', encoding='utf-8') as f:
                    f.write(probe)
                files.append(pp)
            start = time.monotonic()
            proc = subprocess.run([path] + FLAGS + includes + files, capture_output=True, text=True)
            errors = collections.defaultdict(list)
            elsewhere = collections.defaultdict(list)
            for line in proc.stdout.splitlines() + proc.stderr.splitlines():
                mm = ERROR.match(line)
                if not mm or mm.group('kind') != 'Error':
                    continue
                f = os.path.realpath(mm.group('file'))
                module = path_module.get(f)
                if module is None and f.startswith(os.path.realpath(probe_dir)):
                    module = 'probe'
                if module is None:
                    continue
                if module != 'probe' and tree.comp_of.get(module) != comp:
                    # an instantiation from this component failed inside another's template
                    elsewhere[module].append('%s: %s' % (mm.group('line'), mm.group('msg')))
                    continue
                errors[module].append('%s: %s' % (mm.group('line'), mm.group('msg')))
            res = {'modules': tree.comps[comp], 'exit': proc.returncode, 'seconds': round(time.monotonic() - start, 2),
                   'errors': {m: v for m, v in sorted(errors.items())},
                   'instantiated': {m: v[:20] for m, v in sorted(elsewhere.items())}}
            if proc.returncode != 0 and not errors and not elsewhere:
                res['errors'] = {'(unattributed)': [l for l in (proc.stderr or proc.stdout).splitlines()[:5]]}
            with open(cached, 'w', encoding='utf-8') as f:
                json.dump(res, f)
            return res

        start = time.monotonic()
        pending = {i: set(d) for i, d in enumerate(tree.deps)}
        dependents = collections.defaultdict(list)
        for i, d in enumerate(tree.deps):
            for x in d:
                dependents[x].append(i)
        with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
            futures = {pool.submit(run, i): i for i, d in pending.items() if not d}
            while futures:
                finished, _ = concurrent.futures.wait(futures, return_when=concurrent.futures.FIRST_COMPLETED)
                for fut in finished:
                    i = futures.pop(fut)
                    res = fut.result()
                    done[i] = res
                    with lock:
                        progress.write(json.dumps({'compiler': cname, 'component': i, 'wave': tree.depth[i],
                                                   'modules': len(res['modules']),
                                                   'failed': sorted(res['errors'])}) + '\n')
                        progress.flush()
                    for j in dependents[i]:
                        pending[j].discard(i)
                        if not pending[j] and j not in done and j not in futures.values():
                            futures[pool.submit(run, j)] = j
        timing[cname] = {'seconds': round(time.monotonic() - start, 1), 'cacheHits': hits[0],
                         'components': len(tree.comps), 'jobs': jobs}
        results[cname] = done
        print('%s: %d components, %.1f s, %d cached' % (cname, len(tree.comps), timing[cname]['seconds'], hits[0]))
    progress.close()
    merge(args, tree, results, timing)


def g2_structure(path, census):
    """The component structure G2's module edges give (flint-porter analysis --report): what the real calls' graph
    (links: dispatch targets; names: what reachable code names) would make of the build DAG, beside the printed
    imports' (graalvm-design.md section 10). Reported, not scheduled: a dispatch link isn't a compile dependency."""
    a = json.load(open(path, encoding='utf-8'))
    module = {m['java']: m['module'] for m in census['modules']['list']}
    out = {}
    for label, kinds in (('links', {'links'}), ('names', {'names'}), ('links+names', {'links', 'names'})):
        edges = collections.defaultdict(set)
        for e in a['moduleEdges']:
            if e['kind'] in kinds:
                f, t = module.get(e['from'].replace('$', '.')), module.get(e['to'].replace('$', '.'))
                if f and t and f != t:
                    edges[f].add(t)
        comps = tarjan(list(module.values()), edges)
        out[label] = {'components': len(comps), 'largest': sorted((len(c) for c in comps), reverse=True)[:5]}
    out['unreachableMethods'] = len(a.get('unreachable', []))
    return out


def merge(args, tree, results, timing):
    census = tree.census
    sizes = sorted(((len(c), c[0]) for c in tree.comps), reverse=True)
    build_scc = {'largestSCC': tree.scc_sizes[0] if tree.scc_sizes else 0, 'split': bool(getattr(args, 'split', False))}
    build = {'graph': {'modules': len(tree.modules), 'components': len(tree.comps),
                       'criticalPathDepth': max(tree.depth) if tree.depth else 0,
                       'largest': [{'modules': n, 'first': first} for n, first in sizes[:10]], **build_scc},
             'compilers': {}}
    dub_of = {m['module']: m['dub'] for m in census['modules']['list']}
    every = {}  # every error, by compiler and module: the surprises metric's input (G9)
    for cname, done in results.items():
        every[cname] = collections.defaultdict(list)
        for i in sorted(done):
            for m, errs in done[i]['errors'].items():
                every[cname][m].extend(errs)
            # an instance a component makes that fails in another module's text is a surprise too
            for m, errs in done[i].get('instantiated', {}).items():
                for e in errs:
                    if e not in every[cname][m]:
                        every[cname][m].append(e)
        every[cname] = dict(every[cname])
        failed = {}
        causes = collections.Counter()
        first = {}
        for i in sorted(done):
            for module, errs in done[i]['errors'].items():
                failed[module] = len(errs)
                if module == '(unattributed)':
                    causes['(unattributed: %s)' % normalize(errs[0])[:120]] += 1
                    first[module] = errs[:3]
                    continue
                for e in errs:
                    msg = e.split(': ', 1)[1] if ': ' in e else e
                    causes[normalize(msg)] += 1
                first[module] = errs[:3]
        instantiated = collections.Counter()
        inst_first = {}
        for i in sorted(done):
            for module, errs in done[i].get('instantiated', {}).items():
                for e in errs:
                    msg = e.split(': ', 1)[1] if ': ' in e else e
                    instantiated[normalize(msg)] += 1
                    inst_first.setdefault(module, errs[:3])
        mods = [m for m in tree.modules if not m.startswith('flint_compile_library_probe')]
        ok = [m for m in mods if m not in failed]
        pk_fail = collections.Counter(dub_of.get(m, '?') for m in failed if m in dub_of)
        packages = {}
        for p in census['modules']['packages']:
            packages[p['name']] = {'modules': p['modules'], 'failingModules': pk_fail.get(p['name'], 0)}
        build['compilers'][cname] = {
            'timing': timing[cname],
            'modulesClean': len(ok), 'modulesFailing': len([m for m in failed if m != 'probe']),
            'probeErrors': failed.get('probe', 0),
            'errors': sum(failed.values()),
            'causes': [[n, c] for c, n in causes.most_common(40)],
            'packages': packages,
            'failing': {m: first[m] for m in sorted(failed)},
            'instantiationCauses': [[n, c] for c, n in instantiated.most_common(20)],
            'instantiationFailing': {m: inst_first[m] for m in sorted(inst_first)},
        }
    if getattr(args, 'analysis', None) and os.path.exists(args.analysis):
        build['graph']['g2'] = g2_structure(args.analysis, census)
    census['build'] = build
    with open(os.path.join(args.out, 'census.json'), 'w', encoding='utf-8') as f:
        json.dump(census, f, indent=1)
        f.write('\n')
    with open(os.path.join(args.out, 'build-errors.json'), 'w', encoding='utf-8') as f:
        json.dump({'schema': 'flint.compile-library-errors/1', 'compilers': every}, f, indent=1, sort_keys=True)
        f.write('\n')
    summary = []
    for cname, b in build['compilers'].items():
        summary.append('\n| %s | Value |\n|---|---:|' % cname)
        summary.append('| modules clean / failing | %d / %d |' % (b['modulesClean'], b['modulesFailing']))
        summary.append('| errors (probe errors) | %d (%d) |' % (b['errors'], b['probeErrors']))
        summary.append('| wall time, cache hits | %.1f s, %d |' % (b['timing']['seconds'], b['timing']['cacheHits']))
        for p, v in sorted(b['packages'].items()):
            summary.append('| package %s: modules failing | %d of %d |' % (p, v['failingModules'], v['modules']))
        summary.append('\n| %s error cause | Errors |\n|---|---:|' % cname)
        for n, c in b['causes'][:20]:
            summary.append('| %s | %d |' % (c.replace('|', '\\|'), n))
    g = build['graph']
    summary.insert(0, '\n| Build graph | Value |\n|---|---:|\n| modules | %d |\n| components (SCCs) | %d |\n'
                      '| critical-path depth | %d |\n| largest component | %d modules (%s) |' % (
                          g['modules'], g['components'], g['criticalPathDepth'], g['largest'][0]['modules'],
                          g['largest'][0]['first']))
    path = os.path.join(args.out, 'summary.md')
    text = open(path, encoding='utf-8').read().split('\n<!-- build -->')[0]
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text + '\n<!-- build -->\n' + '\n'.join(summary) + '\n')
    print('\n'.join(summary))


# ---- sizes ----

SIZE_FLAGS = {'O3': ['-O3', '-release', '-boundscheck=safeonly'], 'Oz': ['-Oz', '-release', '-boundscheck=safeonly']}


def object_stats(path):
    """(loadable bytes: text + data + bss as `size` reports them, defined template-instance symbols) of an object."""
    out = subprocess.run(['size', path], capture_output=True, text=True).stdout.splitlines()
    loadable = 0
    if len(out) > 1:
        f = out[1].split()
        loadable = int(f[0]) + int(f[1]) + int(f[2])
    syms = subprocess.run(['nm', '--defined-only', path], capture_output=True, text=True).stdout.splitlines()
    templates = sum(1 for l in syms if '__T' in l.split()[-1])
    return loadable, templates


def sizes(args):
    """Per-module object bytes and template-instance counts on LDC -O3 and -Oz (leaf objects, each module compiled
    with its component; the build's failing modules are left out), beside today's hand-written module of the same
    leaf where one exists (flint.<path> for flint.jdk.<path>), for information only."""
    tree = Tree(args.out)
    census = tree.census
    failing = set()
    for b in census.get('build', {}).get('compilers', {}).values():
        failing |= set(b['failing'])
    roots = repo_import_roots()
    tree_roots = sorted(os.path.join(args.out, 'packages', d, 'source')
                        for d in os.listdir(os.path.join(args.out, 'packages')))
    includes = ['-I' + d for d in tree_roots + roots]
    ldc = COMPILERS['ldc2']
    work = os.path.join(os.path.dirname(args.out), 'objs')
    jobs = args.jobs or int(os.environ.get('FLINT_PROBE_JOBS', '0') or 0) or 24
    repo = {}
    for r in roots:
        for dirpath, _d, files in os.walk(r):
            for f in files:
                if f.endswith('.d'):
                    p = os.path.join(dirpath, f)
                    repo[os.path.relpath(p, r)[:-2].replace('/', '.')] = p
    prefix = census['prefix'] + '.'
    result = {}
    for level, flags in SIZE_FLAGS.items():
        out_dir = os.path.join(work, level)
        os.makedirs(out_dir, exist_ok=True)

        def comp_job(m):
            # one module per run: an instantiation that fails elsewhere stops only the modules that make it
            d = os.path.join(out_dir, 'c')
            os.makedirs(d, exist_ok=True)
            o = os.path.join(d, m + '.o')
            proc = subprocess.run([ldc, '-c', '-preview=dip1000', '-of=' + o] + flags + includes + [tree.modules[m]],
                                  capture_output=True, text=True)
            if proc.returncode != 0 or not os.path.exists(o):
                return {}
            return {m: object_stats(o)}

        def hand_job(m):
            hand = 'flint.' + m[len(prefix):]
            path = repo.get(hand)
            if not path:
                return m, None
            d = os.path.join(out_dir, 'hand')
            os.makedirs(d, exist_ok=True)
            o = os.path.join(d, hand + '.o')
            proc = subprocess.run([ldc, '-c', '-preview=dip1000', '-of=' + o] + flags + includes + [path],
                                  capture_output=True, text=True)
            if proc.returncode != 0 or not os.path.exists(o):
                return m, None
            return m, object_stats(o)

        census_modules = {x['module'] for x in census['modules']['list']}
        start = time.monotonic()
        with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
            merged = {}
            for st in pool.map(comp_job, sorted(m for m in census_modules if m not in failing)):
                merged.update(st)
            hands = dict(pool.map(hand_job, sorted(merged)))
        result[level] = {'seconds': round(time.monotonic() - start, 1), 'modules': {
            m: {'bytes': merged[m][0], 'templates': merged[m][1],
                **({'handBytes': hands[m][0], 'handTemplates': hands[m][1]} if hands.get(m) else {})}
            for m in sorted(merged)}}
        tot = sum(v[0] for v in merged.values())
        print('%s: %d modules measured, %d bytes, %d template instances, %d with a hand module (%.1f s)' % (
            level, len(merged), tot, sum(v[1] for v in merged.values()),
            sum(1 for v in hands.values() if v), result[level]['seconds']))
        subprocess.run(['rm', '-rf', out_dir])
    for level, r in result.items():
        mods = r['modules']
        both = [v for v in mods.values() if 'handBytes' in v]
        r['totals'] = {'modules': len(mods), 'bytes': sum(v['bytes'] for v in mods.values()),
                       'templates': sum(v['templates'] for v in mods.values()),
                       'withHand': len(both), 'compiledBytesWithHand': sum(v['bytes'] for v in both),
                       'handBytes': sum(v['handBytes'] for v in both),
                       'compiledTemplatesWithHand': sum(v['templates'] for v in both),
                       'handTemplates': sum(v['handTemplates'] for v in both)}
    census['sizes'] = result
    with open(os.path.join(args.out, 'census.json'), 'w', encoding='utf-8') as f:
        json.dump(census, f, indent=1)
        f.write('\n')
    for level, r in result.items():
        print(level, json.dumps(r['totals']))


# ---- surprises (G9) ----

MARKER = re.compile(r'//\s*(?:port:translated|compiler:stub|compiler:forward)\s+(\S+?)(?::|\s|$)')


def member_at(lines, n):
    """The element whose body holds 1-based line n: a marker on the next few lines (an error on a function's head),
    else the nearest one above."""
    for i in range(n - 1, min(n + 4, len(lines))):
        m = MARKER.search(lines[i])
        if m:
            return m.group(1)
    for i in range(min(n - 1, len(lines) - 1), -1, -1):
        m = MARKER.search(lines[i])
        if m:
            return m.group(1)
        head = re.match(r'^(\s*)(?:final |abstract |static )*(?:class|interface|struct) ', lines[i])
        if head and len(head.group(1)) < 8:
            return ''  # a member type's head; a deeper one is a local class inside a body: keep looking up
    return ''


def primary(errs):
    """An error list's errors as (line, message, cascade): supplemental lines left out; cascade marks the messages
    validation.json lists as following an earlier error (an instance that failed elsewhere)."""
    table = json.load(open(os.path.join(ROOT, 'api', 'compiler', 'validation.json'), encoding='utf-8'))
    cascades = [re.compile(c) for c in table['cascades']['names']]
    out = []
    for e in errs:
        m = re.match(r'^(\d+): (.*)$', e)
        if not m:
            continue
        msg = m.group(2)
        out.append((int(m.group(1)), msg, any(c.search(msg) for c in cascades)))
    return out


def surprises(args):
    table = json.load(open(os.path.join(ROOT, 'api', 'compiler', 'validation.json'), encoding='utf-8'))
    predicts = {r['id']: [re.compile(p) for p in r['predicts']] for r in table['rules']}
    validated = json.load(open(os.path.join(args.out, 'build-errors.json'), encoding='utf-8'))['compilers']
    report = {'schema': 'flint.surprises/1', 'tree': os.path.basename(os.path.normpath(args.out)), 'validated': {},
              'unvalidated': None}
    total = 0
    for cname, mods in sorted(validated.items()):
        errs = [(m, e) for m, es in sorted(mods.items()) for e in es if not e.startswith(' ')]
        report['validated'][cname] = {'errors': len(errs), 'modules': len(mods), 'examples': errs[:20]}
        total += len(errs)
    if args.unvalidated:
        findings = json.load(open(os.path.join(args.out, 'findings.json'), encoding='utf-8'))['findings']
        by_element = collections.defaultdict(set)
        by_module = collections.defaultdict(set)
        by_name = collections.defaultdict(set)  # a finding's member and type simple names: the symbols D's messages print
        vrule_of = table.get('analysisRules', {}).get('rules', {})
        for f in findings:
            f['vrule'] = f.get('vrule') or vrule_of.get(f['rule'], '')
            by_element[f['element']].add(f.get('vrule') or f['rule'])
            if f.get('module'):
                by_module[f['module']].add(f.get('vrule') or '')
            element = f['element'].split('@')[0]
            owner, _, member = element.partition('#')
            member = member.split('(')[0]
            if member and member != '<init>':
                by_name[member].add(f.get('vrule') or '')
            if owner:
                by_name[owner.rsplit('.', 1)[-1]].add(f.get('vrule') or '')
            if '@' in f['element']:  # a synthesized member names the class it is declared in after the @
                cls = f['element'].rsplit('@', 1)[1].split('#')[0]
                by_name[re.split(r'[.$]', cls)[-1]].add(f.get('vrule') or '')
        tree = Tree(args.unvalidated)
        errors = json.load(open(os.path.join(args.unvalidated, 'build-errors.json'), encoding='utf-8'))['compilers']
        un = {}
        for cname, mods in sorted(errors.items()):
            counts = collections.Counter()
            by_rule = collections.Counter()
            left = []
            # a cascade (an instance that failed in another module) is predicted when a module it imports,
            # transitively, has a predicted error of its own
            caused = set()
            for module, errs in mods.items():
                lines = tree.text.get(module, '').split('\n')
                for line, msg, cascade in primary(errs):
                    element = member_at(lines, line) if module in tree.text else ''
                    if not cascade and (by_element.get(element) or any(
                            any(p.search(msg) for p in predicts.get(v, ())) for v in by_module.get(module, ()))):
                        caused.add(module)

            def reaches_cause(module):
                seen, todo = set(), [module]
                while todo:
                    m = todo.pop()
                    for w in tree.edges.get(m, ()):
                        if w in caused:
                            return True
                        if w not in seen:
                            seen.add(w)
                            todo.append(w)
                return False

            for module, errs in sorted(mods.items()):
                lines = tree.text.get(module, '').split('\n')
                for line, msg, cascade in primary(errs):
                    element = member_at(lines, line) if module in tree.text else ''
                    rules = by_element.get(element, set()) if element else set()
                    how = ''
                    if rules:
                        how = 'member'
                    else:
                        for v in by_module.get(module, ()):
                            if any(p.search(msg) for p in predicts.get(v, ())):
                                how, rules = 'module', {v}
                                break
                    if not how:
                        # a finding on a symbol the message names (CL30 widened the callee in its own module; CL45
                        # implemented the local class of the method its path names)
                        words = set(re.findall(r'\w+', ' '.join(re.findall(r'`([^`]*)`', msg))))
                        words |= {w.rstrip('_') for w in words}  # R19/R24's underscores
                        for w in sorted(words):
                            for v in by_name.get(w, ()):
                                if any(p.search(msg) for p in predicts.get(v, ())):
                                    how, rules = 'symbol', {v}
                                    break
                            if how:
                                break
                    if not how and cascade and (module in caused or reaches_cause(module)):
                        how = 'cascade'
                    if not how and cascade:
                        # an instance of a type the analysis decided on failed (its error is in another file)
                        words = set(re.findall(r'\w+', ' '.join(re.findall(r'`([^`]*)`', msg))))
                        if any(w in by_name for w in words):
                            how = 'cascade'
                    if not how and cascade and module == 'probe':
                        # the probe's instance failed in the template's own module
                        for sym in re.findall(r'`([\w.]+)!', msg):
                            owner = sym
                            while owner and owner not in tree.text:
                                owner = owner.rpartition('.')[0]
                            if owner and (owner in caused or reaches_cause(owner)):
                                how = 'cascade'
                    if how:
                        counts['predicted (' + how + ')'] += 1
                        for r in rules:
                            by_rule[r] += 1
                    else:
                        counts['surprise'] += 1
                        left.append({'module': module, 'line': line, 'element': element, 'message': msg[:300]})
            un[cname] = {'errors': sum(counts.values()), 'predicted': counts['predicted (member)'] +
                         counts['predicted (module)'] + counts['predicted (cascade)'] + counts['predicted (symbol)'],
                         'predictedBySymbol': counts['predicted (symbol)'],
                         'predictedByMember': counts['predicted (member)'],
                         'predictedByModule': counts['predicted (module)'],
                         'predictedByCascade': counts['predicted (cascade)'], 'surprises': counts['surprise'],
                         'byRule': dict(sorted(by_rule.items())), 'surpriseList': left[:200]}
            total += counts['surprise']
        report['unvalidated'] = un
    report['surprises'] = total
    with open(os.path.join(args.out, 'surprises.json'), 'w', encoding='utf-8') as f:
        json.dump(report, f, indent=1, sort_keys=True)
        f.write('\n')
    for cname, v in sorted(report['validated'].items()):
        print('validated %s: %d errors (surprises) in %d modules' % (cname, v['errors'], v['modules']))
    for cname, v in sorted((report['unvalidated'] or {}).items()):
        print('unvalidated %s: %d errors, %d predicted (%d by member, %d by module, %d by symbol, %d cascades), '
              '%d surprises' % (cname, v['errors'], v['predicted'], v['predictedByMember'], v['predictedByModule'],
                                v['predictedBySymbol'], v['predictedByCascade'], v['surprises']))
    print('surprises: %d' % total)
    return 1 if total else 0
def oracle(args):
    """Replays every compiled body against Temurin on DMD and LDC. The D compilers' surprises (the modules the build
    rejects, G9's) would stop every runner that imports them, so the oracle runs on a quarantined tree: the same
    compile with those modules' types refused, rebuilt until it type-checks, in <out>-oracle. Its results merge into
    the main census's "oracle" section."""
    porter = os.path.join(ROOT, '.flint', 'bin', 'flint-porter')
    qout = args.out.rstrip('/') + '-oracle'
    scratch = os.path.join(os.path.dirname(args.out), 'oracle')
    jobs = str(args.jobs or int(os.environ.get('FLINT_PROBE_JOBS', '0') or 0) or 24)
    env = dict(os.environ, FLINT_ROOT=ROOT)
    env.setdefault('JAVA_TOOL_OPTIONS', '-Xmx1g -XX:ActiveProcessorCount=2')
    start = time.monotonic()
    quarantine = [os.path.join(os.path.dirname(args.out), 'quarantine-0.json')]
    subprocess.run(['cp', os.path.join(args.out, 'census.json'), quarantine[0]], check=True)
    rounds = 0
    for rounds in range(1, 5):
        proc = subprocess.run([porter, 'compile-library', '--jtree', args.jtree, '--out', qout, '--quarantine',
                               ','.join(quarantine), '--build-init', 'false' if args.no_build_init else 'true']
                              + (['--o4', args.o4] if getattr(args, 'o4', 'off') != 'off' else []),
                              capture_output=True, text=True, env=env)
        if proc.returncode != 0:
            sys.stderr.write(proc.stderr[-3000:])
            sys.exit(proc.returncode)
        qargs = argparse.Namespace(**vars(args))
        qargs.out = qout
        build(qargs)
        census = json.load(open(os.path.join(qout, 'census.json'), encoding='utf-8'))
        failing = set()
        for b in census['build']['compilers'].values():
            failing |= set(m for m in b['failing'] if m not in ('probe', '(unattributed)'))
        print('oracle tree round %d: %d modules still failing' % (rounds, len(failing)))
        if not failing:
            break
        path = os.path.join(os.path.dirname(args.out), 'quarantine-%d.json' % rounds)
        subprocess.run(['cp', os.path.join(qout, 'census.json'), path], check=True)
        quarantine.append(path)
    cmd = [porter, 'compile-library', '--jtree', args.jtree, '--out', qout, '--quarantine', ','.join(quarantine),
           '--build-init', 'false' if args.no_build_init else 'true', '--oracle', os.path.join(qout, 'census.json'), '--oracle-scratch', scratch, '--jobs', jobs]
    if getattr(args, 'o4', 'off') != 'off':
        cmd += ['--o4', args.o4]
    proc = subprocess.run(cmd, capture_output=True, text=True, env=env)
    sys.stderr.write(proc.stderr[-3000:])
    print('oracle: %.1f s, exit %d' % (time.monotonic() - start, proc.returncode))
    if not args.keep_scratch:
        subprocess.run(['rm', '-rf', scratch])
    if proc.returncode != 0:
        sys.exit(proc.returncode)
    qcensus = json.load(open(os.path.join(qout, 'census.json'), encoding='utf-8'))
    main_path = os.path.join(args.out, 'census.json')
    main_census = json.load(open(main_path, encoding='utf-8'))
    o = qcensus.get('oracle', {})
    o['quarantinedTree'] = {'rounds': rounds, 'typesEmitted': qcensus['types']['emitted'],
                            'bodiesCompiled': qcensus['bodies']['compiled'],
                            'quarantined': sum(1 for v in qcensus['types']['refusedTypes'].values()
                                               if v.startswith('quarantined'))}
    main_census['oracle'] = o
    with open(main_path, 'w', encoding='utf-8') as f:
        json.dump(main_census, f, indent=1)
        f.write('\n')
    subprocess.run(['cp', os.path.join(qout, 'oracle.json'), os.path.join(args.out, 'oracle.json')])
    lines = ['', '<!-- oracle -->', '| Oracle (quarantined tree) | Value |', '|---|---:|',
             '| compiled bodies / verified / failing / deviations / noOracle | %d / %d / %d / %d / %d |' % (
                 o.get('candidates', 0), o.get('verified', 0), o.get('failing', 0), o.get('deviations', 0),
                 o.get('noOracle', 0))]
    lines += ['', '| noOracle reason | Bodies |', '|---|---:|']
    lines += ['| %s | %d |' % (k, v) for k, v in sorted(o.get('noOracleBy', {}).items(), key=lambda kv: -kv[1])]
    lines += ['', '| deviation | Bodies |', '|---|---:|']
    lines += ['| %s | %d |' % (k, v) for k, v in sorted(o.get('deviationsBy', {}).items(), key=lambda kv: -kv[1])]
    lines += ['', '| failing | Bodies |', '|---|---:|']
    lines += ['| %s | %d |' % (k, v) for k, v in sorted(o.get('failingBy', {}).items(), key=lambda kv: -kv[1])]
    path = os.path.join(args.out, 'summary.md')
    text = open(path, encoding='utf-8').read().split('\n<!-- oracle -->')[0]
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text.rstrip('\n') + '\n' + '\n'.join(lines) + '\n')
    print(json.dumps({k: v for k, v in o.items() if k not in ('results',)}, indent=1)[:3000])


# ---- the import closure a DUB package build needs (C13b) ----

FUNCTION_HEAD = re.compile(r'^(\s*)(?!(?:if|else|while|for|foreach|foreach_reverse|switch|return|catch|with|synchronized|scope|version|static if|assert)\b)(?:[\w!().\[\]*,]+\s+)*(?:this|~this|[A-Za-z_]\w*)\s*\(')
TEMPLATE_HEAD = re.compile(r'(?:\bthis|[A-Za-z_]\w*)\s*\([^()]*\)\s*\(')
CALL = re.compile(r'(?<![\w.!])([A-Za-z_]\w*)\s*(?:!\s*\([^()]*\))?\s*\(')


def code_regions(text):
    """Each line of a D text with whether it is inside a function template (its head has two parameter lists, as
    `f(T)(T x)` or `this()(float x)`, or a constraint): a template's body is compiled only where it is instantiated.
    A head may wrap over continuation lines (dfmt), which belong to it."""
    lines = text.split('\n')
    out = []
    stack = []  # (indent, template) of the enclosing functions
    i = 0
    while i < len(lines):
        line = lines[i]
        indent = len(line) - len(line.lstrip())
        if line.strip() == '}' and stack and indent == stack[-1][0]:
            out.append((line, stack[-1][1]))
            stack.pop()
            i += 1
            continue
        m = FUNCTION_HEAD.match(line)
        if m and not line.rstrip().endswith(';'):
            # the head's continuation lines, more indented, up to the body's `{` or a constraint at the head's indent
            j = i + 1
            while j < len(lines) and lines[j].strip() and lines[j].strip() != '{' and \
                    not lines[j].strip().startswith('if (') and \
                    len(lines[j]) - len(lines[j].lstrip()) > indent and j - i < 6:
                j += 1
            if j < len(lines) and (lines[j].strip() == '{' or lines[j].strip().startswith('if (')):
                head = ' '.join(x.strip() for x in lines[i:j])
                template = bool(TEMPLATE_HEAD.search(head)) or lines[j].strip().startswith('if (') or \
                    any(t for _, t in stack)
                stack.append((indent, template))
                for k in range(i, j):
                    out.append((lines[k], template))
                i = j
                continue
        out.append((line, any(t for _, t in stack)))
        i += 1
    return out

def lazy_templates(texts):
    """The function templates whose bodies name a module through imported!: {name: {module}}."""
    out = collections.defaultdict(set)
    for text in texts.values():
        name = None
        for line, template in code_regions(text):
            m = FUNCTION_HEAD.match(line)
            if m and template:
                head = re.search(r'([A-Za-z_]\w*)\s*\(', line[m.end(1):])
                name = head.group(1) if head else name
            if template and name:
                out[name].update(LAZY_IMPORT.findall(line))
    return {k: v for k, v in out.items() if v}


def module_edges(text, lazy):
    """A module's import edges as a DUB build of its package needs them: its import declarations, every
    imported!"module" outside a template, and the modules a lazily importing template names when non-template code
    calls it (C13b: AssertionError(float) instantiated javaFloatingString in java-throwables' own module)."""
    edges = set(text_imports(text))
    edges -= set(LAZY_IMPORT.findall(text))
    for line, template in code_regions(text):
        if template:
            continue
        edges.update(LAZY_IMPORT.findall(line))
        for name in CALL.findall(line):
            edges.update(lazy.get(name, ()))
    return edges


def closure(out, starts):
    """The modules the starting modules reach, by module_edges, and those outside the tree."""
    texts = {}
    for dirpath, _dirs, files in os.walk(os.path.join(out, 'packages')):
        for f in files:
            if f.endswith('.d'):
                text = open(os.path.join(dirpath, f), encoding='utf-8').read()
                mm = re.search(r'^module\s+([\w.]+);', text, re.M)
                if mm:
                    texts[mm.group(1)] = text
    lazy = lazy_templates(texts)
    seen, queue = set(starts), list(starts)
    while queue:
        m = queue.pop()
        for e in module_edges(texts.get(m, ''), lazy):
            if e not in seen:
                seen.add(e)
                if e in texts:
                    queue.append(e)
    return seen, sorted(m for m in seen if m not in texts)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('command', choices=['emit', 'build', 'all', 'sizes', 'surprises', 'oracle', 'closure'])
    ap.add_argument('modules', nargs='*', help='closure: the starting D modules')
    ap.add_argument('--validate', choices=['on', 'off'], default='on',
                    help="emit with G9's refusing rules (on) or without them (off: the surprises metric's other tree)")
    ap.add_argument('--unvalidated', help='surprises: a built tree emitted with --validate off, classified')
    ap.add_argument('--out', default=DEFAULT_OUT)
    ap.add_argument('--jtree', default=DEFAULT_JTREE)
    ap.add_argument('--compilers', default='dmd,ldc2')
    ap.add_argument('--jobs', type=int, default=0)
    ap.add_argument('--no-cache', action='store_true')
    ap.add_argument('--no-build-init', action='store_true', help='skip build-time initialization (buildinit)')
    ap.add_argument('--o4', default='corpus',
                    help="O4 on the lowered tree (default 'corpus': CorpusInstances; a G2 analysis report, analysis.json, "
                    "whose unreachable methods give O4's instantiation sets; 'off' to compare without it)")
    ap.add_argument('--analysis', help="G2's analysis.json (flint-porter analysis --report): its module edges' "
                    'component structure goes in the census')
    ap.add_argument('--keep-scratch', action='store_true', help="keep the oracle's scratch (the Temurin "
                    "recordings and each module's runner, for triage)")
    ap.add_argument('--split', action='store_true', help='one job per module instead of per strongly connected '
                    'component (D checks a module of a cycle alone)')
    args = ap.parse_intermixed_args()
    if args.command in ('emit', 'all'):
        emit(args)
    if args.command in ('build', 'all'):
        build(args)
    if args.command == 'sizes':
        sizes(args)
    if args.command == 'surprises':
        sys.exit(surprises(args))
    if args.command == 'oracle':
        oracle(args)
    if args.command == 'closure':
        seen, outside = closure(args.out, args.modules)
        print(f'{len(seen)} modules; outside the tree: {", ".join(outside) or "none"}')


if __name__ == '__main__':
    main()
