# Phase 4.2/4.3 campaign runner

The runner executes one existing, fixed B0, B1, B2, or B3 directed suite.
Baseline YAML `scenario_id` is an output label only; it does not select or
schedule faults. Phase 4.3 sensitivity YAML explicitly selects the separate
fixed sensitivity path. Arbitrary fault schedules are not supported.

Install the single Python dependency from the repository root:

```sh
python3 -m pip install -r requirements.txt
```

Use Python 3.10 or newer. The included profile examples can be run separately:

```sh
python3 -m verification.scripts.run_campaign --config configs/phase42-example-b0.yaml
python3 -m verification.scripts.run_campaign --config configs/phase42-example-b1.yaml
python3 -m verification.scripts.run_campaign --config configs/phase42-example.yaml
python3 -m verification.scripts.run_campaign --config configs/phase42-example-b3.yaml
```

The output root defaults to `verification/results/phase42/`, preserving the
Phase 4.2 behavior. Override it with `--results-root PATH`; relative paths are
resolved from the repository root:

```sh
python3 -m verification.scripts.run_campaign \
  --config configs/phase43-sensitivity-matrix.yaml \
  --matrix-entry B2-W2-M3 \
  --results-root verification/results/phase43
```

Baseline configurations use these top-level fields:

```yaml
schema_version: 1
profile_id: B2
scenario_id: B2_DIRECTED_DIAGNOSIS_ISOLATION
cal_offset: 16
parameters:
  w: 2
  m: 2
```

`cal_offset` is an integer from 0 through 65535. `scenario_id` and optional
`--run-id` values must be 1–128 ASCII letters, digits, dots, underscores, or
hyphens, beginning with a letter or digit. Unknown and duplicate YAML fields
are rejected.

An optional `sensitivity_only: true` field opts into the reviewed Phase 4.3
fixed sensitivity path. Omitting it, or leaving it false, preserves baseline
configuration and GHDL command behavior. M=1 and Q=1 are accepted only for
approved sensitivity configurations; baseline restrictions remain unchanged.

The `parameters` mapping is profile-specific:

| Profile | Required parameters | Constraints |
|---|---|---|
| B0 | `{}` | Fixed 32-transaction / 256-event harness buffers. |
| B1 | `w` | 1–255; fixed 64-transaction / 2,048-event buffers. |
| B2 | `w`, `m` | Baseline: W=1–255; M=2–255; directed suite requires `20 + 3*M <= 785`. |
| B3 | `lane_response_timeout_cycles`, `mismatch_persistence`, `standby_qualify_samples` | Baseline: W=1–255; M/Q at least 2 and at most 500 individually; enforce `4*M + 4*Q + 39 <= 2048`. |

The B3 bound follows the current fixed suite's transaction loops and the
testbench's 2,048-transaction, 8,192-replica-record, and 131,072-event buffers.
It is a runner guard against this harness version's buffer overflow, not a
new metric or an arbitrary-scenario facility. Revisit it if the directed suite
or instrumentation capacities change.

Run other profiles by supplying a YAML file with the corresponding
`profile_id` and parameter mapping, for example:

```sh
python3 -m verification.scripts.run_campaign --config <b0-campaign.yaml>
python3 -m verification.scripts.run_campaign --config <b1-campaign.yaml>
python3 -m verification.scripts.run_campaign --config <b2-campaign.yaml>
python3 -m verification.scripts.run_campaign --config <b3-campaign.yaml>
```

The runner creates a new directory at `<results_root>/<run_id>/` (default
`verification/results/phase42/`), copies the exact YAML input to `campaign.yaml`,
writes `run_metadata.json` and `ghdl.log`, and gives GHDL an isolated
`ghdl_work/` directory. It never reuses or overwrites an existing run
directory. A successful simulator exit is followed by presence and data-row
count checks for `transactions.csv`, `replica_records.csv`, and `events.csv`. The separate
evidence validator performs schema and integrity checks. Metric aggregation
consumes only a clean validation report and a predeclared eligibility manifest.

