// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"compress/gzip"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"sort"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// The gate's result cache: a compile probe (describe, locate) or a package's unit-test run is reused only when every
// input it can read has the same content as when it was recorded. The key is a SHA-256 over
//
//   - the tool's identity: the compiler (or dub) binary's content, its `-v` header, its configuration and every
//     directory the configuration names (druntime, Phobos, the runtime libraries); for a test also dub's
//     settings, the C compiler and linker binaries, the loader cache and the C runtime libraries;
//   - the command line, the environment variables a compiler, dub or a test reads, and the working directory;
//   - the content of every directory the run reads: each -I root as a whole tree (every file's path, mode and
//     content, so a module that would shadow another changes the key too), the probe directory, and for a test
//     the whole tree it runs in (every tracked file of the checkout, the spliced files, .native).
//
// Paths under the run's scratch directory change from run to run; they are replaced by placeholders in the
// command line and the recorded output, and put back on a hit, so a hit gives the bytes the tool would print. A
// result whose output still names the scratch directory after that is not recorded. A probe is recorded whatever
// its exit status, a test only when it passed (a failure always runs again, as `go test` caches only passes); a
// run killed by a signal is never recorded. Entries are gzip-compressed JSON under .flint/cache/porter-gate,
// pruned after each run to the newest MaxBytes and to the last two weeks.

// cacheSchema changes whenever the key or the entry format does.
const cacheSchema = "flint.porter-gate-cache/1"

// ResultCache is one gate run's view of the persistent cache.
type ResultCache struct {
	Dir      string // the cache root; "" disables the persistent store (the in-run memo stays)
	Volatile string // the run's scratch directory: paths under it are relocated, never memoized
	MaxBytes int64
	MaxAge   time.Duration

	digests sync.Map // stable absolute path -> *onceDigest (file or tree)
	idMu    sync.Mutex
	ids     map[string]*onceDigest // tool identities by name

	trackedOnce sync.Once
	tracked     []trackedFile
	trackedErr  error

	hashSem chan struct{}
	// probeSem bounds the compiler probes that run at once (the bisections run their halves concurrently).
	probeSem chan struct{}

	Hits, Misses, Stores atomic.Int64
	TestHits, TestRuns   atomic.Int64
}

type onceDigest struct {
	once sync.Once
	sum  string
	err  error
}

type trackedFile struct {
	rel, mode, sum string
}

// NewResultCache makes the cache for one run; dir "" keeps only the in-run sharing.
func NewResultCache(dir, volatile string) *ResultCache {
	return &ResultCache{Dir: dir, Volatile: volatile, MaxBytes: 512 << 20, MaxAge: 14 * 24 * time.Hour,
		ids: map[string]*onceDigest{}, hashSem: make(chan struct{}, runtime.NumCPU()),
		probeSem: make(chan struct{}, 4*runtime.NumCPU())}
}

// keyOf hashes length-prefixed parts, so no two part lists share a key.
func keyOf(parts ...string) string {
	h := sha256.New()
	for _, p := range parts {
		fmt.Fprintf(h, "%d:", len(p))
		io.WriteString(h, p)
	}
	return hex.EncodeToString(h.Sum(nil))
}

func (c *ResultCache) volatile(path string) bool {
	return c.Volatile != "" && isRelativeTo(path, c.Volatile)
}

// fileDigest is the SHA-256 of a file's content; memoized for files outside the scratch directory.
func (c *ResultCache) fileDigest(path string) (string, error) {
	compute := func() (string, error) {
		c.hashSem <- struct{}{}
		defer func() { <-c.hashSem }()
		f, err := os.Open(path)
		if err != nil {
			return "", err
		}
		defer f.Close()
		h := sha256.New()
		if _, err := io.Copy(h, f); err != nil {
			return "", err
		}
		return hex.EncodeToString(h.Sum(nil)), nil
	}
	if c.volatile(path) {
		return compute()
	}
	v, _ := c.digests.LoadOrStore("f\x00"+path, &onceDigest{})
	o := v.(*onceDigest)
	o.once.Do(func() { o.sum, o.err = compute() })
	return o.sum, o.err
}

