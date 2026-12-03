/// Flint AOT's build step (docs/spring/aot-contract.md section 1): interface keys, the extraction cache, the
/// analysis and the generated files.
///
/// The edit loop's cost is lexing the modules and comparing keys. Only a changed interface runs the extraction
/// compile, and only then are the plan and the generated files recomputed; files whose text is unchanged are not
/// rewritten, so DUB recompiles nothing it need not.
module flint_tool.engine.aot.driver;

import flint_tool.engine.aot.plan : Diagnostic;

@safe:

/// Bumped whenever the generator's output for an unchanged model may change.
/// It also carries the tool's build time: DUB recompiles flint_tool as a whole, so every rebuilt generator
/// re-extracts and regenerates once, and an edited generator never leaves stale output behind.
enum generatorVersion = "4 " ~ __TIMESTAMP__;

/// Where generated modules go, relative to the project root.
enum aotDirectory = ".flint/generated/aot";
/// Where the extraction compile's root and describer go.
enum extractDirectory = ".flint/generated/aot-extract";
/// The cache: `state.json` holds the keys, `models/<module>.json` each module's model and `annotations.json` the
/// annotation types the models reach.
enum cacheDirectory = ".flint/cache/aot";
/// Where a package lists its auto-configuration classes, one per line, as Boot's
/// `META-INF/spring/org.springframework.boot.autoconfigure.AutoConfiguration.imports` does.
enum autoConfigurationImports = "META-INF/flint/flint.boot.autoconfigure.AutoConfiguration.imports";
/// Where a package lists the providers of a service, as `java.util.ServiceLoader` reads them: one file per service
/// interface, named after its fully qualified name, with one provider class per line and `#` comments.
enum serviceDirectory = "META-INF/services";

/// One provider line of a `META-INF/services` file.
struct ServiceProvider
{
    /// The service interface: the file's name.
    string service;
    /// The provider's fully qualified class name.
    string provider;
    /// The listing file and line, for diagnostics.
    string file;
    /// ditto
    long line;
}

/// One Flint AOT run.
struct AotRequest
{
    /// Project root (absolute).
    string root;
    /// The compiler that runs the extraction compile.
    string compiler;
    /// Import paths (`-I...`) of the closure, excluding `src/`.
    string[] importPaths;
    /// Semantic flags (`-preview=dip1000`, `-version=...`).
    string[] flags;
    /// Package directories whose auto-configuration imports file to read.
    string[] packageDirectories;
    /// Compiler identity, platform version and anything else that invalidates every key.
    string environmentKey;
    /// A directory shared by projects (`<FLINT_CACHE>/aot`), or empty. The models of modules outside `src/` (Boot's
    /// auto-configurations, imported configurations) and class-presence answers are kept there by extraction key,
    /// so a cold build of any project with the same closure reuses them.
    string sharedCache;
    /// This project's own part of the shared cache (`<FLINT_CACHE>/projects/<root hash>/aot`): its models and its
    /// generated output, kept apart from the platform entries so the platform part can be copied alone (the cold
    /// build benchmark starts from a platform-only cache). Empty: `<sharedCache>/projects/<root hash>`.
    string projectCache;
    /// Emit the per-endpoint fast path (docs/spring/phase1/fast-path.md): on unless the build opts out. Part of
    /// the output key, so a build with it never restores one generated without it.
    bool fastPath;
    /// The compile server's platform prelude for the extraction compile (FLINT_DMD_SERVER_PRELUDE), or empty:
    /// the server then has the platform modules analysed, which the describer and the native extractor both need
    /// to be fast.
    string prelude;
}

/// What it did.
struct AotOutcome
{
    /// Whether the project has a `@FlintBootApplication`, so AOT ran.
    bool active;
    /// Whether it succeeded (no extraction failure, no error diagnostic).
    bool ok;
    /// The application class.
    string application;
    /// Modules considered, extracted this run, and generated files written.
    size_t modules;
    /// ditto
    size_t extracted;
    /// Models taken from the shared cache this run.
    size_t reused;
    /// ditto
    size_t written;
    /// Generated modules in the current output.
    size_t generated;
    /// Which extractor ran this run's extraction compiles: "native extractor" (the forked DMD's
    /// -flint-aot-extract), "describer", both joined by " and " when they differed, or empty when nothing was
    /// extracted. Named in the build's summary line, for the benchmark receipts' provenance.
    string extractor;
    /// Timings in milliseconds: the extraction compile(s) and the whole step.
    long extractMilliseconds;
    /// ditto
    long totalMilliseconds;
    /// Generator diagnostics.
    Diagnostic[] diagnostics;
    /// The extraction compile's errors (FLINT-E1100).
    string extractionErrors;
    /// Definitions removed at build time.
    string[] removed;
}

private struct SourceModule
{
    string name;
    string path;
    bool packageModule;
    string hash;
    string[] imports;
    bool user;
    /// The interface mentions `FlintBootApplication`, which turns AOT on.
    bool marker;
    /// A platform module's source digest (cachedSha256File), which revalidates a remembered interface.
    string digest;
}

private struct State
{
    string environmentKey;
    /// Extraction key of each module whose model is cached.
    string[string] keys;
    bool[string] present;
    string outputKey;
    /// Modules extracted because an `@Import` names their classes (security configurations).
    string[] importedModules;
    /// SHA-256 of each cached model and of the annotation types: the output key hashes these, so an extraction
    /// that reproduces the same models regenerates nothing (early cutoff).
    string[string] models;
    /// ditto
    string annotations;
    /// This run only: interface hashes for annotation fingerprints, the sources' first, then each library module an
    /// annotation type's description imports, found on the import paths when first needed.
    string[string] annotationHashes;
    /// This run only: a library annotation's declaration changed, so nothing is taken from the shared cache.
    bool skipSharedReuse;
    /// Platform modules found on the import paths, with their interfaces (findModule).
    SourceModule[string] platform;
    /// A remembered platform module was read again this run (its source changed): the shared entry is rewritten.
    bool platformRefreshed;
    /// Something worth saving was learnt this run although nothing was extracted (a platform module found).
    bool dirty;
    /// This run's parsed models (by module, with the model's hash) and annotation types (with the file's hash):
    /// the @Import search and generation read the same models. Never saved.
    ParsedModel[string] parsed;
    /// ditto
    imported!"flint_tool.engine.aot.model".AnnotationType[string] parsedAnnotations;
    /// ditto
    string parsedAnnotationsHash;
}

private struct ParsedModel
{
    string hash;
    imported!"flint_tool.engine.aot.model".ModuleModel model;
}

/// A cached model, parsed once per run while its hash is unchanged; false when it is missing or unreadable.
private bool cachedModel(string cache, string name, ref State state,
        out imported!"flint_tool.engine.aot.model".ModuleModel model)
{
    import std.file : exists, readText;
    import flint_tool.engine.aot.model : parseModule;

    const hash = state.models.get(name, null);
    if (hash.length)
    {
        if (auto hit = name in state.parsed)
        {
            if (hit.hash == hash)
            {
                model = hit.model;
                return true;
            }
        }
    }
    const path = modelPath(cache, name);
    string error;
    if (!exists(path) || !parseModule(readText(path), model, error))
        return false;
    if (hash.length)
        state.parsed[name] = ParsedModel(hash, model);
    return true;
}

/// The cached annotation types, parsed once per run while the file is unchanged.
private alias AnnotationTypes = imported!"flint_tool.engine.aot.model".AnnotationType[string];

private AnnotationTypes cachedAnnotationTypes(string cache, ref State state)
{
    import flint_tool.engine.aot.model : AnnotationType, parseAnnotationType;

    if (state.annotations.length && state.parsedAnnotationsHash == state.annotations)
        return state.parsedAnnotations;
    AnnotationType[string] types;
    foreach (name, document; loadAnnotations(cache))
    {
        AnnotationType type;
        string error;
        if (parseAnnotationType(document, type, error))
            types[name] = type;
    }
    state.parsedAnnotations = types;
    state.parsedAnnotationsHash = state.annotations;
    return types;
}

