#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 The Flint authors
"""Runs the flint.jtree javac plugin (tools/porter/javac-plugin) over the Java sources the porter reads.

    python3 tools/porter/jtree_corpus.py --out .flint/jtree [--project openjdk] [--threads 8] [--summary FILE]
    python3 tools/porter/jtree_corpus.py --cached ~/.flint/cache/compile-lib --full   (the whole-library corpus)

The corpus is every type an --emit package selector offers (`flint-porter --list-sources`). OpenJDK sources are
compiled one package per javac task, as part of their module (`--patch-module <module>=<dir>`), so every symbol
resolves against the pinned Temurin 21.0.13: the package's files are hard-linked into a scratch directory that holds
nothing else, and everything outside the package comes from the JDK's own module image. Spring and the other
upstreams are compiled per project with the cached sources of every pinned upstream on the source path; their
missing dependencies (jars the API cache doesn't hold) are reported from javac's errors.

The jtree files go to OUT/<source path relative to the cache>.jtree.json; the summary (schema flint.jtree-run/1)
gives the units attributed with and without errors per job.
"""

import argparse
import collections
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
JDK = os.path.expanduser('~/.flint/cache/api/temurin-jdk-21.0.13+9')
CACHE = os.path.expanduser('~/.flint/cache/api')
HELPER = os.path.join(ROOT, '.flint', 'port-spring', 'flint-port-spring')
# The Linux build's source roots of a JDK module, in javac's order.
PLATFORM_ROOTS = ('share', 'unix', 'linux')
JDK_SOURCE = re.compile(r'^(?P<release>openjdk-[^/]+)/src/(?P<module>[^/]+)/(?P<platform>[^/]+)/classes/'
                        r'(?P<path>.+)/[^/]+\.java$')


def porter(args):
    path = os.path.join(ROOT, '.flint', 'bin', 'flint-porter')
    if args.porter:
        path = args.porter
    return path


def list_sources(args):
    if args.sources:
        with open(args.sources, encoding='utf-8') as f:
            text = f.read()
    else:
        text = subprocess.run([porter(args), '--helper', args.helper, '--cache', args.cache, '--list-sources'],
                              check=True, capture_output=True, text=True, env=dict(os.environ, FLINT_ROOT=ROOT)).stdout
    rows = []
    for line in text.splitlines():
        project, tag, package, type_id, path = line.split('\t')
        rows.append((project, tag, package, type_id, path))
    return rows


# The JDK's build-generated sources the corpus adds to their package (ADR-038 M7: Character's lookup tables, which the
# OpenJDK tree holds only as .template files), taken from the pinned Temurin's src.zip and recorded under a gensrc
# platform root.
GENERATED_SOURCES = {
    ('java.base', 'java/lang'): ('CharacterData00.java', 'CharacterData01.java', 'CharacterData02.java',
                                 'CharacterData03.java', 'CharacterData0E.java', 'CharacterDataLatin1.java'),
    # M7 for java.nio (cutover 5): the X-Buffer template's public typed buffers and their heap implementations, and
    # genExceptions' exceptions. The direct and byte-view buffers (Direct*, ByteBufferAs*) stay out: they are
    # Unsafe/ScopedMemoryAccess memory, an engine's
    ('java.base', 'java/nio'): (
        'BufferOverflowException.java', 'BufferUnderflowException.java', 'ByteBuffer.java', 'CharBuffer.java',
        'DoubleBuffer.java', 'FloatBuffer.java', 'HeapByteBuffer.java', 'HeapByteBufferR.java', 'HeapCharBuffer.java',
        'HeapCharBufferR.java', 'HeapDoubleBuffer.java', 'HeapDoubleBufferR.java', 'HeapFloatBuffer.java',
        'HeapFloatBufferR.java', 'HeapIntBuffer.java', 'HeapIntBufferR.java', 'HeapLongBuffer.java',
        'HeapLongBufferR.java', 'HeapShortBuffer.java', 'HeapShortBufferR.java', 'IntBuffer.java',
        'InvalidMarkException.java', 'LongBuffer.java', 'ReadOnlyBufferException.java', 'ShortBuffer.java'),
    ('java.base', 'java/nio/channels'): (
        'AcceptPendingException.java', 'AlreadyBoundException.java', 'AlreadyConnectedException.java',
        'AsynchronousCloseException.java', 'CancelledKeyException.java', 'ClosedByInterruptException.java',
        'ClosedChannelException.java', 'ClosedSelectorException.java', 'ConnectionPendingException.java',
        'FileLockInterruptionException.java', 'IllegalBlockingModeException.java',
        'IllegalChannelGroupException.java', 'IllegalSelectorException.java', 'InterruptedByTimeoutException.java',
        'NoConnectionPendingException.java', 'NonReadableChannelException.java', 'NonWritableChannelException.java',
        'NotYetBoundException.java', 'NotYetConnectedException.java', 'OverlappingFileLockException.java',
        'ReadPendingException.java', 'ShutdownChannelGroupException.java', 'UnresolvedAddressException.java',
        'UnsupportedAddressTypeException.java', 'WritePendingException.java'),
    ('java.base', 'java/nio/charset'): (
        'CharacterCodingException.java', 'CharsetDecoder.java', 'CharsetEncoder.java',
        'IllegalCharsetNameException.java', 'UnsupportedCharsetException.java'),
}