// TreeDigest is the digest of a directory as a compiler sees it: every entry's relative path and kind, each
// regular file's permission bits and content, and each symlink's target and what it resolves to. A missing
// directory has a digest of its own. Trees outside the scratch directory are hashed once per run.
func (c *ResultCache) TreeDigest(dir string) (string, error) {
	if c.volatile(dir) {
		return c.treeDigest(dir, 0)
	}
	v, _ := c.digests.LoadOrStore("t\x00"+dir, &onceDigest{})
	o := v.(*onceDigest)
	o.once.Do(func() { o.sum, o.err = c.treeDigest(dir, 0) })
	return o.sum, o.err
}

func (c *ResultCache) treeDigest(dir string, depth int) (string, error) {
	if depth > 8 {
		return "", fmt.Errorf("%s: symlinks nest too deeply", dir)
	}
	st, err := os.Stat(dir)
	if errors.Is(err, fs.ErrNotExist) {
		return keyOf("missing"), nil
	}
	if err != nil {
		return "", err
	}
	if !st.IsDir() {
		sum, err := c.fileDigest(dir)
		return keyOf("file", st.Mode().Perm().String(), sum), err
	}
	type entry struct {
		rel, line string
		file      string // a regular file to hash
		link      string // a symlink to resolve
	}
	var entries []*entry
	err = filepath.WalkDir(dir, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, _ := filepath.Rel(dir, path)
		switch t := d.Type(); {
		case d.IsDir():
			entries = append(entries, &entry{rel: rel, line: "D"})
		case t&fs.ModeSymlink != 0:
			entries = append(entries, &entry{rel: rel, link: path})
		case t.IsRegular():
			info, err := d.Info()
			if err != nil {
				return err
			}
			entries = append(entries, &entry{rel: rel, line: "F " + info.Mode().Perm().String(), file: path})
		default:
			entries = append(entries, &entry{rel: rel, line: "O " + t.String()})
		}
		return nil
	})
	if err != nil {
		return "", err
	}
	errs := make([]error, len(entries))
	var wg sync.WaitGroup
	for i, e := range entries {
		if e.file == "" && e.link == "" {
			continue
		}
		wg.Add(1)
		go func(i int, e *entry) {
			defer wg.Done()
			if e.file != "" {
				sum, err := c.fileDigest(e.file)
				e.line, errs[i] = e.line+" "+sum, err
				return
			}
			target, err := os.Readlink(e.link)
			if err != nil {
				errs[i] = err
				return
			}
			resolved, err := filepath.EvalSymlinks(e.link)
			if errors.Is(err, fs.ErrNotExist) {
				e.line = "L " + target + " dangling"
				return
			}
			if err != nil {
				errs[i] = err
				return
			}
			sum, err := c.treeDigest(resolved, depth+1)
			e.line, errs[i] = "L "+target+" "+sum, err
		}(i, e)
	}
	wg.Wait()
	if err := errors.Join(errs...); err != nil {
		return "", err
	}
	h := sha256.New()
	for _, e := range entries {
		fmt.Fprintf(h, "%s\x00%s\n", e.rel, e.line)
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

// envKeyRe names the environment variables a compiler, dub, the C toolchain or a D test program reads.
var envKeyRe = regexp.MustCompile(`^(PATH|HOME|USER|LOGNAME|LANG|LANGUAGE|TZ|TMPDIR|CC|CXX|CFLAGS|CXXFLAGS|LDFLAGS|` +
	`CPATH|LIBRARY_PATH|C_INCLUDE_PATH|CPLUS_INCLUDE_PATH|DFLAGS|LC_.*|DMD.*|LDC.*|DUB.*|FLINT_.*|LD_.*|` +
	`PKG_CONFIG.*|DRT_.*|[AULMT]SAN_.*|OPENSSL.*|SSL_.*)$`)

// envKey is the part of an environment that can change a compile or a test, sorted.
func envKey(env []string) string {
	var kept []string
	for _, kv := range env {
		k, _, _ := strings.Cut(kv, "=")
		if envKeyRe.MatchString(k) {
			kept = append(kept, kv)
		}
	}
	sort.Strings(kept)
	return strings.Join(kept, "\x00")
}

var (
	configLineRe = regexp.MustCompile(`(?m)^config\s+(.*?)(?:\s+\([^()]*\))?\s*$`)
	dmdPathRe    = regexp.MustCompile(`%@P%([^"\s]*)`)
	ldcPathRe    = regexp.MustCompile(`%%ldcbinarypath%%([^"\s,]*)`)
)

// identity is a tool's digest, computed once per run.
func (c *ResultCache) identity(name string, compute func() (string, error)) (string, error) {
	c.idMu.Lock()
	o := c.ids[name]
	if o == nil {
		o = &onceDigest{}
		c.ids[name] = o
	}
	c.idMu.Unlock()
	o.once.Do(func() { o.sum, o.err = compute() })
	return o.sum, o.err
}

// binaryDigest is a program's resolved path and content digest as PATH finds it; a program that isn't there
// has a digest of its own.
func (c *ResultCache) binaryDigest(name string) (string, string, error) {
	path, err := exec.LookPath(name)
	if err != nil {
		return "", keyOf("absent", name), nil
	}
	real, err := filepath.EvalSymlinks(path)
	if err != nil {
		return "", "", err
	}
	sum, err := c.fileDigest(real)
	return real, keyOf(name, real, sum), err
}

// CompilerIdentity is a D compiler's digest: its binary, its `-v` header (version, configuration, predefined
// versions), its configuration file or directory, and every directory the configuration names.
func (c *ResultCache) CompilerIdentity(name string) (string, error) {
	return c.identity("compiler "+name, func() (string, error) {
		real, bin, err := c.binaryDigest(name)
		if err != nil || real == "" {
			return "", fmt.Errorf("%s is not on PATH", name)
		}
		if c.Volatile != "" {
			if err := os.MkdirAll(c.Volatile, 0o755); err != nil {
				return "", err
			}
		}
		dir, err := os.MkdirTemp(c.Volatile, "identity-")
		if err != nil {
			return "", err
		}
		defer os.RemoveAll(dir)
		if err := os.WriteFile(filepath.Join(dir, "porter_identity.d"), []byte("module porter_identity;\n"), 0o644); err != nil {
			return "", err
		}
		cmd := exec.Command(name, "-v", "-o-", "porter_identity.d")
		cmd.Dir, cmd.Env = dir, CompilerEnv()
		out, err := cmd.CombinedOutput()
		if err != nil {
			return "", fmt.Errorf("%s -v: %v", name, err)
		}
		var header []string
		for _, line := range strings.Split(string(out), "\n") {
			if strings.HasPrefix(line, "parse ") {
				break
			}
			header = append(header, line)
		}
		m := configLineRe.FindStringSubmatch(strings.Join(header, "\n"))
		if m == nil {
			return "", fmt.Errorf("%s -v names no configuration", name)
		}
		config := m[1]
		parts := []string{"compiler", bin, strings.Join(header, "\n")}
		configSum, err := c.TreeDigest(config)
		if err != nil {
			return "", err
		}
		parts = append(parts, config, configSum)
		var text strings.Builder
		if st, err := os.Stat(config); err == nil && st.IsDir() {
			files, _ := filepath.Glob(filepath.Join(config, "*"))
			sort.Strings(files)
			for _, f := range files {
				b, _ := os.ReadFile(f)
				text.Write(b)
			}
		} else {
			b, _ := os.ReadFile(config)
			text.Write(b)
		}
		named := map[string]bool{}
		for _, m := range dmdPathRe.FindAllStringSubmatch(text.String(), -1) {
			named[filepath.Clean(filepath.Dir(config)+m[1])] = true
		}
		for _, m := range ldcPathRe.FindAllStringSubmatch(text.String(), -1) {
			named[filepath.Clean(filepath.Dir(real)+m[1])] = true
		}
		if len(named) == 0 {
			return "", fmt.Errorf("%s: the configuration %s names no directory", name, config)
		}
		for _, d := range sortedKeys(named) {
			sum, err := c.TreeDigest(d)
			if err != nil {
				return "", err
			}
			parts = append(parts, d, sum)
		}
		return keyOf(parts...), nil
	})
}

// TestToolIdentity is what a `dub test` run uses besides a compiler: dub (binary, version, settings files) and the
// C compiler and linker it links with.
func (c *ResultCache) TestToolIdentity() (string, error) {
	return c.identity("test tools", func() (string, error) {
		real, dub, err := c.binaryDigest("dub")
		if err != nil || real == "" {
			return "", fmt.Errorf("dub is not on PATH")
		}
		version, err := exec.Command("dub", "--version").Output()
		if err != nil {
			return "", fmt.Errorf("dub --version: %v", err)
		}
		parts := []string{"test tools", dub, string(version)}
		for _, settings := range []string{filepath.Join(filepath.Dir(real), "..", "etc", "dub", "settings.json"),
			"/etc/dub/settings.json", filepath.Join(os.Getenv("HOME"), ".dub", "settings.json")} {
			sum, err := c.TreeDigest(filepath.Clean(settings))
			if err != nil {
				return "", err
			}
			parts = append(parts, settings, sum)
		}
		for _, tool := range []string{"cc", "gcc", "ld", "ld.bfd", "ld.gold", "ld.lld"} {
			_, sum, err := c.binaryDigest(tool)
			if err != nil {
				return "", err
			}
			parts = append(parts, sum)
		}
		// The system libraries a test program links and loads: the loader's cache, and each C runtime library as
		// the C compiler resolves it.
		sum, err := c.TreeDigest("/etc/ld.so.cache")
		if err != nil {
			return "", err
		}
		parts = append(parts, sum)
		for _, lib := range systemLibraries {
			path := "absent"
			if out, err := exec.Command("cc", "-print-file-name="+lib).Output(); err == nil {
				path = strings.TrimSpace(string(out))
			}
			sum := keyOf("absent")
			if filepath.IsAbs(path) {
				if real, err := filepath.EvalSymlinks(path); err == nil {
					if sum, err = c.TreeDigest(real); err != nil {
						return "", err
					}
				}
			}
			parts = append(parts, lib, path, sum)
		}
		return keyOf(parts...), nil
	})
}

// systemLibraries are the shared libraries D test programs link from the system.
var systemLibraries = []string{"libc.so.6", "libm.so.6", "libpthread.so.0", "libdl.so.2", "librt.so.1",
	"libgcc_s.so.1", "libstdc++.so.6", "libz.so.1", "libssl.so.3", "libcrypto.so.3", "ld-linux-x86-64.so.2"}

// Run is one recorded command: exit status and output.
type Run struct {
	Stdout, Stderr []byte
	Code           int  // the exit status; -1 when a signal ended it
	Failed         bool // it did not exit 0
}

type storedRun struct {
	Code   int    `json:"code"`
	Stdout []byte `json:"stdout,omitempty"`
	Stderr []byte `json:"stderr,omitempty"`
}

// relocator replaces run-specific paths with placeholders and back; longer paths first, so a path never matches
// inside a longer one.
type relocator struct{ paths []string }

func newRelocator(paths ...string) *relocator {
	r := &relocator{}
	for _, p := range paths {
		if p != "" && !has(r.paths, p) {
			r.paths = append(r.paths, p)
		}
	}
	return r
}

func (r *relocator) token(i int) string { return fmt.Sprintf("\x00porter-gate-path-%d\x00", i) }

func (r *relocator) order() []int {
	idx := make([]int, len(r.paths))
	for i := range idx {
		idx[i] = i
	}
	sort.SliceStable(idx, func(a, b int) bool { return len(r.paths[idx[a]]) > len(r.paths[idx[b]]) })
	return idx
}

func (r *relocator) out(s string) string {
	for _, i := range r.order() {
		s = strings.ReplaceAll(s, r.paths[i], r.token(i))
	}
	return s
}

func (r *relocator) in(s string) string {
	for i := range r.paths {
		s = strings.ReplaceAll(s, r.token(i), r.paths[i])
	}
	return s
}

func (c *ResultCache) entryPath(kind, key string) string {
	return filepath.Join(c.Dir, kind, key[:2], key+".json.gz")
}

func (c *ResultCache) load(kind, key string) (*storedRun, bool) {
	if c == nil || c.Dir == "" {
		return nil, false
	}
	path := c.entryPath(kind, key)
	f, err := os.Open(path)
	if err != nil {
		return nil, false
	}
	defer f.Close()
	z, err := gzip.NewReader(f)
	if err != nil {
		return nil, false
	}
	var s storedRun
	if err := json.NewDecoder(z).Decode(&s); err != nil {
		return nil, false
	}
	now := time.Now()
	os.Chtimes(path, now, now) // least recently used goes first when pruning
	return &s, true
}

func (c *ResultCache) store(kind, key string, s *storedRun) {
	if c == nil || c.Dir == "" {
		return
	}
	path := c.entryPath(kind, key)
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return
	}
	var buf bytes.Buffer
	z := gzip.NewWriter(&buf)
	if json.NewEncoder(z).Encode(s) != nil || z.Close() != nil {
		return
	}
	tmp, err := os.CreateTemp(filepath.Dir(path), ".tmp-")
	if err != nil {
		return
	}
	_, werr := tmp.Write(buf.Bytes())
	cerr := tmp.Close()
	if werr != nil || cerr != nil || os.Rename(tmp.Name(), path) != nil {
		os.Remove(tmp.Name())
		return
	}
	c.Stores.Add(1)
}