/// Run Flint AOT for a project.
AotOutcome runAot(const ref AotRequest request)
{
    import core.time : MonoTime;
    import std.file : exists, rmdirRecurse;
    import std.path : buildPath;

    const started = MonoTime.currTime;
    AotOutcome outcome;
    SourceModule[] sources = userModules(request.root);
    bool any;
    foreach (ref source; sources)
        any = any || source.marker;
    if (!any)
    {
        const generated = buildPath(request.root, aotDirectory);
        if (exists(generated))
            rmdirRecurse(generated);
        outcome.ok = true;
        return outcome;
    }
    outcome.active = true;
    const autoConfigurations = readAutoConfigurations(request.packageDirectories);
    const providers = readServiceProviders(request.packageDirectories ~ request.root);
    const cache = buildPath(request.root, cacheDirectory);
    State state = loadState(cache, request.environmentKey);
    const knownPlatform = loadPlatformInterfaces(request, state);
    // A fresh state (a new environment, or none) drops the annotation types too: the describer skips the ones
    // listed there, which must come from this environment.
    if (state.keys.length == 0)
        resetAnnotations(cache);
    sources ~= autoConfigurationModules(autoConfigurations, request.importPaths, state);
    string[] services;
    if (!serviceModules(providers, sources, request.importPaths, state, services, outcome))
    {
        saveState(cache, state);
        return finish(outcome, started);
    }
    outcome.modules = sources.length;
    addModules(state.importedModules, request.importPaths, sources, state);
    auto keys = extractionKeys(sources, request.environmentKey);
    refreshStaleAnnotations(cache, sources, request.importPaths, state);
    string[] stale = staleModules(sources, keys, state, cache);
    if (stale.length && !extractInto(request, sources, stale, null, keys, state, outcome))
        return finish(outcome, started);
    if (stale.length && !extractImports(request, cache, sources, stale, keys, state, outcome))
        return finish(outcome, started);
    outcome.ok = produceOutput(request, sources, autoConfigurations, services, keys, stale.length > 0, state, outcome);
    if (state.platform.length > knownPlatform || state.platformRefreshed)
        storePlatformInterfaces(request, state);
    if (!outcome.ok)
        saveState(cache, state);
    return finish(outcome, started);
}

/// The generated output for the current models: kept when its key is unchanged, restored from the shared cache
/// on a cached cold build, else generated (and stored there). False when generation failed.
private bool produceOutput(const ref AotRequest request, scope const SourceModule[] sources,
        scope const string[] autoConfigurations, scope const string[] services,
        const string[string] keys, bool extracted, ref State state, ref AotOutcome outcome)
{
    import std.file : exists;
    import std.path : buildPath;

    const cache = buildPath(request.root, cacheDirectory);
    const outputKey = outputKeyOf(sources, state, outputEnvironment(request), autoConfigurations, services);
    if (state.outputKey == outputKey && exists(buildPath(request.root, aotDirectory, "flint_aot_registry.d")))
    {
        // Nothing to regenerate, also when the re-extracted models came out the same.
        if (extracted || state.dirty)
            saveState(cache, state);
        return true;
    }
    // A cached cold build: the same generated output for these models and this project was generated before.
    if (request.sharedCache.length && restoreOutput(request, outputKey, outcome))
    {
        state.outputKey = outputKey;
        saveState(cache, state);
        return true;
    }
    if (!generate(request, sources, autoConfigurations, services, keys, state, outcome))
        return false;
    if (request.sharedCache.length)
        storeOutput(request, outputKey, outcome);
    // Generation may have answered presence probes, which the key covers.
    state.outputKey = outputKeyOf(sources, state, outputEnvironment(request), autoConfigurations, services);
    saveState(cache, state);
    return true;
}

private AotOutcome finish(ref AotOutcome outcome, imported!"core.time".MonoTime started)
{
    import core.time : MonoTime;

    outcome.totalMilliseconds = (MonoTime.currTime - started).total!"msecs";
    return outcome;
}

private SourceModule[] userModules(string root)
{
    import std.file : readText;
    import std.path : baseName, buildPath;
    import std.string : indexOf;
    import flint_tool.engine.aot.iface : ModuleInterface, readInterface;
    import flint_tool.support.files : dSources;

    SourceModule[] result;
    ModuleInterface[] interfaces;
    foreach (relative; dSources(root))
    {
        if (relative.length < 4 || relative[0 .. 4] != "src/")
            continue;
        const path = buildPath(root, relative);
        ModuleInterface found;
        const text = readText(path);
        if (!readInterface(text, found) || found.name.length == 0)
            continue;
        result ~= SourceModule(found.name, path, baseName(relative) == "package.d", found.hash,
                found.imports, true, found.text.indexOf("FlintBootApplication") >= 0
                || found.text.indexOf("FlintApplication") >= 0);
        interfaces ~= found;
    }
    typeKeys(interfaces, result);
    return result;
}

/// Key each project module on its interface text without the constants, variables and functions nothing else in
/// the project names (`typeKeyText`): adding such a declaration, the build benchmark's incremental edit, neither
/// re-extracts nor regenerates anything.
private void typeKeys(const imported!"flint_tool.engine.aot.iface".ModuleInterface[] interfaces, SourceModule[] sources)
{
    import flint_tool.engine.aot.iface : countOccurrences, typeKeyText;
    import flint_tool.support.files : sha256Hex;

    string[] names;
    foreach (ref item; interfaces)
    {
        foreach (ref value; item.values)
            names ~= value.name;
    }
    if (names.length == 0)
        return;
    size_t[string] occurrences;
    foreach (ref item; interfaces)
        countOccurrences(item.text, names, occurrences);
    foreach (index, ref item; interfaces)
        sources[index].hash = sha256Hex(cast(const(ubyte)[]) typeKeyText(item, occurrences));
}

/// Every auto-configuration class the closure's packages list, in order, without duplicates.
string[] readAutoConfigurations(scope const string[] directories)
{
    import std.algorithm.iteration : splitter;
    import std.algorithm.searching : canFind;
    import std.file : exists, readText;
    import std.path : buildPath;
    import std.string : strip;

    string[] result;
    foreach (directory; directories)
    {
        const path = buildPath(directory, autoConfigurationImports);
        if (!exists(path))
            continue;
        foreach (line; readText(path).splitter('\n'))
        {
            const name = line.strip;
            if (name.length && name[0] != '#' && !result.canFind(name))
                result ~= name;
        }
    }
    return result;
}

/// Every provider the `META-INF/services` files of `directories` list, in directory order, then by service name,
/// then in file order.
ServiceProvider[] readServiceProviders(scope const string[] directories)
{
    import std.algorithm.iteration : splitter;
    import std.algorithm.sorting : sort;
    import std.file : SpanMode, dirEntries, exists, isDir, isFile, readText;
    import std.path : baseName, buildPath;
    import std.string : indexOf, strip;

    ServiceProvider[] result;
    foreach (directory; directories)
    {
        const listing = buildPath(directory, serviceDirectory);
        if (!exists(listing) || !isDir(listing))
            continue;
        string[] files;
        foreach (entry; dirEntries(listing, SpanMode.shallow))
            if (isFile(entry.name))
                files ~= entry.name;
        sort(files);
        foreach (file; files)
        {
            long number;
            foreach (line; readText(file).splitter('\n'))
            {
                ++number;
                const comment = line.indexOf('#');
                const name = (comment < 0 ? line : line[0 .. comment]).strip;
                if (name.length)
                    result ~= ServiceProvider(baseName(file), name, file, number);
            }
        }
    }
    return result;
}

/// The modules declaring the listed providers, without duplicates, in listing order: the registry imports them,
/// so a static link keeps each provider's module, its ModuleInfo and its constructors. A provider whose module the
/// closure lacks is FLINT-E1117.
private bool serviceModules(scope const ServiceProvider[] providers, scope const SourceModule[] sources,
        scope const string[] importPaths, ref State state, out string[] modules, ref AotOutcome outcome)
{
    import std.algorithm.searching : canFind;
    import flint_tool.diagnostics.report : portablePath;
    import flint_tool.engine.aot.names : packageOf;
    import flint_tool.engine.aot.plan : Diagnostic;

    bool ok = true;
    foreach (ref item; providers)
    {
        const moduleName = packageOf(item.provider);
        if (modules.canFind(moduleName))
            continue;
        bool known;
        foreach (ref source; sources)
            known = known || source.name == moduleName;
        SourceModule found;
        if (moduleName.length && (known || findModule(moduleName, importPaths, state, found)))
        {
            modules ~= moduleName;
            continue;
        }
        outcome.diagnostics ~= Diagnostic("FLINT-E1117",
                "the " ~ item.service ~ " provider " ~ item.provider ~ " is in no module of the build closure" ~ (
                    moduleName.length ? " (no module " ~ moduleName ~ ")" : ""), portablePath(item.file), item.line);
        ok = false;
    }
    return ok;
}