def generated_sources(release, module, pkg_path, jdk=JDK):
    """The listed generated sources of a package, extracted once from the JDK's src.zip into
    .flint/jdk-gensrc/<release>/<module>/<package>: [(file, recorded path)]."""
    names = GENERATED_SOURCES.get((module, pkg_path), ())
    if not names:
        return []
    import zipfile
    out_dir = os.path.join(ROOT, '.flint', 'jdk-gensrc', release, module, pkg_path)
    files = []
    with zipfile.ZipFile(os.path.join(jdk, 'lib', 'src.zip')) as z:
        for name in names:
            dest = os.path.join(out_dir, name)
            data = z.read(f'{module}/{pkg_path}/{name}')
            if not os.path.exists(dest) or open(dest, 'rb').read() != data:
                os.makedirs(out_dir, exist_ok=True)
                with open(dest, 'wb') as f:
                    f.write(data)
            files.append((dest, f'{release}/src/{module}/gensrc/classes/{pkg_path}/{name}'))
    return files


def jdk_packages(rows, cache):
    """The (module, package) groups of the listed OpenJDK sources, each with every source file of the package and its
    listed generated sources (GENERATED_SOURCES): (release, module, package path) -> [(file, recorded path)]."""
    packages = collections.OrderedDict()
    for project, _tag, _package, _type, path in rows:
        if project != 'openjdk':
            continue
        rel = os.path.relpath(path, cache)
        m = JDK_SOURCE.match(rel)
        if not m:
            continue
        packages.setdefault((m['release'], m['module'], m['path']), None)
    out = collections.OrderedDict()
    for (release, module, pkg_path) in sorted(packages):
        files = []
        for platform in PLATFORM_ROOTS:
            d = os.path.join(cache, release, 'src', module, platform, 'classes', pkg_path)
            if not os.path.isdir(d):
                continue
            for name in sorted(os.listdir(d)):
                if name.endswith('.java') and name not in ('package-info.java', 'module-info.java'):
                    files.append((os.path.join(d, name), f'{release}/src/{module}/{platform}/classes/{pkg_path}/{name}'))
        files += generated_sources(release, module, pkg_path)
        out[(release, module, pkg_path)] = files
    return out


def jdk_jobs(rows, cache, scratch):
    """One job per (module, package): the package's every source file, patched into its module."""
    jobs = []
    for (_release, module, pkg_path), files in jdk_packages(rows, cache).items():
        name = module + '/' + pkg_path.replace('/', '.')
        patch = os.path.join(scratch, 'patch', module, pkg_path.replace('/', '.'))
        target = os.path.join(patch, pkg_path)
        os.makedirs(target, exist_ok=True)
        lines = [f'job {name}', 'opt --patch-module', f'opt {module}={patch}']
        for src, recorded in files:
            link = os.path.join(target, os.path.basename(src))
            if not os.path.exists(link):
                try:
                    os.link(src, link)
                except OSError:
                    shutil.copyfile(src, link)
            lines.append(f'file {link} => {recorded}')
        jobs.append('\n'.join(lines))
    return jobs


PACKAGE_DECL = re.compile(r'^\s*package\s+([\w.]+)\s*;', re.M)