// ProbeKey is the key of one compiler probe, or an error when an input can't be read (the probe then runs without
// the cache). dir is the probe's working directory; every -I argument is a root the compiler may read.
func (c *ResultCache) ProbeKey(compiler string, args []string, dir string, env []string, rel *relocator) (string, error) {
	id, err := c.CompilerIdentity(compiler)
	if err != nil {
		return "", err
	}
	parts := []string{cacheSchema, "probe", id, envKey(env), rel.out(dir)}
	dirSum, err := c.TreeDigest(dir)
	if err != nil {
		return "", err
	}
	parts = append(parts, dirSum)
	for _, a := range args {
		relocated := rel.out(a)
		if c.Volatile != "" && strings.Contains(relocated, c.Volatile) {
			return "", fmt.Errorf("argument %s names the scratch directory", a)
		}
		parts = append(parts, relocated)
		if strings.HasPrefix(a, "-I") {
			sum, err := c.TreeDigest(a[2:])
			if err != nil {
				return "", err
			}
			parts = append(parts, sum)
		} else if !strings.HasPrefix(a, "-") {
			path := a
			if !filepath.IsAbs(path) {
				path = filepath.Join(dir, path)
			}
			sum, err := c.TreeDigest(path)
			if err != nil {
				return "", err
			}
			parts = append(parts, sum)
		}
	}
	return keyOf(parts...), nil
}

