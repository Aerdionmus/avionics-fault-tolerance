# Release Artifact Inventory

**Status:** Release contents selected; staging and staged-diff review pending.
**Source baseline:** `e0cf091bfc795f5d581b2e5b64737fe44185fc5e`
**Branch:** `main`

## Repository state reviewed

The checkout was at branch `main`, HEAD
`e0cf091bfc795f5d581b2e5b64737fe44185fc5e`, which matches the approved
Phase 4.3 source baseline. There were no tracked modifications or staged
changes in the review state. The Phase 4.3 eligibility manifest and
`verification/results/phase43-analysis/` were untracked.

The repository size was approximately 22 MB:

| Path | Size |
|---|---:|
| `verification/results/phase42/` | 2.6 MB |
| `verification/results/phase42-analysis/` | 736 KB |
| `verification/results/phase43/` | 2.3 MB |
| `verification/results/phase43-analysis/` | 5.6 MB |

## Current ignore rules

The current `.gitignore` ignores:

- GHDL, VCD, WLF, and simulator artifact formats.
- `build/`, `dist/`, and `results/tmp/`.
- `verification/results/phase42/`
- `verification/results/phase43/`
- `verification/results/phase42-analysis/`
- `*.o`, `*.cf`, Python caches and virtual environments.

It does **not** ignore `verification/results/phase43-analysis/`.
Its generated files were therefore untracked rather than ignored.

## Inventory classification

| Category | Selected treatment |
|---|---|
| RTL, testbenches, specifications, verification scripts and Python tests | Commit |
| Approved sensitivity matrix and eligibility manifest | Commit |
| 17 validation reports and 17 per-run aggregation bundles | Commit all |
| Sensitivity report, five CSV outputs, JSON results and analysis driver | Commit all |
| Two aggregation audit and reconciliation records | Commit |
| Original Phase 4.3 simulation evidence | Commit six approved files from each of 17 runs |
| Python caches, GHDL work-library files and failed development output | Exclude |

## `phase43/` versus `phase43-analysis/`

`verification/results/phase43/` is original campaign evidence:

- campaign YAML;
- run metadata;
- GHDL log;
- `events.csv`;
- `transactions.csv`;
- `replica_records.csv`;
- isolated `ghdl_work/` directory and generated work-library files are excluded from Git.

`verification/results/phase43-analysis/` is derived evidence:

- validation reports;
- per-run `eligibility_manifest.json`, `validation_report.json`, and `metrics.json`;
- aggregation audit and reconciliation records;
- sensitivity report and machine-readable/CSV artifacts;
- read-only analysis driver.

They must not be treated as interchangeable. The evidence directory is ignored
by the current Git rules; the analysis directory is not ignored and can be
committed by an explicit release decision.

## Selected Git inclusion strategy

The selected release contains:

1. Repository RTL, testbenches, specifications and verification scripts.
2. Python tests, including relocation regression tests.
3. README and verification/release documentation.
4. Phase 4.3 sensitivity matrix and eligibility manifest.
5. All 17 validation reports and all 17 aggregation bundles.
6. Both audit records and the complete eight-file sensitivity-analysis package.
7. Six original evidence files from each approved run: 102 files total.

The original Phase 4.3 evidence and its derived analysis are retained together.
The `.gitignore` remains unchanged. Explicit file selection is required for
the ignored original evidence directory.

## Fresh-clone behavior

A fresh clone containing the selected release can inspect all 17 approved
campaigns, their original evidence, validation reports, metric aggregations,
and sensitivity results without an external archive.

Historical metadata retains the absolute paths recorded during the original
simulation environment. The relocation-aware validator checks their internal
consistency without requiring those original paths to exist on the new machine.

This does not imply that historical simulations have been rerun on a fresh
checkout.

## Verification record

| Check | Result |
|---|---:|
| Relocation acceptance and rejection regression tests | Passed |
| Complete Python test suite | 54 tests passed |
| Approved Phase 4.3 evidence validation | 17/17 passed |
| Sensitivity-analysis package verification | Passed |
| `git diff --check` | Clean |

No new GHDL simulation campaign was run during the final documentation review.

## Exclusions

The following remain outside the release selection:

- Superseded failed run `phase43-b1-w2`.
- Generated `ghdl_work/` directories and `work-obj*.cf` files.
- Python caches, virtual environments and bytecode.
- Temporary reports under `/tmp`.
- Phase 4.2 evidence and analysis trees.
- Local backups and editor state.

The excluded files and directories are not deleted.

## Staging status

The release contents have been selected but have not yet been staged or
committed. The exact staged file list and staged diff must be reviewed before
creating the release commit.

No `.gitignore` modification is included.