def upstream_source_roots(cache):
    """The main source roots of every cached upstream other than the JDK: each directory of Java sources, less its
    package's path (a Gradle or Maven src/main/java, or a source jar unpacked at the top)."""
    roots = []
    seen = set()
    for entry in sorted(os.listdir(cache)):
        top = os.path.join(cache, entry)
        if not os.path.isdir(top) or entry.startswith(('openjdk', 'temurin', 'druntime', 'harmony', 'aot',
                                                       'platform', 'projects')) or entry.endswith('-tests'):
            continue
        for dirpath, dirnames, files in os.walk(top):
            dirnames.sort()
            rel = os.path.relpath(dirpath, top)
            if any(part in ('test', 'testFixtures', 'jmh', 'integrationTest', 'docs', 'samples', 'sample')
                   for part in rel.split(os.sep)):
                dirnames[:] = []
                continue
            java = sorted(f for f in files if f.endswith('.java') and f not in ('module-info.java',))
            if not java:
                continue
            with open(os.path.join(dirpath, java[0]), encoding='utf-8', errors='replace') as f:
                m = PACKAGE_DECL.search(f.read(20000))
            if not m:
                continue  # the default package: examples and snippets
            pkg_path = m.group(1).replace('.', os.sep)
            if not dirpath.endswith(os.sep + pkg_path):
                continue
            root = dirpath[:len(dirpath) - len(pkg_path)].rstrip(os.sep)
            if root not in seen:
                seen.add(root)
                roots.append(root)
    return roots


def merged_sources(cache, scratch, listed):
    """Every upstream's main sources hard-linked into one tree, without module-info.java: a sample module's
    module-info on the source path would put the whole compilation in module mode. A listed file wins over another
    root's copy of its class, then the first root that declares one. Returns the tree and each linked file's
    source."""
    merged = os.path.join(scratch, 'sources')
    roots = upstream_source_roots(cache)
    origin = {}

    def link(src, root):
        dst = os.path.join(merged, os.path.relpath(src, root))
        if dst in origin:
            return
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        try:
            os.link(src, dst)
        except OSError:
            shutil.copyfile(src, dst)
        origin[dst] = src

    for src in sorted(listed):
        root = max((r for r in roots if src.startswith(r + os.sep)), key=len, default=None)
        if root:
            link(src, root)
    for root in roots:
        for dirpath, dirnames, files in os.walk(root):
            dirnames.sort()
            for name in sorted(files):
                if name.endswith('.java') and name not in ('module-info.java', 'package-info.java'):
                    link(os.path.join(dirpath, name), root)
    return merged, {src: dst for dst, src in origin.items()}


def upstream_jobs(rows, cache, projects, scratch):
    """One job per upstream project and source directory (a Java package): its listed files, with every upstream's
    sources on the source path. javac abandons the rest of a task when its error recovery crashes (an AssertionError
    in Attr after missing dependencies, which the API reports as a plain failure), so the tasks are small."""
    by_project = collections.OrderedDict()
    for project, tag, _package, _type, path in rows:
        if project == 'openjdk' or (projects and project not in projects):
            continue
        by_project.setdefault(f'{project}-{tag}/{os.path.relpath(os.path.dirname(path), cache)}', set()).add(path)
    merged, linked = merged_sources(cache, scratch, set().union(*by_project.values()) if by_project else set())
    jobs = []
    for name, paths in sorted(by_project.items()):
        lines = [f'job {name}', 'opt -sourcepath', f'opt {merged}', 'opt --release', 'opt 21', 'opt -parameters']
        for path in sorted(paths):
            # a file another root shadows in the merged tree is compiled from its own path
            lines.append(f'file {linked.get(path, path)} => {os.path.relpath(path, cache)}')
        jobs.append('\n'.join(lines))
    return jobs


MISSING_PACKAGE = re.compile(r'package (\S+) does not exist')