// execute runs a command and returns its result; err is set only when it could not run.
func execute(name string, args []string, dir string, env []string) (*Run, error) {
	cmd := exec.Command(name, args...)
	cmd.Dir, cmd.Env = dir, env
	var stdout, stderr bytes.Buffer
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	err := cmd.Run()
	r := &Run{Stdout: stdout.Bytes(), Stderr: stderr.Bytes()}
	if err != nil {
		var exit *exec.ExitError
		if !errors.As(err, &exit) {
			return nil, err
		}
		r.Code, r.Failed = exit.ExitCode(), true
	}
	return r, nil
}

// Probe runs a compiler probe through the cache: the recorded result when every input matches, else the compiler.
// volatile are the run's own paths among dir and args (the probe directory, an overlay).
func (c *ResultCache) Probe(compiler string, args []string, dir string, env []string, volatile ...string) (*Run, error) {
	if c == nil {
		return execute(compiler, args, dir, env)
	}
	rel := newRelocator(volatile...)
	key, err := c.ProbeKey(compiler, args, dir, env, rel)
	if err != nil {
		c.probeSem <- struct{}{}
		defer func() { <-c.probeSem }()
		return execute(compiler, args, dir, env)
	}
	if s, ok := c.load("probes", key); ok {
		c.Hits.Add(1)
		return &Run{Stdout: []byte(rel.in(string(s.Stdout))), Stderr: []byte(rel.in(string(s.Stderr))), Code: s.Code,
			Failed: s.Code != 0}, nil
	}
	c.Misses.Add(1)
	c.probeSem <- struct{}{}
	r, err := execute(compiler, args, dir, env)
	<-c.probeSem
	if err != nil || r.Code < 0 {
		return r, err
	}
	stdout, stderr := rel.out(string(r.Stdout)), rel.out(string(r.Stderr))
	if c.Volatile == "" || !strings.Contains(stdout+stderr, c.Volatile) {
		c.store("probes", key, &storedRun{Code: r.Code, Stdout: []byte(stdout), Stderr: []byte(stderr)})
	}
	return r, nil
}

