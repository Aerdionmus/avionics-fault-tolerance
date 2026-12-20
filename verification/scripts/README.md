# Phase 4.2 campaign runner

The runner executes one existing, fixed B0, B1, B2, or B3 directed suite. The
YAML `scenario_id` is an output label only; it does not select or schedule
faults. Arbitrary fault schedules are not supported.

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

Each configuration has exactly these top-level fields:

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

The `parameters` mapping is profile-specific:

| Profile | Required parameters | Constraints |
|---|---|---|
| B0 | `{}` | Fixed 32-transaction / 256-event harness buffers. |
| B1 | `w` | 1–255; fixed 64-transaction / 2,048-event buffers. |
| B2 | `w`, `m` | W=1–255; M=2–255; the directed suite requires `20 + 3*M <= 785`. |
| B3 | `lane_response_timeout_cycles`, `mismatch_persistence`, `standby_qualify_samples` | W=1–255; M/Q at least 2 and at most 500 individually; enforce `4*M + 4*Q + 39 <= 2048`. |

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

The runner creates a new directory at
`verification/results/phase42/<run_id>/`, copies the exact YAML input to
`campaign.yaml`, writes `run_metadata.json` and `ghdl.log`, and gives GHDL an
isolated `ghdl_work/` directory. It never reuses or overwrites an existing run
directory. A successful simulator exit is followed only by a presence check
for `transactions.csv`, `replica_records.csv`, and `events.csv`. The separate
evidence validator performs schema and integrity checks; metric aggregation is
not implemented.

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
