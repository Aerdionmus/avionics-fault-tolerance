# Phase 4.3 sensitivity-analysis guide

## Purpose

This guide explains how the retained Phase 4.3 deterministic sensitivity
package was produced and how a reviewer can trace its results. It does not
replace the metric specification or eligibility manifest.

## Simulation environment

The recorded campaigns used GHDL 4.1.0 and a conservative VHDL-2002 subset.
Python 3.12.3 was used for campaign configuration, validation, aggregation,
and read-only package generation. GNU Make is installed locally, but this
repository currently has no Makefile. GTKWave is used by the project workflow
for waveform review; GTKWave 3.3.116 was confirmed by `gtkwave --version`.

This package documents the RTL model and declared testbench fault assumptions.
It does not establish physical-hardware behavior or certification.

## Testbench organization

- `testbench/unit/` contains component-level testbenches.
- `testbench/integration/` contains connected-core and profile testbenches.
- `testbench/fault_injection/` is reserved for fault-injection assets.
- `testbench/system/` is reserved for system-level assets.

Unit and integration testbench source closure is assembled by the Python
campaign runner and GHDL invocation. The runner is documented in
`verification/scripts/README.md`. This guide does not claim that the simulation
commands below were rerun during documentation review.

## Evidence generation

A campaign invocation creates one exclusive run directory below
`verification/results/phase43/` or an explicitly selected results root. The
run contains the exact campaign YAML, metadata, GHDL log, event CSV,
transaction CSV, and replica-record CSV. The runner also creates an isolated
`ghdl_work/` directory for compilation; its generated work-library files are
simulator intermediates, not retained release evidence.

Original evidence is distinct from derived analysis. A campaign does not calculate
the ten verification metrics. Evidence retention is incomplete unless run
metadata and the three CSV evidence files remain available and internally
consistent.

## Evidence validation

The read-only validator command is:

```bash
python3 -m verification.scripts.validate_evidence \
  --run-dir verification/results/phase43/<run-id> \
  --report /tmp/<run-id>-validation.json
```

It checks metadata, CSV schemas, relationships, reset semantics, public state
snapshots, and recorded arithmetic. It does not modify the evidence or calculate
metrics. The report path must be new.

## Metric definitions

The authoritative definitions are in
[the Phase 4.2 metric specification](phase-4.2-metric-specification.md).
The ten outputs are:

1. Scenario detection rate
2. Output masking success
3. False-isolation count
4. Detection latency
5. Isolation latency
6. Standby promotion latency
7. Degraded-mode duration
8. Unsafe-valid output count
9. Response completion
10. Model service availability

Metric values preserve units and denominators. Latency values distinguish
rising-edge cycles from inclusive accepted-transaction counts. Counts are not
converted to rates, and rates are not converted to counts.
`NOT_APPLICABLE` remains distinct from a numerical zero.

## Eligibility and denominators

`configs/phase43-eligibility-v1.json` predeclares event and transaction
populations for each approved run. `configs/phase43-sensitivity-matrix.yaml`
selects the fixed 17-run sensitivity campaign. Eligibility is not inferred from
a run's observed outcome.

The D-suppression and W-delay mechanisms must not be pooled:

- D-suppressed data-corruption events are excluded from the B3 single-fault W
  isolation population.
- Timely W-delay events can be excluded from B3 IL when adapted validity occurs
  before the transaction close.
- B2 IL uses a different denominator and includes the three persistent
  data-corruption isolations.

## Metric aggregation

For a successfully validated run:

```bash
python3 -m verification.scripts.aggregate_metrics \
  --run-dir verification/results/phase43/<run-id> \
  --validation-report /tmp/<run-id>-validation.json \
  --eligibility-manifest configs/phase43-eligibility-v1.json \
  --analysis-root verification/results/phase43-analysis/aggregations
```

This command was inspected and was not rerun. It creates an exclusive derived
bundle containing `metrics.json`, `validation_report.json`, and
`eligibility_manifest.json`. Aggregated metric JSON must not be confused with
original evidence.

## Phase 4.3 configuration selection

The approved matrix contains 17 configurations:

- B1 W sensitivity: W=1,2,3.
- B2 W sensitivity at M=2: W=1,2,3.
- B2 M sensitivity at W=2: M=1,2,3,4.
- B3 W sensitivity at M=2, Q=3: W=1,2,3.
- B3 M sensitivity at W=2, Q=3: M=1,2,3,4.
- B3 Q sensitivity at W=2, M=2: Q=1,3,5.

CAL_OFFSET is fixed at 16. The old failed `phase43-b1-w2` run is excluded.

## Reproduce the analysis package

The read-only package verifier is:

```bash
python3 -B \
  verification/results/phase43-analysis/sensitivity-analysis/analyze_phase43_sensitivity.py \
  --verify-existing
```

It rebuilds the expected package in memory and compares it with the existing
generated files. It does not run GHDL, rerun simulations, rerun aggregation,
or modify evidence. Existing outputs are exclusive to normal generation.

## Authoritative Phase 4.3 results

Use the final reconciliation record rather than any earlier executive summary:

- [Final reconciliation](../../verification/results/phase43-analysis/aggregation-audit/phase43-final-reconciliation.md)
- [Aggregation audit](../../verification/results/phase43-analysis/aggregation-audit/phase43-aggregation-audit.md)
- [Sensitivity report](../../verification/results/phase43-analysis/sensitivity-analysis/phase43-sensitivity-analysis.md)

B3 W sensitivity:

| W | SDR | IL |
|---|---|---|
| 1 | 3/3 | 0/3 |
| 2 | 2/3 | 0/2 |
| 3 | 1/3 | 0/1 |

B2 W sensitivity at M=2:

| W | IL |
|---|---|
| 1 | 3/6 |
| 2 | 3/5 |
| 3 | 3/4 |

The D-suppression audit retains 38 promotion opportunities: 36 with actual
populated interval lists and 2 empty lists for M1 W-delay isolation
opportunities. W-delay-induced isolation, M/D-suppression overlay,
primary-Q qualification, and partial-streak restart are separate contexts.

## Limitations

These are deterministic configured simulation observations, not repeated
stochastic trials. No significance, confidence intervals, real-aircraft
generalization, universal optimum, or cross-factor interaction is inferred.