// trackedDigests are the digests of the checkout's tracked regular files, which a test tree hard-links.
func (c *ResultCache) trackedDigests(root string, tracked []string) ([]trackedFile, error) {
	c.trackedOnce.Do(func() {
		out := make([]trackedFile, len(tracked))
		errs := make([]error, len(tracked))
		var wg sync.WaitGroup
		for i, rel := range tracked {
			wg.Add(1)
			go func(i int, rel string) {
				defer wg.Done()
				path := filepath.Join(root, rel)
				st, err := os.Lstat(path)
				if err != nil || !st.Mode().IsRegular() {
					return // HardlinkTree skips it too
				}
				sum, err := c.fileDigest(path)
				out[i], errs[i] = trackedFile{rel, st.Mode().Perm().String(), sum}, err
			}(i, rel)
		}
		wg.Wait()
		for _, f := range out {
			if f.rel != "" {
				c.tracked = append(c.tracked, f)
			}
		}
		sort.Slice(c.tracked, func(i, j int) bool { return c.tracked[i].rel < c.tracked[j].rel })
		c.trackedErr = errors.Join(errs...)
	})
	return c.tracked, c.trackedErr
}

// TestKey is the key of `dub test :pkg` on a compiler in a hard-linked tree of the checkout with some files
// replaced (spliced: absolute path -> text; nil for the pristine tree), as RunTests builds it.
func (c *ResultCache) TestKey(root string, tracked []string, spliced map[string]string, pkg, compiler string,
	env []string) (string, error) {
	id, err := c.CompilerIdentity(compiler)
	if err != nil {
		return "", err
	}
	tools, err := c.TestToolIdentity()
	if err != nil {
		return "", err
	}
	files, err := c.trackedDigests(root, tracked)
	if err != nil {
		return "", err
	}
	replaced := map[string]string{}
	for path, text := range spliced {
		rel, err := filepath.Rel(root, path)
		if err != nil {
			return "", err
		}
		sum := sha256.Sum256([]byte(text))
		replaced[rel] = hex.EncodeToString(sum[:])
	}
	h := sha256.New()
	for _, f := range files {
		if sum, ok := replaced[f.rel]; ok {
			fmt.Fprintf(h, "%s\x00spliced %s\n", f.rel, sum)
			delete(replaced, f.rel)
			continue
		}
		fmt.Fprintf(h, "%s\x00%s %s\n", f.rel, f.mode, f.sum)
	}
	for _, rel := range sortedStringKeys(replaced) { // a spliced file that isn't tracked
		fmt.Fprintf(h, "%s\x00spliced %s\n", rel, replaced[rel])
	}
	native := "absent"
	if resolved, err := filepath.EvalSymlinks(filepath.Join(root, ".native")); err == nil {
		sum, err := c.TreeDigest(resolved)
		if err != nil {
			return "", err
		}
		native = resolved + " " + sum
	}
	return keyOf(cacheSchema, "test", id, tools, envKey(env), pkg, compiler, hex.EncodeToString(h.Sum(nil)), native), nil
}