Terminal metadata statuses distinguish configuration, analysis, elaboration,
simulation, and missing-output failures. Partial files and logs are retained.
`assertion_failure_count` counts GHDL output lines matching its
`(assertion error):` or `(assertion failure):` diagnostic format;
`fatal_warning_count` remains JSON `null` because no fatal-warning policy is
defined in this phase.
The result directory is ignored by Git; do not delete run evidence as part of
routine execution.

## Validate completed evidence

Validate a successful run without changing its metadata or CSV files:

```sh
python3 -m verification.scripts.validate_evidence \
  --run-dir verification/results/phase42/<run_id>
```

The command prints a JSON validation report and returns zero only when all
metadata, schema, encoding, transaction/replica/event relationships, reset
semantics, public state snapshots, and recorded arithmetic checks pass. To
retain the report, provide a new path outside the run directory:

```sh
python3 -m verification.scripts.validate_evidence \
  --run-dir verification/results/phase42/<run_id> \
  --report /path/outside/repository/<run_id>-validation.json
```

The legacy positional run-directory form remains supported for compatibility.
Supply exactly one run-directory form: using neither or both is an error.
The report path is created exclusively; existing files are never overwritten.
Validation does not modify run evidence, infer missing values, or calculate any
Phase 4.2 metric.

## Aggregate approved metrics

The deterministic aggregator calculates the MET-AVFT-001 metrics for one
validated run. Eligibility is declared before calculation in
`configs/phase42-eligibility-v1.json`; it is grounded in each fixed harness
schedule, not in observed metric outcomes. The manifest supports explicit
eligible and ineligible events/transactions, structural `NOT_APPLICABLE`
metrics, and `UNRESOLVED` classifications. Missing or inconsistent evidence
is an error, never a zero or an inferred success. `ALL_ACCEPTED` is a compact
manifest selector for per-request measures; it expands against the manifest's
declared transaction count and is checked against the actual transaction
indices.

Generate the validation report outside the read-only run directory. The
aggregator retains a copy of that report and the exact eligibility manifest
alongside `metrics.json` in the durable, ignored analysis location
`verification/results/phase42-analysis/<run_id>/`. Each run-ID directory is
created exclusively; existing analysis results are never overwritten.
Use `--analysis-root <new-root>` to select another analysis root. The optional
`--output` form requires a new `<run_id>/metrics.json` path and cannot be
combined with `--analysis-root`.

```sh
python3 -m verification.scripts.validate_evidence \
  --run-dir verification/results/phase42/<run_id> \
  --report /tmp/<run_id>-validation.json

python3 -m verification.scripts.aggregate_metrics \
  --run-dir verification/results/phase42/<run_id> \
  --validation-report /tmp/<run_id>-validation.json \
  --eligibility-manifest configs/phase42-eligibility-v1.json
```

The aggregator verifies successful run stages, campaign configuration hash,
validation status, exact input CSV hashes, row counts, profile/scenario/run
identity, manifest identity, and approved CSV headers before calculating.
Output creation is exclusive; existing files are not overwritten and metrics
are written outside the source run directory. The analysis bundle contains
`metrics.json`, `validation_report.json`, and `eligibility_manifest.json`.
An explicitly unresolved metric
is retained as `UNRESOLVED`, causes an overall `PARTIAL` result, and makes the
CLI exit nonzero. Validation or evidence-integrity failures produce no metrics
output.

## Deterministic sensitivity-only testbench paths

The B1, B2, and B3 integration testbenches also provide a separate
`SENSITIVITY_ONLY=true` generic for the Phase 4.3 deterministic sensitivity
stimuli. It selects fixed test sequences in the testbench and does not change
the default baseline suite. Compile the same profile source closure listed in
`ghdl_runner.py`, then elaborate and run the profile top directly, for example:

