# ADR-035 — `flint budget` reserves the GC heap before it measures

**Status** Proposed, 2026-12-02. Not adopted. This changes the measurement definition, so it needs the owner's review (AGENTS.md, "CI and evidence integrity").
**Author** flint-aot, at the coordinator's request (owner delegation 94fc1a1b6, which accepted the flint-aot canonical-name entry as it stands and asked for this proposal).
**Reviewers** coordinator and proof-harness for the measurement, plus every owner of an app budget.

## Context

`flint budget` (tools/flint_budget.py) measures instructions per request under callgrind with collections disabled (`--DRT-gcopt=disable:1`). It warms up with two passes over the suite. It then sends each case 8 times, in each of three passes, and keeps each case's cheapest window. With collections off, the heap only grows. Each time it outgrows its pools, druntime creates a new pool. That costs about 5,000 to 10,000 instructions per request for one window, mostly in `memset` from clearing the new pool, `_int_malloc`, `GCBits.setRange` and `Pool.initialize`. The cost lands in whichever case happens to cross the pool boundary.

Taking the cheapest of three windows does not remove the pool cost. Each pass over the suite allocates about the same bytes, so the crossing tends to land in the same case, or in a neighbour, in every pass.

When a change alters how much the heap holds, even by shrinking it, the crossing moves to a different case. One case then looks more than 1% worse, and a neighbouring case looks better by about the same amount. Nothing per request changed in either.

### The case that prompted this

The train returned the flint-aot canonical-name entry on 2026-11-27 at 22:05 EST:

| Case | main | candidate | delta | tolerance |
| --- | ---: | ---: | ---: | ---: |
| owners by last name | 290,426 | 295,356 | +1.70% | 1.00% |
| update owner pet | 562,728 | 569,204 | +1.15% | 1.00% |

In the same run, list owners was −4,997, add pet: unknown pet type −8,787 and list visits −9,829. The petclinic total over all 109 cases was −0.07%, and GC calls per case were identical.

Under gdb with collections disabled, the candidate held 149,152 fewer GC bytes after startup: 3,348,784 → 3,199,632 B, the same on two runs each. A smaller heap crosses the next pool boundary one case later.

The same binaries, measured interleaved on venus (instructions per request):

| Case | GC options | main → candidate, round 1 | main → candidate, round 2 |
| --- | --- | ---: | ---: |
| update owner pet | `disable:1` | 588,079 → 588,832 | 578,321 → 588,073 (+1.69%) |
| update owner pet | `disable:1 initReserve:128` | 581,829 → 579,082 (−0.47%) | 579,161 → 581,244 (+0.36%) |
| owners by last name | `disable:1 initReserve:128` | 307,968 → 308,297 (+0.11%) | 309,331 → 309,977 (+0.21%) |

In the window with the extra cost, the per-function diff was all pool creation: `__memset_avx2_unaligned_erms` +5,150 per request, `_int_malloc` +1,130, `GCBits.setRange` +642, `Pool.initialize` +205.

## Decision (proposed)

`flint budget` launches the app with `--DRT-gcopt=disable:1 initReserve:<N>`. N is large enough that the heap never creates a pool after startup during warm-up and the three measured passes.

1. **Size of N.** Record the heap's high-water mark at the end of a full run, using the existing gdb probe of `bytesAllocated` or a new druntime stats dump at exit. Set N to twice that, rounded up to a power of two in MB. venus used 128 MB for petclinic-rest. A single N per app goes in the app's `budgets.json` next to its runner class, so a change to N is a budget change.
2. **Self-check.** After the run, the tool reads `GC.stats` (or the probe) and fails the measurement with exit 2 if a pool was created after startup. A run whose reserve proved too small is then a measurement error, not a regression.
3. **Remeasure both sides.** Reserving changes absolute counts: the venus suite moved from 36.52M to 36.17M instructions on main. Every app's instruction budgets and per-case tolerances are re-recorded with `--update --repeat 5` in the same commit. Main is measured the same way in the train's interleaved A/B, so the candidate never sets its own baseline.
4. **Unchanged.** Allocation and byte budgets (policy/request-allocations.json) still come from the in-process gate, and startup GC bytes stay visible there. The tool still uses one reactor, a three-window minimum, eight requests and two warm-up passes. Workload, tolerances and the comparator are not changed.

## Alternatives considered

- **Leave the definition alone, and let owners accept pool-placement shifts case by case.** This is what decision 94fc1a1b6 did for this entry. It costs a diagnosis each time, and it penalises changes that shrink the heap.
- **Subtract the GC pool functions from each case's callgrind total.** This is precise, but it hides real pool work from a change that does allocate more per request.
- **Judge such shifts by the suite total.** Paired +/− cases with an unchanged total can be recognised, but a rule like that is easier to game than a fixed reserve.
- **Pre-grow the heap with one throwaway allocation before warm-up.** This needs an app or framework hook. initReserve is a druntime option the tool already passes through.

## Consequences

- A change that only moves the heap boundary no longer fails a per-case budget. A change that allocates more per request still shows its GC cost in the allocation budgets.
- The measured process reserves N MB more virtual memory. That is acceptable on the runners, which already pin and hold the CPU.
- Open question for review: the venus run with the reserve still showed one case, "path outside the context path", swinging +5.7% then −5.5% between rounds. Before adoption, confirm whether that case has a separate source of noise (a periodic event) or whether the reserve was too small for it.