// Prune removes entries older than MaxAge, then the least recently used until the cache holds MaxBytes at most,
// and temporary files a killed run left. It returns the bytes kept.
func (c *ResultCache) Prune() (int64, error) {
	if c == nil || c.Dir == "" {
		return 0, nil
	}
	type file struct {
		path string
		size int64
		mod  time.Time
	}
	var files []file
	now := time.Now()
	err := filepath.WalkDir(c.Dir, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			if errors.Is(err, fs.ErrNotExist) {
				return nil
			}
			return err
		}
		if d.IsDir() {
			return nil
		}
		info, err := d.Info()
		if err != nil {
			return nil
		}
		age := now.Sub(info.ModTime())
		switch {
		case strings.HasPrefix(d.Name(), ".tmp-"):
			if age > time.Hour {
				os.Remove(path)
			}
		case !strings.HasSuffix(d.Name(), ".json.gz"):
		case c.MaxAge > 0 && age > c.MaxAge:
			os.Remove(path)
		default:
			files = append(files, file{path, info.Size(), info.ModTime()})
		}
		return nil
	})
	if err != nil {
		return 0, err
	}
	sort.Slice(files, func(i, j int) bool { return files[i].mod.After(files[j].mod) })
	var kept int64
	for _, f := range files {
		if c.MaxBytes > 0 && kept+f.size > c.MaxBytes {
			os.Remove(f.path)
			continue
		}
		kept += f.size
	}
	return kept, nil
}