```sh
ghdl -r --std=02 --workdir=ghdl_work tb_avft_core \
  --assert-level=error \
  -gCAL_OFFSET=16 \
  -gLANE_RESPONSE_TIMEOUT_CYCLES=2 \
  -gMISMATCH_PERSISTENCE=2 \
  -gSTANDBY_QUALIFY_SAMPLES=3 \
  -gSENSITIVITY_ONLY=true
```

For example, use `tb_b1_static_tmr` with `-gW=1`, or
`tb_b2_diagnosis_isolation` with `-gW=2 -gM=3` for the corresponding paths. B3
uses `LANE_RESPONSE_TIMEOUT_CYCLES` for W, `MISMATCH_PERSISTENCE` for M, and
`STANDBY_QUALIFY_SAMPLES` for Q. Keep `CAL_OFFSET=16` for the Phase 4.3 review.
The path checks threshold and state expectations while the existing
instrumentation records actual adapted-valid and transaction-close cycles.

Run a single approved sensitivity configuration through the same retained
campaign workflow by selecting its entry in
`configs/phase43-sensitivity-matrix.yaml`:

```sh
python3 -m verification.scripts.run_campaign \
  --config configs/phase43-sensitivity-matrix.yaml \
  --matrix-entry B2-W2-M1
```

The matrix lists all 17 approved configurations, each with a unique run ID,
fixed profile scenario identity, and `CAL_OFFSET=16`. Run one entry per
invocation; the runner refuses to overwrite an existing run ID. It passes
`-gSENSITIVITY_ONLY=true` only for these explicitly selected sensitivity
entries and retains the exact matrix file and commands in run evidence. The
evidence validator accepts the sensitivity metadata while enforcing the same
CSV schema, event relationships, and transaction consistency. This does not
add eligibility or authorize Phase 4.3 metric aggregation.

For Q=1, a nonzero partial-streak reset is structurally not applicable; the B3
path instead exercises a failed qualification close before the fixed
successful qualification sequence.

The metrics JSON separates `original_evidence` provenance (run metadata,
campaign, validation report, CSV hashes, source commit/worktree state, and
exact GHDL argument vectors) from `aggregation_implementation` provenance
(Python version and SHA-256 hashes for the aggregator, CLI, metric
specification, and eligibility manifest). The false-isolation manifest uses an
explicit default injected-target set plus per-transaction overrides; each run entry
declares its transaction count, and override keys are checked against the
eligible transaction set.

Metric-to-specification mapping (MET-AVFT-001):

| Output metric | Governing definition and eligibility rule |
|---|---|
| Scenario detection rate | Sections 3.2 and 5.1-2 |
| Output masking success | Sections 3.3 and 5.4-5 |
| False-isolation count | Sections 3.4 and 5.5, 5.7 |
| Detection latency | Section 3.5 |
| Isolation latency | Section 3.6 |
| Standby promotion latency and qualification counts | Section 3.7 |
| Degraded-mode duration | Section 3.8 |
| Unsafe-valid output count | Section 3.9 |
| Response production and handshake ratios | Sections 3.10 and 5.3 |
| Model service availability, quality breakdown, correct-result availability | Sections 3.11 and 5.3 |

Ratios with zero denominators are emitted as `NOT_APPLICABLE`, with a null
value and an explicit zero denominator. Detection and isolation latency
summaries include only detected/isolated events; undetected events remain
visible without an invented latency. Reset-aborted requests are retained in
masking and unsafe-output evaluation where applicable, but are excluded only
from the response-completion and model-service denominators specified in
Section 5.3. Degraded cycle sampling excludes cycles where reset was sampled;
transaction sampling uses the recorded pre-close mode and includes only
handshaken transactions with a close observation.

The manifest's B3 masking set includes D-only standby-shadow/qualification
fault transactions where the active output path is expected to remain golden;
it excludes post-isolation active faults without a matching pair and
multi-fault scenarios. These are predeclared from the B3 stimulus and the
output-masking definition, not inferred from whether a response happened to
be correct.