def coverage(jobs_file, out):
    """Per job, the listed units attributed clean, with errors and not written, and the packages javac couldn't
    find (a dependency the API cache doesn't hold)."""
    jobs = collections.OrderedDict()
    name = None
    with open(jobs_file, encoding='utf-8') as f:
        for line in f:
            line = line.strip()
            if line.startswith('job '):
                name = line[4:]
                jobs[name] = []
            elif line.startswith('file '):
                rest = line[5:]
                jobs[name].append(rest.split(' => ', 1)[1] if ' => ' in rest else rest)
    report = {'jobs': {}, 'missingPackages': {}}
    total = collections.Counter()
    missing = collections.Counter()
    for job, units in jobs.items():
        c = collections.Counter(units=len(units))
        for rel in units:
            path = os.path.join(out, rel + '.jtree.json')
            if not os.path.exists(path):
                c['missing'] += 1
                continue
            with open(path, encoding='utf-8') as f:
                unit = json.load(f)
            if unit['errors'] == 0 and unit['errorTypes'] == 0 and not unit.get('incomplete'):
                c['clean'] += 1
            else:
                c['errors'] += 1
            for d in unit.get('diagnostics', []):
                m = MISSING_PACKAGE.search(d['message'])
                if m:
                    missing[m.group(1)] += 1
        for k in ('clean', 'errors', 'missing'):
            c[k] += 0
        report['jobs'][job] = dict(c)
        total.update(c)
    projects = collections.OrderedDict()
    for job, c in report['jobs'].items():
        projects.setdefault(job.split('/', 1)[0], collections.Counter()).update(c)
    report['projects'] = {k: dict(v) for k, v in projects.items()}
    report['total'] = dict(total)
    report['missingPackages'] = dict(missing.most_common(60))
    return report


def build_plugin(jdk):
    out = os.path.join(ROOT, '.flint', 'jtree-plugin')
    subprocess.run(['sh', os.path.join(ROOT, 'tools', 'porter', 'javac-plugin', 'build.sh'), jdk, out], check=True,
                   stdout=subprocess.DEVNULL)
    return os.path.join(out, 'jtree.jar')


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for block in iter(lambda: f.read(1 << 20), b''):
            h.update(block)
    return h.hexdigest()


def jdk_digest(rows, cache, jdk):
    """The cache key of an OpenJDK corpus run: every compiled source, the plugin's sources and the pinned JDK."""
    h = hashlib.sha256(b'flint.jtree/1 openjdk corpus\n')
    for files in jdk_packages(rows, cache).values():
        for src, recorded in files:
            h.update(f'{recorded} {sha256_file(src)}\n'.encode())
    plugin = os.path.join(ROOT, 'tools', 'porter', 'javac-plugin')
    for dirpath, dirnames, names in os.walk(plugin):
        dirnames[:] = sorted(d for d in dirnames if d != 'testdata')
        for name in sorted(names):
            path = os.path.join(dirpath, name)
            h.update(f'{os.path.relpath(path, plugin)} {sha256_file(path)}\n'.encode())
    h.update(f"jtree_corpus.py {sha256_file(os.path.abspath(__file__))}\n".encode())
    for name in ('release', os.path.join('lib', 'modules')):
        h.update(f'{name} {sha256_file(os.path.join(jdk, name))}\n'.encode())
    return h.hexdigest()


# The whole-library compile's extra packages (compile-library-packages.tsv): with the gate's corpus, the set
# tools/compile_library.py compiles.
FULL_PACKAGES = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'compile-library-packages.tsv')


def full_rows(cache):
    """compile-library-packages.tsv's rows, their paths made absolute in the cache."""
    rows = []
    with open(FULL_PACKAGES, encoding='utf-8') as f:
        for line in f:
            if line.strip() and not line.startswith('#'):
                project, tag, package, typ, rel = line.rstrip('\n').split('\t')
                rows.append((project, tag, package, typ, os.path.join(cache, rel)))
    return rows