// GateCacheMain is `flint-porter gate-cache`: the gate's result cache by hand.
//
//	gate-cache prune [--result-cache DIR] [--cache-max-mb N]
//	    prune as a gate run does after it ends; prints {"kept": bytes}
//	gate-cache describe [--result-cache DIR] --compiler C --root DIR... --symbol S...
//	    one describe probe of the gate's, through the cache; prints the descriptions or the compiler's error and
//	    whether the probe was reused or run
func GateCacheMain(args []string, root string, stdout, stderr io.Writer) int {
	usage := func(msg string) int {
		fmt.Fprintln(stderr, "usage: flint-porter gate-cache prune|describe [--result-cache DIR] [--cache-max-mb N] "+
			"[--compiler C] [--root DIR]... [--symbol S]...")
		fmt.Fprintln(stderr, "flint-porter gate-cache: error: "+msg)
		return 2
	}
	if len(args) == 0 || (args[0] != "prune" && args[0] != "describe") {
		return usage("expected prune or describe")
	}
	mode := args[0]
	dir := filepath.Join(root, ".flint", "cache", "porter-gate")
	compiler, maxMB := "dmd", 512
	var roots, symbols []string
	for i := 1; i < len(args); i++ {
		name, value, inline := strings.Cut(args[i], "=")
		if !inline {
			if i+1 >= len(args) {
				return usage("argument " + name + ": expected one argument")
			}
			i++
			value = args[i]
		}
		switch name {
		case "--result-cache":
			dir = value
		case "--cache-max-mb":
			if _, err := fmt.Sscan(value, &maxMB); err != nil || maxMB < 0 {
				return usage("argument --cache-max-mb: invalid int value: " + value)
			}
		case "--compiler":
			compiler = value
		case "--root":
			roots = append(roots, value)
		case "--symbol":
			symbols = append(symbols, value)
		default:
			return usage("unrecognized arguments: " + args[i])
		}
	}
	if abs, err := filepath.Abs(dir); err == nil {
		dir = abs
	}
	if mode == "prune" {
		c := NewResultCache(dir, "")
		c.MaxBytes = int64(maxMB) << 20
		kept, err := c.Prune()
		if err != nil {
			fmt.Fprintln(stderr, "flint-porter gate-cache:", err)
			return 1
		}
		fmt.Fprintf(stdout, "{\"kept\": %d}\n", kept)
		return 0
	}
	if len(roots) == 0 || len(symbols) == 0 {
		return usage("describe needs --root and --symbol")
	}
	for i, r := range roots {
		if abs, err := filepath.Abs(r); err == nil {
			roots[i] = abs
		}
	}
	scratch, err := os.MkdirTemp("", "flint-porter-gate-cache-")
	if err != nil {
		panic(err)
	}
	defer os.RemoveAll(scratch)
	c := NewResultCache(dir, scratch)
	d := NewDescriber(NewRepo(root), filepath.Join(scratch, "describe"))
	d.Cache = c
	found, derr := d.Describe(compiler, "", "", roots, symbols)
	out := map[string]any{"described": found, "reused": c.Hits.Load(), "run": c.Misses.Load()}
	if derr != nil {
		out["error"] = derr.Error()
	}
	data, err := json.MarshalIndent(out, "", " ")
	if err != nil {
		panic(err)
	}
	fmt.Fprintln(stdout, string(data))
	if derr != nil {
		return 1
	}
	return 0
}
