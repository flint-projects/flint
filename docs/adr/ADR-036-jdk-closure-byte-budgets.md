# ADR-036 — JDK link closure: module records count in byte budgets, not baseline rows

**Status** Accepted, owner, 2026-12-02.
**Author** coordinator, workstream W1 of the JDK porter program.
**Supersedes** the module-record part of decision `523bd5bd` (2026-11-28) for budgeted leaves, and the live
first-object allowances of `64f0653bc` (2026-11-26).

## Context

The JDK link-closure gate (`tools/jdk_link_closure.py`, [jdk-port.md](../spring/phase2/jdk-port.md#the-link-closure-gate-built-first))
links one probe per public leaf in O3 and Oz with ThinLTO and attributes every retained `flint.java*` symbol to
its module. Anything outside the probe's declared closure is a violation, unless it is listed in
`framework/java/closure-baseline.json`.

LDC compiles a DUB package in one batch. The package's shared ModuleInfo references, and template instances
such as `RTInfoImpl`, land in the first-sorted object of its archive. A probe that needs one of those symbols
links that object and retains the ModuleInfo of modules it never uses. The gate reports each one as
`undeclared module records <module>`. These rows say nothing about the leaf's own closure. They depend only on
how the package's objects happen to sort, and they made the baseline the bottleneck of the JDK port:

- **Volume.** Before this change the baseline held 2,579 rows, of which 2,576 were
  module records: 1,960 in the flat list and 616 in 16 labelled groups.
  A new JDK type added about 17 rows; the first 31 porter types needed 528.
- **Unrelated probes move.** A new leaf that sorts first in an existing package shifts the package's module
  records into other leaves' probes. The baseline ratchet forbids adding rows to an existing probe, so the
  new leaf could not land without a reviewed exception.
- **Exceptions per edge.** `FIRST_OBJECT_ALLOWANCES` (`64f0653bc`) admitted 14 such edges one at a time, each
  with an exact archive admission and a per-section byte receipt that broke whenever the provider object changed.

Meanwhile 253 of the 284 JDK leaves with executable probes already had a leaf budget in `leaf-budgets.json`.
The budget caps the probe's `incremental_linked_bytes` (loadable section bytes over the control) in O3 and Oz,
and those bytes already include the retained module records and whatever the first object contributed.

## Decision

1. **Module records under a budget are bytes, not violations.** For a probe whose leaf has a row in its
   package's `leaf-budgets.json`, `undeclared module records` findings are removed from the probe's violations.
   The report keeps them visible: per profile under `budgeted_module_records` (module → first symbol), and under
   `module_records` in the budget entry next to the bytes that pay for them.
2. **Hard violations are unchanged.** Undeclared leaves (any code or data symbol of another JDK module), banned
   Phobos families and undeclared data tables still fail, budget or not. The structural import ban is unchanged.
3. **No budget, no change.** A probe whose leaf has no budget row keeps the old rule: its module records are
   violations, and decision `523bd5bd` still lets a new probe that declares `flint.java.lang` seed the known ones.
   Nothing becomes unguarded.
4. **Every probed leaf is budgeted.** The 31 leaves that had probes but no budget get one at their exact
   measured values (no headroom): the largest O3 or Oz `incremental_linked_bytes` across the leaf's probes, and the
   largest joint DMD template count, with `Budget-Raise-Approved: jdk-leaf-rule`. New porter leaves get
   `new-module-rule` rows (measured × 1.10) in the commit that adds their probe.
5. **Baseline rows for budgeted leaves are stale.** Every module-record row, flat or grouped, whose leaf now has
   a budget is removed (2,576 rows; all 16 groups emptied and dropped). The structural gate
   and the link-closure step report any such row as stale, so none can creep back.
6. **First-object allowances are retired.** Every one of the 14 allowance leaves is budgeted, so an allowance no
   longer decides anything: the placed module records are not violations, the placed `RTInfoImpl`, druntime and
   unwind bytes are already in the capped total, and any code from the placed module itself is still an undeclared
   leaf. `FIRST_OBJECT_ALLOWANCES`, `first_object_placement` and the `first_object_contributions` report field are
   removed. `FIRST_OBJECT_ROWS` stays as a literal history table, because the baseline ratchet replays every past
   commit of the baseline and must still accept the rows those allowances seeded. A unit test checks that every
   leaf in that table keeps a budget.
7. **Growth from placement is a measured raise.** When a new leaf moves module records into an existing probe and
   that probe exceeds its cap, the cap is raised in its own commit under `api-growth-rule`, with the measured table
   and trailer. Existing budgets are not raised by this ADR.

## Consequences

- The baseline drops from 2,579 to 3 rows. What remains: the `std.conv` import in `flint.java.lang`, and the `flint.java.util.descriptors` probe's undeclared `flint.java.lang` leaf in O3 and Oz.
- A JDK type lands with one budget row instead of about 17 baseline rows, and a first-object shift shows up as
  bytes in the probes it actually grows, not as a forbidden row.
- `--release` no longer fails on module records of budgeted probes; they are not violations. It still fails on
  every remaining violation and banned import.
- The exact seeds have no headroom. Any growth in those 31 leaves, including a module record moved in by
  a sibling, fails the gate until it is measured and raised.
- The porter's `--settle-probes` reads `new violation` lines. For a budgeted probe it no longer receives
  module-record rows, so it adds undeclared leaves only.
- If the per-source compile scope (decision `ce92c6230`) is adopted later, module records largely disappear and
  the budgets shrink; nothing in this decision needs undoing.

## Verification

`python3 -m unittest tools/test_jdk_link_closure.py` covers the positive case (module records under a budget pass,
and one byte less of budget fails both profiles), the negative case (an undeclared leaf still fails under a
budget), the stale-row report, and the unbudgeted fallback. The definition-of-done `link-closure` step was run for
all 62 `flint:java*` packages; results are in the landing commit.