private SourceModule[] autoConfigurationModules(scope const string[] classes,
        scope const string[] importPaths, ref State state)
{
    import std.algorithm.searching : canFind, startsWith;
    import flint_tool.engine.aot.names : packageOf;

    SourceModule[] result;
    string[] seen;
    void add(string moduleName)
    {
        if (moduleName.length == 0 || seen.canFind(moduleName))
            return;
        seen ~= moduleName;
        SourceModule found;
        if (findModule(moduleName, importPaths, state, found))
            result ~= found;
    }

    foreach (name; classes)
        add(packageOf(name));
    // The Boot modules the auto-configurations import declare the types their bean methods return and the
    // @ConfigurationProperties classes they enable: the plan reads those types' supertypes and properties.
    const configurationModules = result.length;
    foreach (index; 0 .. configurationModules)
    {
        foreach (imported; result[index].imports)
        {
            if (imported.startsWith("flint.boot."))
                add(imported);
        }
    }
    return result;
}

/++
A platform module's source and interface. The state (and the shared interface cache) remembers them, so an edit
build neither searches the import paths nor lexes the platform sources again; a remembered module is reused only
while its source's digest is unchanged (cachedSha256File: a stat check). The environment key does not cover
everything: a workspace package (this checkout's own framework and Boot packages) has no content hash, so an edit
there kept the old interface, its extraction key and its stale model (a changed `@Bean` signature generated a call
to the old one).
+/
private bool findModule(string moduleName, scope const string[] importPaths, ref State state, out SourceModule module_)
{
    import std.file : exists;
    import flint_tool.support.files : cachedSha256File;

    if (const known = moduleName in state.platform)
    {
        if (known.digest.length && exists(known.path) && cachedSha256File(known.path) == known.digest)
        {
            module_ = SourceModule(known.name, known.path, known.packageModule, known.hash,
                    known.imports.dup, false, false, known.digest);
            return true;
        }
    }
    if (!searchModule(moduleName, importPaths, module_))
        return false;
    state.platformRefreshed = state.platformRefreshed || (moduleName in state.platform) !is null;
    state.platform[moduleName] = module_;
    state.dirty = true;
    return true;
}

private bool searchModule(string moduleName, scope const string[] importPaths, out SourceModule module_)
{
    import std.array : replace;
    import std.file : exists, readText;
    import std.path : buildPath;
    import flint_tool.engine.aot.iface : ModuleInterface, readInterface;
    import flint_tool.support.files : cachedSha256File;

    foreach (flag; importPaths)
    {
        const directory = flag.length > 2 && flag[0 .. 2] == "-I" ? flag[2 .. $] : flag;
        const base = buildPath(directory, moduleName.replace(".", "/"));
        foreach (candidate; [base ~ ".d", buildPath(base, "package.d")])
        {
            if (!exists(candidate))
                continue;
            ModuleInterface found;
            if (!readInterface(readText(candidate), found))
                return false;
            module_ = SourceModule(moduleName, candidate, candidate[$ - 9 .. $] == "package.d",
                    found.hash, found.imports, false, false, cachedSha256File(candidate));
            return true;
        }
    }
    return false;
}

/// Add the modules `names` that are not sources yet, found on the import paths; returns the ones added.
private string[] addModules(scope const string[] names, scope const string[] importPaths,
        ref SourceModule[] sources, ref State state)
{
    string[] added;
    foreach (name; names)
    {
        bool known;
        foreach (ref source; sources)
            known = known || source.name == name;
        SourceModule found;
        if (!known && findModule(name, importPaths, state, found))
        {
            sources ~= found;
            added ~= name;
        }
    }
    return added;
}

/// Extract the modules whose classes an `@Import` names (directly or through meta-annotations such as
/// `@EnableMethodSecurity`), transitively, since imported configurations may import further ones.
private bool extractImports(const ref AotRequest request, string cache, ref SourceModule[] sources,
        scope const string[] extracted, ref string[string] keys, ref State state, ref AotOutcome outcome)
{
    string[] done = extracted.dup;
    foreach (round; 0 .. 8)
    {
        const added = addModules(importTargets(cache, sources, state), request.importPaths, sources, state);
        if (added.length == 0)
            return true;
        state.importedModules ~= added;
        const previous = keys.dup;
        keys = extractionKeys(sources, request.environmentKey);
        rekey(request, sources, done, previous, keys, state);
        if (!extractInto(request, sources, added, null, keys, state, outcome))
            return false;
        done ~= added;
    }
    return true;
}

/// The modules this run extracted (or took from the shared cache) before an `@Import` added modules to the sources
/// keep their models: those came from the same sources, and only the set of tracked interfaces grew, which the
/// environment key already covers for platform modules. Store them under their new keys, in the state and in the
/// shared cache, as the next build computes them with the imported modules present from the start. Otherwise every
/// build after a cold one re-extracted each module whose imports reach an imported one (petclinic-rest's security
/// configuration and Boot's servlet security auto-configuration, 90 ms of its edit build).
private void rekey(const ref AotRequest request, scope const SourceModule[] sources,
        scope const string[] done, const string[string] previous, const string[string] keys, ref State state)
{
    import std.algorithm.searching : canFind;
    import std.file : exists, readText;

    foreach (ref source; sources)
    {
        const before = previous.get(source.name, null);
        const after = keys.get(source.name, null);
        if (before == after || after.length == 0 || !done.canFind(source.name)
                || state.keys.get(source.name, null) != before)
            continue;
        state.keys[source.name] = after;
        if (request.sharedCache.length == 0)
            continue;
        const root = source.user ? projectCacheOf(request) : request.sharedCache;
        const from = sharedEntry(root, before);
        if (exists(from))
            writeAtomically(sharedEntry(root, after), readText(from));
    }
}

/// Modules declaring the classes that the cached models' `@Import`s name, the types of `@Bean` products bound by a
/// method-level `@ConfigurationProperties` (whose descriptors the binder needs, an engine type such as
/// `FlintDataSource` that nothing else extracts), and the base classes of a user class that inherits an annotated method
/// (an advised method declared in an ancestor outside the extracted modules otherwise has no declaring class and no
/// published ancestor).
private string[] importTargets(string cache, scope const SourceModule[] sources, ref State state)
{
    import flint_tool.engine.aot.model : ModuleModel;
    import flint_tool.engine.aot.names : packageOf;
    import flint_tool.engine.aot.plan : importedClasses;

    const types = cachedAnnotationTypes(cache, state);
    string[] modules;
    foreach (ref source; sources)
    {
        ModuleModel model;
        if (!cachedModel(cache, source.name, state, model))
            continue;
        foreach (ref decl; model.types)
        {
            foreach (name; importedClasses(decl.annotations, types))
                addTarget(modules, packageOf(name));
            if (source.user && inheritsAnnotatedMethod(decl))
            {
                foreach (ref supertype; decl.supertypes)
                {
                    if (supertype.kind != "class")
                        continue;
                    foreach (moduleName; supertype.modules)
                    {
                        if (moduleName != "object") // Object declares no advised methods
                            addTarget(modules, moduleName);
                    }
                }
            }
            foreach (ref method; decl.methods)
            {
                if (boundBeanProduct(method))
                    foreach (moduleName; method.returns.modules)
                        addTarget(modules, moduleName);
            }
        }
    }
    return modules;
}

private void addTarget(ref string[] modules, string moduleName)
{
    import std.algorithm.searching : canFind;

    if (moduleName.length && !modules.canFind(moduleName))
        modules ~= moduleName;
}

// Whether `decl` inherits a method that carries UDAs (advice such as `@Transactional` declared in a base class): only
// then does a base class outside the extracted modules need its own model, for the method's declaring class.
private bool inheritsAnnotatedMethod(const ref imported!"flint_tool.engine.aot.model".TypeDecl decl)
{
    import std.algorithm.searching : any;

    return decl.methods.any!(m => m.inherited && m.annotations.length);
}

// An `@Bean` method that also carries `@ConfigurationProperties`: its product is bound, so its type is described.
private bool boundBeanProduct(const ref imported!"flint_tool.engine.aot.model".Method method)
{
    import std.algorithm.searching : any;
    import flint_tool.engine.aot.names : bean, configurationProperties;

    return method.annotations.any!(a => a.type == bean)
        && method.annotations.any!(a => a.type == configurationProperties);
}

/// The extraction key of each module: its interface, the interfaces of the extracted modules it imports
/// (transitively), and the environment.
private string[string] extractionKeys(scope const SourceModule[] sources, string environment)
{
    import std.algorithm.sorting : sort;
    import flint_tool.support.files : sha256Hex;

    string[string] hashes;
    string[][string] importsOf;
    foreach (ref item; sources)
    {
        hashes[item.name] = item.hash;
        importsOf[item.name] = item.imports.dup;
    }
    string[string] keys;
    foreach (ref source; sources)
    {
        bool[string] reached;
        string[] pending = source.imports.dup;
        while (pending.length)
        {
            const next = pending[$ - 1];
            pending = pending[0 .. $ - 1];
            if (next in reached || next !in hashes)
                continue;
            reached[next] = true;
            pending ~= importsOf[next];
        }
        string[] parts = reached.keys;
        sort(parts);
        string text = generatorVersion ~ "\n" ~ environment ~ "\n" ~ source.hash;
        foreach (name; parts)
            text ~= "\n" ~ name ~ "=" ~ hashes[name];
        keys[source.name] = sha256Hex(cast(const(ubyte)[]) text);
    }
    return keys;
}

private string modelPath(string cache, string name)
{
    import std.path : buildPath;

    return buildPath(cache, "models", name ~ ".json");
}

private string[] staleModules(scope const SourceModule[] sources, const string[string] keys, ref State state,
        string cache)
{
    import std.file : exists;

    string[] stale;
    foreach (ref source; sources)
    {
        const cached = source.name in state.keys;
        if (cached is null || *cached != keys[source.name] || !exists(modelPath(cache, source.name)))
            stale ~= source.name;
    }
    return stale;
}

/// The run's extractor so far (AotOutcome.extractor), after one more extraction compile.
private string mergeExtractor(string sofar, bool native)
{
    import std.algorithm.searching : canFind;

    const ran = native ? "native extractor" : "describer";
    if (!sofar.length)
        return ran;
    return sofar.canFind(ran) ? sofar : "native extractor and describer";
}

/// A key over every module's extraction key: the generated output can only change when this does.
// The environment the generated output depends on: the request's, plus the generator options that change it.
private string outputEnvironment(const ref AotRequest request) pure nothrow
{
    return request.fastPath ? request.environmentKey ~ "\nfast-path" : request.environmentKey;
}

private string outputKeyOf(scope const SourceModule[] sources, ref State state, string environment,
        scope const string[] autoConfigurations, scope const string[] services)
{
    import std.algorithm.sorting : sort;
    import std.array : join;
    import flint_tool.support.files : sha256Hex;

    // The generated code is a function of the models (by content), the annotation types, the presence answers,
    // which modules are the project's, the auto-configuration order and the environment.
    string[] parts;
    foreach (ref source; sources)
    {
        const model = source.name in state.models;
        const cached = source.name in state.keys;
        if (model !is null || cached !is null)
            parts ~= source.name ~ (source.user ? "+" : "-") ~ (source.packageModule
                    ? "p" : "m") ~ "=" ~ (model !is null ? *model : "key " ~ *cached);
    }
    foreach (name, answer; state.present)
        parts ~= "?" ~ name ~ (answer ? "=1" : "=0");
    sort(parts);
    string text = generatorVersion ~ "\n" ~ environment ~ "\n" ~ state.annotations ~ "\n" ~ autoConfigurations.join(
            ",");
    foreach (part; parts)
        text ~= "\n" ~ part;
    // Absent from the text when no package lists a provider, so such projects keep their keys.
    if (services.length)
        text ~= "\nservices " ~ services.join(",");
    return sha256Hex(cast(const(ubyte)[]) text);
}

private bool extractInto(const ref AotRequest request, scope const SourceModule[] sources,
        scope const string[] requested, scope const string[] probes, const string[string] keys,
        ref State state, ref AotOutcome outcome)
{
    import std.file : mkdirRecurse, write;
    import std.path : buildPath;
    import flint_tool.engine.aot.extract : ExtractionRequest, ExtractionResult, extract;
    import flint_tool.support.files : sha256Hex;

    const cache = buildPath(request.root, cacheDirectory);
    // Shared-cache keys and directories: a platform module's in the platform part, a project module's in the
    // project's part (its model records absolute source paths). A cached cold build then extracts nothing.
    string[string] shareable;
    string[string] roots;
    foreach (ref source; sources)
    {
        if (request.sharedCache.length && source.name in keys)
        {
            shareable[source.name] = keys[source.name];
            roots[source.name] = source.user ? projectCacheOf(request) : request.sharedCache;
        }
    }
    string[] modules = reuseShared(roots, requested, shareable, keys, request.importPaths, cache, state, outcome);
    string[] classes = request.sharedCache.length ? sharedPresence(request, probes, state) : probes.dup;
    if (modules.length == 0 && classes.length == 0)
        return true;
    ExtractionRequest extraction;
    extraction.compiler = request.compiler;
    extraction.flags = request.flags.dup ~ request.importPaths.dup ~ [
        "-I" ~ buildPath(request.root, "src")
    ];
    extraction.modules = modules.dup;
    extraction.classes = classes.dup;
    auto known = knownAnnotations(cache, sources, request.importPaths, state);
    extraction.knownAnnotations = known.keys;
    extraction.directory = buildPath(request.root, extractDirectory);
    extraction.workingDirectory = request.root;
    extraction.prelude = request.prelude;
    auto result = extract(extraction);
    outcome.extractMilliseconds += result.milliseconds;
    outcome.extracted += result.models.length;
    outcome.extractor = mergeExtractor(outcome.extractor, result.native);
    if (!result.ok)
    {
        outcome.extractionErrors = result.errors;
        return false;
    }
    mkdirRecurse(buildPath(cache, "models"));
    stampDescribed(result, request.importPaths, state);
    string[string] annotationSets; // by shared-cache directory
    foreach (index, ref model; result.models)
    {
        write(modelPath(cache, model.name), result.documents[index]);
        state.models[model.name] = sha256Hex(cast(const(ubyte)[]) result.documents[index]);
        // readOutput parsed it already: cachedModel would parse the file again (13% of a petclinic cold step).
        state.parsed[model.name] = ParsedModel(state.models[model.name], model);
        state.keys[model.name] = keys.get(model.name, null);
        if (const sharedKey = model.name in shareable)
        {
            const root = roots[model.name];
            if (root !in annotationSets)
                annotationSets[root] = storeAnnotationSet(root, result, known);
            storeShared(root, *sharedKey, result.documents[index], annotationSets[root]);
        }
    }
    if (request.sharedCache.length && result.present.length)
        storePresence(request, result.present);
    if (result.annotationDocuments.length)
    {
        auto annotations = loadAnnotations(cache);
        foreach (index, ref type; result.annotationTypes)
            annotations[type.name] = result.annotationDocuments[index];
        state.annotations = saveAnnotations(cache, annotations);
    }
    foreach (name, answer; result.present)
        state.present[name] = answer;
    return true;
}

private bool generate(const ref AotRequest request, scope const SourceModule[] sources,
        scope const string[] autoConfigurations, scope const string[] services,
        const string[string] keys, ref State state, ref AotOutcome outcome)
{
    import std.file : readText;
    import std.path : buildPath;
    import flint_tool.engine.aot.model : AnnotationType, Model, ModuleModel, parseAnnotationType, parseModule;
    import flint_tool.engine.aot.plan : AnalysisInput, Plan, analyze;

    const cache = buildPath(request.root, cacheDirectory);
    auto model = new Model;
    foreach (name, type; cachedAnnotationTypes(cache, state))
        model.annotationTypes[name] = type;
    AnalysisInput input;
    input.root = request.root;
    input.fastPath = request.fastPath;
    input.autoConfigurations = autoConfigurations.dup;
    foreach (ref source; sources)
    {
        ModuleModel item;
        if (!cachedModel(cache, source.name, state, item))
            continue;
        model.add(item);
        if (source.user)
            input.userModules ~= source.name;
    }
    model.present = state.present.dup;
    if (!movedTemplates(request, model.canonicalTemplateOf, outcome))
        return false;
    model.canonicalize();
    Plan plan = analyze(model, input);
    if (plan.unknownClasses.length)
    {
        if (!extractInto(request, sources, null, plan.unknownClasses, keys, state, outcome))
            return false;
        model.present = state.present.dup;
        model.canonicalize();
        plan = analyze(model, input);
    }
    outcome.application = plan.application;
    outcome.diagnostics = plan.diagnostics;
    outcome.removed = plan.removed;
    if (plan.failed)
        return false;
    plan.serviceModules = services.dup;
    if (!movedClasses(request, plan.movedClasses, outcome))
        return false;
    return writeOutput(request.root, plan, sources, outcome);
}

/// The canonical-name lists (`<package module>.internal.canonical_names`, written by tools/canonical_names.py) of
/// every package on the build's import paths, the transitive DUB closure, and of the project's own `src`, merged and
/// sorted by D name. False, with FLINT-E1144, when two classes claim one canonical name, and with FLINT-E0537 when a
/// list there was not generated by the tool.
private bool movedClasses(const ref AotRequest request, out string[2][] merged, ref AotOutcome outcome)
{
    import std.algorithm.sorting : sort;
    import std.path : buildPath;

    string[] directories = [buildPath(request.root, "src")];
    foreach (flag; request.importPaths)
        directories ~= flag.length > 2 && flag[0 .. 2] == "-I" ? flag[2 .. $] : flag;
    string[] lists;
    foreach (directory; directories)
        findCanonicalNameLists(directory, 0, lists);
    string[2][string] byCanonical;
    foreach (path; lists.sort)
    {
        if (!readMovedClasses(path, byCanonical, merged, outcome))
            return false;
    }
    merged.sort!((a, b) => a[0] < b[0]);
    return true;
}

/// The moved templates of the same lists (their `canonicalTemplates` rows): a template's canonical name by its declared
/// name, both without the `!`. False, with FLINT-E1144, when two templates claim one canonical name.
private bool movedTemplates(const ref AotRequest request, out string[string] renames, ref AotOutcome outcome)
{
    import std.algorithm.sorting : sort;
    import std.file : readText;
    import std.path : buildPath;
    import std.string : lineSplitter;

    string[] directories = [buildPath(request.root, "src")];
    foreach (flag; request.importPaths)
        directories ~= flag.length > 2 && flag[0 .. 2] == "-I" ? flag[2 .. $] : flag;
    string[] lists;
    foreach (directory; directories)
        findCanonicalNameLists(directory, 0, lists);
    string[string] byCanonical;
    foreach (path; lists.sort)
    {
        foreach (line; readText(path).lineSplitter)
        {
            string[2] row;
            if (!movedClassRow(line, row) || !isTemplateRow(row))
                continue;
            const declared = row[0][0 .. $ - 1], canonical = row[1][0 .. $ - 1];
            if (const previous = canonical in byCanonical)
            {
                if (*previous == declared)
                    continue;
                outcome.diagnostics ~= Diagnostic("FLINT-E1144",
                        canonical ~ " is claimed by both " ~ *previous ~ " and " ~ declared, path, 0);
                return false;
            }
            byCanonical[canonical] = declared;
            renames[declared] = canonical;
        }
    }
    return true;
}

// A `canonicalTemplates` row: both names end with the instance's `!`.
private bool isTemplateRow(const ref string[2] row) pure nothrow @nogc
{
    return row[0].length > 1 && row[0][$ - 1] == '!' && row[1].length > 1 && row[1][$ - 1] == '!';
}

// Every `internal/canonical_names.d` at most six directories below `directory`: a package module's own `internal`
// directory (flint/java/internal, flint/boot/autoconfigure/internal). Only directories are listed, never file trees.
private void findCanonicalNameLists(string directory, size_t depth, ref string[] lists)
{
    import std.algorithm.searching : canFind;
    import std.file : DirEntry, FileException, SpanMode, dirEntries, exists, isDir;
    import std.path : baseName, buildPath;

    if (depth > 6 || !exists(directory) || !isDir(directory))
        return;
    const candidate = buildPath(directory, "internal", "canonical_names.d");
    if (exists(candidate) && !lists.canFind(candidate))
        lists ~= candidate;
    try
    {
        foreach (DirEntry entry; dirEntries(directory, SpanMode.shallow, false))
        {
            if (entry.isDir && baseName(entry.name) != "internal" && baseName(entry.name)[0] != '.')
                findCanonicalNameLists(entry.name, depth + 1, lists);
        }
    }
    catch (FileException)
    {
    }
}

// Add one generated list's rows; false, with FLINT-E1144, when a canonical name is already another class's.
private bool readMovedClasses(string path, ref string[2][string] byCanonical, ref string[2][] merged,
        ref AotOutcome outcome)
{
    import std.file : readText;
    import std.string : lineSplitter, startsWith;

    const text = readText(path);
    if (!text.startsWith("// Generated by tools/canonical_names.py"))
    {
        outcome.diagnostics ~= Diagnostic("FLINT-E0537", "this canonical-name list was not generated by "
                ~ "tools/canonical_names.py, so its classes would answer their D names at run time: run python3 "
                ~ "tools/canonical_names.py --write", path, 0);
        return false;
    }
    foreach (line; text.lineSplitter)
    {
        string[2] row;
        if (!movedClassRow(line, row) || isTemplateRow(row))
            continue;
        if (const previous = row[1] in byCanonical)
        {
            if ((*previous)[0] == row[0])
                continue;
            outcome.diagnostics ~= Diagnostic("FLINT-E1144",
                    row[1] ~ " is claimed by both " ~ (*previous)[0] ~ " and " ~ row[0], path, 0);
            return false;
        }
        byCanonical[row[1]] = row;
        merged ~= row;
    }
    return true;
}

// One `    ["D name", "canonical name"],` row of a generated list.
private bool movedClassRow(string line, out string[2] row)
{
    import std.string : indexOf, strip;

    const text = line.strip;
    if (text.length < 9 || text[0 .. 2] != `["` || text[$ - 3 .. $] != `"],`)
        return false;
    const middle = text.indexOf(`", "`);
    if (middle < 0)
        return false;
    row = [text[2 .. middle], text[middle + 4 .. $ - 3]];
    return true;
}

private bool writeOutput(string root, const ref imported!"flint_tool.engine.aot.plan".Plan plan,
        scope const SourceModule[] sources, ref AotOutcome outcome)
{
    import std.algorithm.searching : canFind;
    import std.algorithm.sorting : sort;
    import std.file : SpanMode, dirEntries, exists, isFile, mkdirRecurse, remove;
    import std.path : buildNormalizedPath, buildPath, dirName;
    import flint_tool.engine.aot.emit : generatedPath, renderModule, renderRegistry;
    import flint_tool.support.files : writeIfChanged;

    const directory = buildPath(root, aotDirectory);
    mkdirRecurse(directory);
    string[] written;
    string[] modules;
    uint[string] firstRank;
    foreach (ref item; plan.modules)
    {
        if (item.empty)
            continue;
        bool packageModule;
        foreach (ref source; sources)
            packageModule = packageModule || (source.name == item.name && source.packageModule);
        const path = buildPath(directory, generatedPath(item.name, packageModule));
        const text = renderModule(item, plan.canonicalNames);
        if (!separable(item.name, item.source, text, sources, outcome))
            return false;
        mkdirRecurse(dirName(path));
        if (writeIfChanged(path, text))
            ++outcome.written;
        written ~= path;
        modules ~= item.name;
        firstRank[item.name] = item.beans.length ? item.beans[0].rank : uint.max;
    }
    // The registry calls the modules in definition order; the runtime also sorts definitions by rank.
    sort!((a, b) => firstRank[a] < firstRank[b] || (firstRank[a] == firstRank[b] && a < b))(modules);
    const registry = buildPath(directory, "flint_aot_registry.d");
    if (writeIfChanged(registry, renderRegistry(plan, modules)))
        ++outcome.written;
    written ~= registry;
    outcome.generated = modules.length;
    string[] normalizedWritten;
    foreach (path; written)
        normalizedWritten ~= buildNormalizedPath(path);
    foreach (entry; dirEntries(directory, "*.d", SpanMode.depth))
    {
        // Normalized on both sides: on Windows a listing spells `\` where a joined path may keep `/`.
        if (isFile(entry.name) && !normalizedWritten.canFind(buildNormalizedPath(entry.name)))
            remove(entry.name);
    }
    return true;
}

/// `flint build` compiles the generated modules of modules outside `src/` as a separate library that DUB keeps
/// across edits (aot-contract.md section 3), so such a module must not import a project module. A compiled SpEL
/// `@bean` reference from a platform module to a project bean would; that is FLINT-E1116.
private bool separable(string name, string source, string text, scope const SourceModule[] sources,
        ref AotOutcome outcome)
{
    import std.algorithm.searching : canFind;
    import flint_tool.diagnostics.report : portablePath;
    import flint_tool.engine.aot.plan : Diagnostic;

    bool platform;
    foreach (ref item; sources)
        platform = platform || (item.name == name && !item.user);
    if (!platform)
        return true;
    foreach (ref item; sources)
    {
        if (item.user && text.canFind("static import " ~ item.name ~ ";"))
        {
            const message = "the generated code of " ~ name
                ~ ", which is outside src/, would import the project " ~ "module " ~ item.name;
            outcome.diagnostics ~= Diagnostic("FLINT-E1116", message, portablePath(source), 1);
            return false;
        }
    }
    return true;
}

private State loadState(string cache, string environment)
{
    import std.file : exists, readText;
    import std.json : JSONException, JSONType, parseJSON;
    import std.path : buildPath;

    State state;
    state.environmentKey = environment;
    const path = buildPath(cache, "state.json");
    if (!exists(path))
        return state;
    try
    {
        const root = parseJSON(readText(path));
        if (root.type != JSONType.object || "environment" !in root.objectNoRef)
            return state;
        if (root["environment"].str != environment)
            return state;
        foreach (name, value; root["keys"].objectNoRef)
            state.keys[name] = value.str;
        foreach (name, value; root["present"].objectNoRef)
            state.present[name] = value.type == JSONType.true_;
        state.outputKey = root["output"].str;
        if (const models = "models" in root.objectNoRef)
        {
            foreach (name, value; models.objectNoRef)
                state.models[name] = value.str;
        }
        if (const annotations = "annotations" in root.objectNoRef)
            state.annotations = annotations.str;
        if (const imported = "imported" in root.objectNoRef)
        {
            foreach (ref item; imported.arrayNoRef)
                state.importedModules ~= item.str;
        }
        readPlatform(root, state);
    }
    catch (JSONException)
        return State(environment);
    return state;
}

private void saveState(string cache, const ref State state)
{
    import std.file : mkdirRecurse, write;
    import std.json : JSONValue;
    import std.path : buildPath;

    JSONValue[string] keys;
    foreach (name, key; state.keys)
        keys[name] = JSONValue(key);
    JSONValue[string] present;
    foreach (name, answer; state.present)
        present[name] = JSONValue(answer);
    JSONValue[string] models;
    foreach (name, hash; state.models)
        models[name] = JSONValue(hash);
    JSONValue root = JSONValue([
        "models": JSONValue(models),
        "annotations": JSONValue(state.annotations),
        "schema": JSONValue("flint.aot.state/2"),
        "environment": JSONValue(state.environmentKey),
        "output": JSONValue(state.outputKey),
        "keys": JSONValue(keys),
        "present": JSONValue(present),
        "imported": JSONValue(state.importedModules),
        "platform": platformJson(state)
    ]);
    mkdirRecurse(cache);
    write(buildPath(cache, "state.json"), root.toString);
}

/// The platform modules a state remembers (findModule).
private void readPlatform(const ref imported!"std.json".JSONValue root, ref State state)
{
    import std.json : JSONType;

    const platform = "platform" in root.objectNoRef;
    if (platform is null)
        return;
    foreach (name, item; platform.objectNoRef)
    {
        string[] imports;
        foreach (ref entry; item["imports"].arrayNoRef)
            imports ~= entry.str;
        const digest = "digest" in item.objectNoRef;
        state.platform[name] = SourceModule(name, item["path"].str,
                item["package"].type == JSONType.true_, item["hash"].str, imports, false, false,
                digest !is null ? digest.str : null);
    }
}

/// Where the shared cache keeps the platform modules' locations and interfaces for one environment. The environment
/// key covers every package's contents, so within it a platform module neither moves nor changes: a cold build
/// (a fresh project state) takes them from here instead of searching the import paths and lexing every platform
/// source (~8% of petclinic-rest's cold AOT step in-process).
private string platformInterfacesPath(string sharedCache, string environment)
{
    import std.path : buildPath;
    import flint_tool.support.files : sha256Hex;

    return buildPath(sharedCache, "interfaces", sha256Hex(cast(const(ubyte)[]) environment) ~ ".json");
}

/// The platform modules a shared entry records for this environment, into `state`; nothing if it is missing,
/// damaged or another environment's.
private void readPlatformInterfaces(string path, string environment, ref State state)
{
    import std.file : exists, readText;
    import std.json : JSONException, JSONType, parseJSON;

    if (!exists(path))
        return;
    try
    {
        auto root = parseJSON(readText(path));
        if (root.type == JSONType.object && "environment" in root.objectNoRef
                && root["environment"].type == JSONType.string && root["environment"].str == environment)
            readPlatform(root, state);
    }
    catch (JSONException)
        state.platform = null;
}

/// Seed a fresh state's platform modules from the shared cache; returns how many the state then knows.
private size_t loadPlatformInterfaces(const ref AotRequest request, ref State state)
{
    if (state.platform.length == 0 && request.sharedCache.length)
        readPlatformInterfaces(platformInterfacesPath(request.sharedCache, request.environmentKey),
                request.environmentKey, state);
    return state.platform.length;
}

/// Record the platform modules this run found, with those the shared entry already holds.
private void storePlatformInterfaces(const ref AotRequest request, ref State state)
{
    import std.file : mkdirRecurse;
    import std.json : JSONValue;
    import std.path : dirName;

    if (request.sharedCache.length == 0)
        return;
    const path = platformInterfacesPath(request.sharedCache, request.environmentKey);
    State merged;
    readPlatformInterfaces(path, request.environmentKey, merged);
    foreach (name, ref item; state.platform)
        merged.platform[name] = item;
    mkdirRecurse(dirName(path));
    writeAtomically(path, JSONValue([
        "schema": JSONValue("flint.aot.platform-interfaces/1"),
        "environment": JSONValue(request.environmentKey),
        "platform": platformJson(merged)
    ]).toString);
}

private imported!"std.json".JSONValue platformJson(const ref State state)
{
    import std.json : JSONValue;

    JSONValue[string] modules;
    foreach (name, ref item; state.platform)
        modules[name] = JSONValue([
        "path": JSONValue(item.path),
        "package": JSONValue(item.packageModule),
        "hash": JSONValue(item.hash),
        "imports": JSONValue(item.imports),
        "digest": JSONValue(item.digest)
    ]);
    return JSONValue(modules);
}

/// The project's part of the shared cache (AotRequest.projectCache).
private string projectCacheOf(const ref AotRequest request)
{
    import std.path : buildPath;

    return request.projectCache.length ? request.projectCache : buildPath(request.sharedCache,
            "projects", projectCacheName(request.root));
}

/// The name of a project's part of the shared cache: the first 16 hex digits of the SHA-256 of its root.
string projectCacheName(string root)
{
    import flint_tool.support.files : sha256Hex;

    return sha256Hex(cast(const(ubyte)[]) root)[0 .. 16];
}

/// The shared cache's entry for the generated output of `outputKey` in this project.
private string outputEntry(const ref AotRequest request, string outputKey)
{
    import std.path : buildPath;

    return buildPath(projectCacheOf(request), "outputs", outputKey ~ ".json");
}

/// Keep the generated files, and what the step reports about them, for a later cold build of this project.
private void storeOutput(const ref AotRequest request, string outputKey, const ref AotOutcome outcome)
{
    import std.file : SpanMode, dirEntries, isFile, readText;
    import std.json : JSONValue;
    import std.path : buildPath, relativePath;
    import flint_tool.diagnostics.report : portablePath;

    const directory = buildPath(request.root, aotDirectory);
    JSONValue[string] files;
    foreach (entry; dirEntries(directory, "*.d", SpanMode.depth))
    {
        if (isFile(entry.name))
            files[portablePath(relativePath(entry.name, directory))] = JSONValue(readText(entry.name));
    }
    JSONValue[] diagnostics;
    foreach (ref item; outcome.diagnostics)
        diagnostics ~= JSONValue([
        "code": JSONValue(item.code),
        "message": JSONValue(item.message),
        "file": JSONValue(item.file),
        "line": JSONValue(item.line),
        "warning": JSONValue(item.warning)
    ]);
    JSONValue[string] root;
    root["files"] = JSONValue(files);
    root["application"] = JSONValue(outcome.application);
    root["generated"] = JSONValue(outcome.generated);
    root["removed"] = JSONValue(outcome.removed);
    root["diagnostics"] = JSONValue(diagnostics);
    writeAtomically(outputEntry(request, outputKey), JSONValue(root).toString);
}

/// Write a stored generated output (removing other generated files); false when there is none or it is unreadable.
private bool restoreOutput(const ref AotRequest request, string outputKey, ref AotOutcome outcome)
{
    import std.algorithm.searching : canFind;
    import std.file : SpanMode, dirEntries, exists, isFile, mkdirRecurse, readText, remove;
    import std.json : JSONType, parseJSON;
    import std.path : buildNormalizedPath, buildPath, dirName;
    import flint_tool.engine.aot.plan : Diagnostic;
    import flint_tool.support.files : writeIfChanged;

    const path = outputEntry(request, outputKey);
    if (!exists(path))
        return false;
    string[string] files;
    AotOutcome restored;
    try
    {
        const root = parseJSON(readText(path));
        foreach (name, value; root["files"].objectNoRef)
            files[name] = value.str;
        restored.application = root["application"].str;
        restored.generated = cast(size_t) root["generated"].integer;
        foreach (ref item; root["removed"].arrayNoRef)
            restored.removed ~= item.str;
        foreach (ref item; root["diagnostics"].arrayNoRef)
            restored.diagnostics ~= Diagnostic(item["code"].str, item["message"].str,
                    item["file"].str, item["line"].integer, item["warning"].type == JSONType.true_);
    }
    catch (Exception)
        return false; // unreadable or half-written: generate instead
    const directory = buildPath(request.root, aotDirectory);
    string[] written;
    foreach (name, text; files)
    {
        const target = buildPath(directory, name);
        mkdirRecurse(dirName(target));
        if (writeIfChanged(target, text))
            ++outcome.written;
        written ~= buildNormalizedPath(target);
    }
    if (exists(directory))
    {
        foreach (entry; dirEntries(directory, "*.d", SpanMode.depth))
        {
            if (isFile(entry.name) && !written.canFind(buildNormalizedPath(entry.name)))
                remove(entry.name);
        }
    }
    outcome.application = restored.application;
    outcome.generated = restored.generated;
    outcome.removed = restored.removed;
    outcome.diagnostics = restored.diagnostics;
    return true;
}

/// The shared cache's entry for a model key.
private string sharedEntry(string sharedCache, string key)
{
    import std.path : buildPath;

    // The format is part of the name: an entry of another format is never read as this one.
    return buildPath(sharedCache, "models", key ~ ".r2");
}

/// Take the requested modules' models from the shared cache (`keyed`: their shared-cache keys); the modules
/// left to extract.
private string[] reuseShared(const string[string] roots, scope const string[] requested,
        const string[string] keyed, const string[string] keys, scope const string[] importPaths,
        string cache, ref State state, ref AotOutcome outcome)
{
    if (state.skipSharedReuse)
        return requested.dup;
    string[] modules;
    string[string] reusedAnnotations;
    bool[string] sets;
    foreach (name; requested)
    {
        const sharedKey = name in keyed;
        if (sharedKey is null || !reuseShared(roots[name], name, *sharedKey, keys.get(name, null),
                cache, state, reusedAnnotations, sets))
            modules ~= name;
        else
            outcome.reused++;
    }
    if (reusedAnnotations.length)
    {
        auto merged = loadAnnotations(cache);
        foreach (name, value; reusedAnnotations)
        {
            // A shared set holds every type its extraction compile saw, declared in other modules too: one whose
            // modules' interfaces changed since is left out, so the next extraction describes it afresh.
            string[] declaring;
            string fingerprint;
            if (readFingerprint(value, declaring, fingerprint)
                    && fingerprint == annotationFingerprint(declaring, importPaths, state))
                merged[name] = value;
        }
        state.annotations = saveAnnotations(cache, merged);
    }
    return modules;
}

/// Take a module's model, and the annotation types its extraction announced, from the shared cache.
private bool reuseShared(string sharedCache, string name, string sharedKey, string key, string cache,
        ref State state, ref string[string] annotations, ref bool[string] sets)
{
    import std.file : exists, mkdirRecurse, readText, write;
    import std.json : JSONException, JSONType, parseJSON;
    import std.path : buildPath;

    const path = sharedEntry(sharedCache, sharedKey);
    if (sharedKey.length == 0 || key.length == 0 || !exists(path))
        return false;
    string document;
    string set;
    string hash;
    if (!readSharedModel(path, document, set, hash))
        return false; // unreadable, truncated or corrupt: extract instead
    if (sharedCache ~ set !in sets)
    {
        string[string] found;
        try
        {
            foreach (type, value; parseJSON(readText(annotationSetPath(sharedCache, set))).objectNoRef)
                found[type] = value.str;
        }
        catch (Exception)
            return false;
        foreach (type, value; found)
            annotations[type] = value;
        sets[sharedCache ~ set] = true;
    }
    mkdirRecurse(buildPath(cache, "models"));
    write(modelPath(cache, name), document);
    state.keys[name] = key;
    state.models[name] = hash;
    return true;
}

/// The header line of a shared model entry (format 2: raw, not JSON).
enum sharedModelFormat = "flint.aot.shared-model/2";

/// A shared model entry: the format line, the annotation set's hash, the model's length and SHA-256, then the model
/// document verbatim. Raw, so a reuse copies the document instead of decoding an escaped JSON string.
string renderSharedModel(string document, string annotationSet)
{
    import std.conv : to;
    import flint_tool.support.files : sha256Hex;

    return sharedModelFormat ~ "\n" ~ annotationSet ~ "\n" ~ document.length.to!string ~ "\n" ~ sha256Hex(
            cast(const(ubyte)[]) document) ~ "\n" ~ document;
}

/// Read a shared model entry; false unless every field is present and the document has its recorded length and
/// SHA-256 (a truncated, corrupt or foreign file is a cache miss, never used). `hash` is the document's SHA-256.
bool parseSharedModel(string text, out string document, out string set, out string hash)
{
    import std.conv : ConvException, to;
    import std.string : indexOf;
    import flint_tool.support.files : sha256Hex;

    string[4] fields;
    size_t at;
    foreach (ref field; fields)
    {
        const end = text.indexOf('\n', at);
        if (end < 0)
            return false;
        field = text[at .. end];
        at = end + 1;
    }
    if (fields[0] != sharedModelFormat || fields[1].length == 0)
        return false;
    size_t length;
    try
        length = fields[2].to!size_t;
    catch (ConvException)
        return false;
    if (text.length - at != length)
        return false;
    const body_ = text[at .. $];
    const actual = sha256Hex(cast(const(ubyte)[]) body_);
    if (actual != fields[3])
        return false;
    document = body_;
    set = fields[1];
    hash = actual;
    return true;
}

private bool readSharedModel(string path, out string document, out string set, out string hash)
{
    import std.file : FileException, readText;
    import std.utf : UTFException;

    try
        return parseSharedModel(readText(path), document, set, hash);
    catch (FileException)
        return false;
    catch (UTFException)
        return false;
}

/// Keep a model, with the annotation types of its extraction compile, in the shared cache.
private void storeShared(string sharedCache, string key, string document, string annotationSet)
{
    if (key.length == 0 || annotationSet.length == 0)
        return;
    writeAtomically(sharedEntry(sharedCache, key), renderSharedModel(document, annotationSet));
}

/// Keep the annotation types one extraction compile announced, once, by content: the models of that compile
/// refer to the set by its hash, so a cold build parses each set once. Returns the hash.
private string storeAnnotationSet(string sharedCache,
        const ref imported!"flint_tool.engine.aot.extract".ExtractionResult result, const string[string] known)
{
    import std.file : exists;
    import std.json : JSONValue;
    import flint_tool.support.files : sha256Hex;

    // The types the describer skipped belong to the set too, so a project reusing these models from the shared
    // cache gets every annotation type they reference.
    JSONValue[string] annotations;
    foreach (name, document; known)
        annotations[name] = JSONValue(document);
    foreach (index, ref type; result.annotationTypes)
        annotations[type.name] = JSONValue(result.annotationDocuments[index]);
    const text = JSONValue(annotations).toString;
    const hash = sha256Hex(cast(const(ubyte)[]) text);
    if (!exists(annotationSetPath(sharedCache, hash)))
        writeAtomically(annotationSetPath(sharedCache, hash), text);
    return hash;
}

private string annotationSetPath(string sharedCache, string hash)
{
    import std.path : buildPath;

    return buildPath(sharedCache, "annotations", hash ~ ".json");
}

/// The shared class-presence answers of this environment.
private string presencePath(const ref AotRequest request)
{
    import std.path : buildPath;

    return buildPath(request.sharedCache, "presence", request.environmentKey ~ ".json");
}

private bool[string] loadPresence(const ref AotRequest request)
{
    import std.file : exists, readText;
    import std.json : JSONType, parseJSON;

    bool[string] answers;
    const path = presencePath(request);
    if (!exists(path))
        return answers;
    try
    {
        foreach (name, value; parseJSON(readText(path)).objectNoRef)
            answers[name] = value.type == JSONType.true_;
    }
    catch (Exception)
        return null;
    return answers;
}

/// The probes the shared answers do not settle; the settled ones go into `state`.
private string[] sharedPresence(const ref AotRequest request, scope const string[] probes, ref State state)
{
    const answers = loadPresence(request);
    string[] open;
    foreach (name; probes)
    {
        if (const answer = name in answers)
            state.present[name] = *answer;
        else
            open ~= name;
    }
    return open;
}

private void storePresence(const ref AotRequest request, const bool[string] found)
{
    import std.json : JSONValue;

    JSONValue[string] values;
    foreach (name, answer; loadPresence(request))
        values[name] = JSONValue(answer);
    foreach (name, answer; found)
        values[name] = JSONValue(answer);
    writeAtomically(presencePath(request), JSONValue(values).toString);
}

/// Write through a temporary file and a rename, so a concurrent build never reads half a file.
private void writeAtomically(string path, string text)
{
    import std.conv : to;
    import std.file : mkdirRecurse, rename, write;
    import std.path : dirName;
    import std.process : thisProcessID;

    mkdirRecurse(dirName(path));
    const temporary = path ~ "." ~ thisProcessID.to!string ~ ".tmp";
    write(temporary, text);
    rename(temporary, path);
}

/// The annotation types the describer need not describe again: those the project's cache holds whose fingerprint
/// is current, except the ones declared in the project's own modules, which an edit may change. By name, with their
/// documents.
private string[string] knownAnnotations(string cache, scope const SourceModule[] sources,
        scope const string[] importPaths, ref State state)
{
    bool[string] userModules;
    foreach (ref source; sources)
    {
        if (source.user)
            userModules[source.name] = true;
    }
    string[string] known;
    foreach (name, document; loadAnnotations(cache))
    {
        string[] modules;
        string fingerprint;
        if (!readFingerprint(document, modules, fingerprint))
            continue;
        bool user;
        foreach (module_; modules)
            user = user || (module_ in userModules) !is null;
        if (!user && fingerprint == annotationFingerprint(modules, importPaths, state))
            known[name] = document;
    }
    return known;
}

/// Seed this run's fingerprint hashes with the sources'. When a library annotation's declaration changed (an
/// @AliasFor added, a default changed), the cached models recorded its old shape and its users' extraction keys do
/// not cover a module outside the closure, so every module is extracted again, with no cached or shared annotation
/// types and no shared models.
private void refreshStaleAnnotations(string cache, scope const SourceModule[] sources,
        scope const string[] importPaths, ref State state)
{
    foreach (ref source; sources)
        state.annotationHashes[source.name] = source.hash;
    if (!staleAnnotations(cache, sources, importPaths, state))
        return;
    state.keys = null;
    resetAnnotations(cache);
    state.skipSharedReuse = true;
}

/// Whether a cached annotation type declared outside the project is no longer current: its modules' interfaces
/// changed since it was described, or it was cached before fingerprints.
private bool staleAnnotations(string cache, scope const SourceModule[] sources,
        scope const string[] importPaths, ref State state)
{
    bool[string] userModules;
    foreach (ref source; sources)
    {
        if (source.user)
            userModules[source.name] = true;
    }
    foreach (name, document; loadAnnotations(cache))
    {
        string[] modules;
        string fingerprint;
        if (!readFingerprint(document, modules, fingerprint))
            continue;
        bool user;
        foreach (module_; modules)
            user = user || (module_ in userModules) !is null;
        if (!user && fingerprint != annotationFingerprint(modules, importPaths, state))
            return true;
    }
    return false;
}

/// An annotation type's fingerprint: the interface hashes of the modules its description imports (its declaring
/// module among them), found on the import paths when outside the sources, "?" for one not found. Stored in the
/// type's document as "fingerprint".
private string annotationFingerprint(scope const string[] modules, scope const string[] importPaths, ref State state)
{
    import std.algorithm.sorting : sort;
    import flint_tool.support.files : sha256Hex;

    string[] names = modules.dup;
    sort(names);
    string text = "flint.aot.annotation-fingerprint/1";
    foreach (name; names)
    {
        if (name !in state.annotationHashes)
        {
            SourceModule found;
            state.annotationHashes[name] = findModule(name, importPaths, state, found) ? found.hash : "?";
        }
        text ~= "\n" ~ name ~ "=" ~ state.annotationHashes[name];
    }
    return sha256Hex(cast(const(ubyte)[]) text);
}

/// Stamp every type an extraction compile described with the fingerprint of the interfaces it was described from.
private void stampDescribed(ref imported!"flint_tool.engine.aot.extract".ExtractionResult result,
        scope const string[] importPaths, ref State state)
{
    foreach (index, ref type; result.annotationTypes)
        result.annotationDocuments[index] = stamped(result.annotationDocuments[index],
                annotationFingerprint(type.modules, importPaths, state));
}

/// `document` (an annotation type's JSON object) with its "fingerprint" member set to `fingerprint`.
private string stamped(string document, string fingerprint)
{
    import std.json : JSONException, JSONType, JSONValue, parseJSON;

    try
    {
        auto root = parseJSON(document);
        if (root.type != JSONType.object)
            return document;
        root["fingerprint"] = JSONValue(fingerprint);
        return root.toString;
    }
    catch (JSONException)
        return document;
}

/// An annotation type document's "modules" and "fingerprint" members, from one parse; false for a document that is
/// not an annotation type. A document stored before fingerprints reads an empty fingerprint, never current.
private bool readFingerprint(string document, out string[] modules, out string fingerprint)
{
    import std.json : JSONException, JSONType, parseJSON;

    try
    {
        const root = parseJSON(document);
        if (root.type != JSONType.object || "name" !in root.objectNoRef)
            return false;
        if (const list = "modules" in root.objectNoRef)
            if (list.type == JSONType.array)
                foreach (ref item; list.arrayNoRef)
                    if (item.type == JSONType.string)
                        modules ~= item.str;
        if (const value = "fingerprint" in root.objectNoRef)
            if (value.type == JSONType.string)
                fingerprint = value.str;
        return true;
    }
    catch (JSONException)
        return false;
}

private void resetAnnotations(string cache)
{
    import std.file : exists, remove;
    import std.path : buildPath;

    const path = buildPath(cache, "annotations.json");
    if (exists(path))
        remove(path);
}

/// Annotation types by name, as their JSON documents.
private string[string] loadAnnotations(string cache)
{
    import std.file : exists, readText;
    import std.json : JSONException, JSONType, parseJSON;
    import std.path : buildPath;

    string[string] result;
    const path = buildPath(cache, "annotations.json");
    if (!exists(path))
        return result;
    try
    {
        const root = parseJSON(readText(path));
        if (root.type != JSONType.object)
            return result;
        foreach (name, value; root.objectNoRef)
        {
            if (value.type == JSONType.string)
                result[name] = value.str;
        }
    }
    catch (JSONException)
        return null;
    return result;
}

/// Write the annotation types; their SHA-256.
private string saveAnnotations(string cache, const string[string] annotations)
{
    import std.file : mkdirRecurse, write;
    import std.json : JSONValue;
    import std.path : buildPath;
    import flint_tool.support.files : sha256Hex;

    JSONValue[string] values;
    foreach (name, document; annotations)
        values[name] = JSONValue(document);
    mkdirRecurse(cache);
    const text = JSONValue(values).toString;
    write(buildPath(cache, "annotations.json"), text);
    return sha256Hex(cast(const(ubyte)[]) text);
}