def cached_jdk(cache_root, cache=CACHE, jdk=JDK, sources=None, porter_path=None, helper=HELPER, threads=8,
               full=False):
    """The OpenJDK corpus's jtree directory under cache_root/<digest>, built once per digest (the porter gate's
    input): the same sources, plugin and JDK always give the same directory and the same bytes. Other digests'
    directories are removed. Returns the directory, or raises RuntimeError."""
    cache = os.path.realpath(cache)
    args = argparse.Namespace(cache=cache, sources=sources, porter=porter_path, helper=helper)
    rows = list_sources(args) + (full_rows(cache) if full else [])
    digest = jdk_digest(rows, cache, jdk)
    out = os.path.join(cache_root, digest)
    if os.path.exists(os.path.join(out, '.complete')):
        return out
    shutil.rmtree(out, ignore_errors=True)
    status = run(rows, cache, jdk, {'openjdk'}, out, threads, None, quiet=True)
    if status != 0:
        raise RuntimeError(f'the javac plugin failed on the OpenJDK corpus (status {status})')
    with open(os.path.join(out, '.complete'), 'w', encoding='utf-8') as f:
        f.write(digest + '\n')
    for other in os.listdir(cache_root):
        if other != digest and len(other) == 64:
            shutil.rmtree(os.path.join(cache_root, other), ignore_errors=True)
    return out


def run(rows, cache, jdk, projects, out, threads, summary, quiet=False):
    jar = build_plugin(jdk)
    os.makedirs(out, exist_ok=True)
    # hard links need the scratch directory on the cache's file system; the output's parent usually is
    scratch = tempfile.mkdtemp(prefix='flint-jtree-', dir=os.path.dirname(os.path.abspath(out)))
    try:
        jobs = []
        if not projects or 'openjdk' in projects:
            jobs += jdk_jobs(rows, cache, scratch)
        if not projects or projects - {'openjdk'}:
            jobs += upstream_jobs(rows, cache, projects - {'openjdk'}, scratch)
        jobs_file = os.path.join(scratch, 'jobs.txt')
        with open(jobs_file, 'w', encoding='utf-8') as f:
            f.write('\n\n'.join(jobs) + '\n')
        summary = summary or os.path.join(scratch, 'summary.json')
        cmd = [os.path.join(jdk, 'bin', 'java'), '-Xss16m', '-Xmx16g', '-cp', jar, 'flint.jtree.Main',
               '--out', out, '--root', cache, '--threads', str(threads), '--summary', summary, jobs_file]
        status = subprocess.run(cmd, stdout=subprocess.DEVNULL if quiet else None).returncode
        if status == 0:
            report = coverage(jobs_file, out)
            with open(summary, encoding='utf-8') as f:
                s = json.load(f)
            s['coverage'] = report
            with open(summary, 'w', encoding='utf-8') as f:
                json.dump(s, f, indent=1, sort_keys=True)
                f.write('\n')
            if not quiet:
                for job, c in report['projects'].items():
                    print(f"{job}: {c['clean']} clean, {c['errors']} with errors, {c['missing']} not written "
                          f"of {c['units']}")
                t = report['total']
                print(f"total: {t['clean']} clean, {t['errors']} with errors, {t['missing']} not written "
                      f"of {t['units']}")
        return status
    finally:
        shutil.rmtree(scratch, ignore_errors=True)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--out', help='the jtree directory')
    ap.add_argument('--cache', default=CACHE)
    ap.add_argument('--jdk', default=JDK)
    ap.add_argument('--helper', default=HELPER)
    ap.add_argument('--porter', help='flint-porter binary (default .flint/bin/flint-porter)')
    ap.add_argument('--sources', help='a --list-sources output to use instead of running the porter')
    ap.add_argument('--project', action='append', help='only these projects (openjdk, spring-framework, ...)')
    ap.add_argument('--threads', type=int, default=8)
    ap.add_argument('--summary', help='write the run summary (flint.jtree-run/1) here')
    ap.add_argument('--cached', metavar='ROOT', help='OpenJDK only: reuse or build ROOT/<digest> of the sources, '
                    'plugin and JDK, and print that directory (the porter gate does this)')
    ap.add_argument('--full', action='store_true', help="the whole-library compile's corpus: the listed sources "
                    'plus compile-library-packages.tsv (tools/compile_library.py --jtree)')
    args = ap.parse_args(argv)
    if args.cached:
        print(cached_jdk(args.cached, args.cache, args.jdk, args.sources, args.porter, args.helper, args.threads,
                         args.full))
        return 0
    if not args.out:
        ap.error('--out is required without --cached')
    cache = os.path.realpath(args.cache)
    args.cache = cache
    rows = list_sources(args) + (full_rows(cache) if args.full else [])
    return run(rows, cache, args.jdk, set(args.project or []), args.out, args.threads, args.summary)


if __name__ == '__main__':
    sys.exit(main())
