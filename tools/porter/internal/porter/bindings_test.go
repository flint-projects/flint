// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"os"
	"strings"
	"testing"

	"flint/tools/porter/internal/body"
)

// Rows as the engine workstreams wrote them (coordinator/engine-concurrency, -io, -locale, -security), against
// module texts that declare what they name.
var bindingModules = map[string]string{
	"flint.java.util.concurrent.locks.internal.parking": `module flint.java.util.concurrent.locks.internal.parking;
void parkCurrent(bool isAbsolute, long time) @trusted { }
package(flint.java) void unparkThread(Thread thread) nothrow { }
Any blockerOf(Thread thread) nothrow { return Any.init; }
`,
	"flint.engine.aot.clock": "module flint.engine.aot.clock;\nlong currentTimeMillis() nothrow @nogc @safe { return 0; }\n",
	"flint.java.util.internal.locale.provider": `module flint.java.util.internal.locale.provider;
struct LocaleId { static LocaleId of(Locale l) { return LocaleId.init; } }
bool formatAdapterIsCompat(LocaleId id) pure nothrow { return false; }
`,
	"flint.java.security.internal.getinstance": "module flint.java.security.internal.getinstance;\nService getService(ServiceType t, string a) { }\n",
	"flint.conc.parklock":                      "module flint.conc.parklock;\nvoid monitorWait(Object o, long ms) @safe { }\n",
}

func resolveRow(key string, b *Binding) (*resolvedBinding, error) {
	return resolveBinding(key, b, func(m string) string { return bindingModules[m] },
		func(name string) (string, error) {
			if name == "Thread" {
				return "Thread", nil
			}
			return "", fmt.Errorf("unmapped %s", name)
		})
}

func TestEngineBindingRowsResolveOrSayWhyNot(t *testing.T) {
	parking := "flint.java.util.concurrent.locks.internal.parking"
	for key, c := range map[string]struct {
		b    Binding
		want string
	}{
		"jdk.internal.misc.Unsafe#park(boolean,long)": {Binding{D: parking + ".parkCurrent", Module: parking,
			Args: "$1, $2"}, "parkCurrent($1, $2)"},
		"java.lang.VirtualThreads#park()": {Binding{D: parking + ".parkCurrent", Module: parking,
			Args: "false, 0L"}, "parkCurrent(false, 0L)"},
		"jdk.internal.misc.Unsafe#unpark(Object)": {Binding{D: parking + ".unparkThread", Module: parking,
			Args: "cast(Thread) $1"}, "unparkThread(cast(Thread) $1)"},
		"java.lang.Object#wait(long)": {Binding{D: "flint.conc.parklock.monitorWait", Module: "flint.conc.parklock",
			Args: "$0, $1"}, "monitorWait($0, $1)"},
		"java.lang.System#currentTimeMillis()": {Binding{D: "flint.engine.aot.clock.currentTimeMillis",
			Module: "flint.engine.aot.clock"}, "currentTimeMillis()"},
		"sun.util.locale.provider.LocaleProviderAdapter#getAdapter(Class,Locale)": {Binding{
			D:      "flint.java.util.internal.locale.provider.formatAdapterIsCompat",
			Module: "flint.java.util.internal.locale.provider", Args: "LocaleId.of($2)"},
			"formatAdapterIsCompat(LocaleId.of($2))"},
		"javax.crypto.JceSecurity#canUseProvider(Provider)": {Binding{D: "true",
			Module: "flint.java.security.internal.getinstance"}, "true"},
	} {
		r, err := resolveRow(key, &c.b)
		if err != nil || r.template != c.want {
			t.Errorf("%s: %v %v", key, r, err)
		}
	}
	r, _ := resolveRow("jdk.internal.misc.Unsafe#park(boolean,long)", &Binding{D: parking + ".parkCurrent",
		Module: parking, Args: "$1, $2"})
	if r.returns != body.TVoid || len(r.imports) != 1 || r.imports[0] != [2]string{"parkCurrent", parking + ".parkCurrent"} {
		t.Error(r)
	}
	for key, c := range map[string]struct {
		b   Binding
		why string
	}{
		"sun.security.jca.GetInstance#getInstance(String,Class,String)": {Binding{D: "getService",
			Module: "flint.java.security.internal.getinstance", Args: "(ServiceType.<type>, algorithm) -> Service"},
			"is not a machine template"},
		"java.io.FileDescriptor#sync0()": {Binding{D: "flint.os.file.syncFile", Module: "flint.os.file",
			Args: "fd"}, "module flint.os.file is not in the tree"},
		"x.Y#gone()": {Binding{D: "vanished", Module: parking}, "declares no vanished"},
		"sun.security.jca.GetInstance#getInstance(Service,Class)": {Binding{D: "new Engine<Type>Spi(service.entry)",
			Module: "flint.java.security.internal.keypairgenerators, .keyfactories"}, "is not one D module"},
	} {
		if _, err := resolveRow(key, &c.b); err == nil || !strings.Contains(err.Error(), c.why) {
			t.Errorf("%s: %v", key, err)
		}
	}
}

// TestBindingsV2ItemsSpellV1Templates: v2's argument items load as the D text v1's templates were, and a row the
// porter can't translate through yet says why.
func TestBindingsV2ItemsSpellV1Templates(t *testing.T) {
	path := t.TempDir() + "/engine-bindings.json"
	text := `{"schema": "flint.engine-bindings/2", "bindings": {
  "a.B#park()": {"d": "parkCurrent", "module": "m", "args": [false, {"long": 0}]},
  "a.B#of(Locale)": {"d": "f", "module": "m", "args": [{"call": "LocaleId.of", "args": ["$1"]}, {"cast": "Thread", "of": "$0"}, null, 7, "s\"q"]},
  "a.B#none()": {"d": "true", "module": "m", "args": []},
  "a.B#fd()": {"d": "f", "module": "m", "args": [{"field": "fd"}]},
  "a.B#clamp()": {"d": "f", "module": "m", "args": [], "result": {"clamp": [0, 1]}},
  "a.B#doc()": {"d": "f", "module": "m", "status": "doc", "prose": "fd, a one-byte buffer"}}}`
	if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	b := LoadBindings(path)
	for key, want := range map[string]string{"a.B#park()": "false, 0L",
		"a.B#of(Locale)": `LocaleId.of($1), cast(Thread) $0, null, 7, "s\"q"`, "a.B#none()": ""} {
		if b[key].Args != want || b[key].Waits != "" {
			t.Errorf("%s: %q %q", key, b[key].Args, b[key].Waits)
		}
	}
	for key, why := range map[string]string{"a.B#fd()": `{"field": "fd"}`, "a.B#clamp()": "result rule",
		"a.B#doc()": "status doc): fd, a one-byte buffer"} {
		if !strings.Contains(b[key].Waits, why) {
			t.Errorf("%s: %q", key, b[key].Waits)
		}
		if _, err := resolveRow(key, b[key]); err == nil || !strings.Contains(err.Error(), why) {
			t.Errorf("%s: %v", key, err)
		}
	}
}

// TestTheEngineBindingTableLoads: the checked-in table is v2 and every row loads.
func TestTheEngineBindingTableLoads(t *testing.T) {
	b := LoadBindings("../../../../api/port-plan/engine-bindings.json")
	if len(b) == 0 || b["java.lang.VirtualThreads#park()"].Args != "false, 0L" ||
		b["sun.util.locale.provider.LocaleProviderAdapter#getAdapter(Class,Locale)"].Args != "LocaleId.of($2)" {
		t.Error("engine-bindings.json")
	}
}
