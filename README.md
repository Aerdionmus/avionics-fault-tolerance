# Avionics Fault-Tolerance Simulation Framework

**Repository:** `avionics-fault-tolerance`

**Specification baseline:** v0.2, approved working implementation baseline

**Implementation baseline:** `e0cf091bfc795f5d581b2e5b64737fe44185fc5e`
**Current status:** implementation and verification phases complete; release candidate prepared; commit review complete

## Project overview

This repository contains a simulation-first VHDL prototype of a configurable
redundancy-management subsystem for an avionics-inspired deterministic
sensor-processing workload. The baseline model uses three active processing
replicas and one warm standby replica. It investigates exact-record voting,
fault detection and isolation, degraded operation, output correctness and
masking, and guarded standby qualification and promotion.

The workload is a synthetic saturating offset addition. It is not a flight
model, operational aircraft subsystem, FPGA implementation, or safety case.
The retained results describe the declared VHDL model and testbench fault
assumptions only.

## Engineering objectives

- Exercise deterministic redundant processing across one clock domain.
- Compare output masking, detection, isolation, degradation, qualification,
  and promotion behavior.
- Preserve separate cycle and accepted-transaction latency definitions.
- Run repeatable, configuration-controlled fault campaigns.
- Retain machine-readable evidence, validation reports, and metric
  denominators.
- Analyze controlled W/M/Q parameter sensitivity without inferring real
  aircraft reliability or certification properties.

## Architecture

The core data path is `avft_core`, with separate components for transaction
capture and timeout, replica processing, full-record voting, mismatch
diagnosis, persistent mode and role management, standby qualification, and
response completion.

| Area | Implemented responsibility |
|---|---|
| Processing | `processing_replica` performs the saturating deterministic offset transform. |
| Transaction timing | `transaction_controller` captures requests, sequences transactions, applies collection timeout, and coordinates response retirement. |
| Consensus | `active_set_voter` is the operational exact-record voter. `consensus_unit` is a separately tested legacy A/B/C comparison component and is not in the integrated path. |
| Fault diagnosis | `mismatch_monitor` applies persistence filtering to unique outlier events. |
| Redundancy management | `management_unit` owns active, suspect, isolated, degraded, and recovered modes and replica masks. |
| Standby recovery | `standby_qualifier` evaluates post-isolation qualifying transaction sequences. |
| Response handling | `response_supervisor` completes one response per accepted request independently of `result_valid`. |

The detailed architecture is in the
[System Architecture Specification](docs/architecture/system-architecture-specification.md),
interface contract in the
[Interface Control Document](docs/architecture/interface-control-document.md),
and requirements in the
[System Requirements Specification](docs/requirements/system-requirements-specification.md).

## Toolchain

Verified or retained evidence:

- GHDL 4.1.0, confirmed in the Phase 4.1 and Phase 4.3 evidence records.
- Python 3.12.3, confirmed by local version and retained aggregation provenance.
- GNU Make 4.3, confirmed locally, but this checkout has no Makefile or project Make targets.
- GTKWave 3.3.116, confirmed by `gtkwave --version`.

## Repository structure

- `rtl/`: VHDL types and redundancy-management components.
- `testbench/unit/`: component-level testbenches.
- `testbench/integration/`: connected integration and fault-adapter testbenches.
- `docs/`: architecture, requirements, verification, project, and decision records.
- `verification/scripts/`: campaign runner, evidence validation, and metric aggregation.
- `configs/`: approved campaign configurations and eligibility/manifests.
- `tests/python/`: Python configuration, runner, validator, and aggregator tests.
- `verification/results/`: retained source evidence, validation and aggregation outputs,
  and the Phase 4.3 sensitivity-analysis package and read-only driver.

## Build and verification instructions

There is currently no tracked Makefile. Consequently, no `make build`,
`make test`, or equivalent project targets should be assumed.

### Python software tests

Executed during final release review: 54 tests passed:

```bash
python3 -m unittest discover -s tests/python -p 'test_*.py'
```

This is the repository's standard-library test discovery shape. It exercises
Python configuration and evidence/aggregation software; it is not a VHDL build.

### Campaign execution

The campaign runner is the reviewed CLI for a fixed B0-B3 or approved Phase 4.3
configuration. A campaign invocation executes GHDL and generates evidence under
the selected results root:

```bash
python3 -m verification.scripts.run_campaign \
  --config configs/phase43-sensitivity-matrix.yaml \
  --matrix-entry B2-W2-M2 \
  --results-root verification/results/phase43
```

This command was inspected but not executed. It creates a new run directory,
copies campaign configuration, invokes GHDL, and writes metadata and CSV/log
outputs. See [the verification script guide](verification/scripts/README.md).

### Evidence validation

Validation is read-only with respect to evidence:

```bash
python3 -m verification.scripts.validate_evidence \
  --run-dir verification/results/phase43/<run-id> \
  --report /tmp/<run-id>-validation.json
```

The report path must not already exist. This command was inspected, not executed.

### Metric aggregation

Aggregation does not modify source evidence:

```bash
python3 -m verification.scripts.aggregate_metrics \
  --run-dir verification/results/phase43/<run-id> \
  --validation-report /tmp/<run-id>-validation.json \
  --eligibility-manifest configs/phase43-eligibility-v1.json \
  --analysis-root verification/results/phase43-analysis/aggregations
```

The command's outputs must be exclusive. It was inspected, not rerun.

### Phase 4.3 analysis package verification

The package verification is read-only:

```bash
python3 -B \
  verification/results/phase43-analysis/sensitivity-analysis/analyze_phase43_sensitivity.py \
  --verify-existing
```

This command passed in the final package reconciliation. It does not rerun
simulations or metric aggregation.

## Verification status

| Phase | Description |
|---|---|
| Phase 1 | Architecture and specification. |
| Phase 2 | RTL implementation and unit verification. |
| Phase 3 | Integration verification. |
| Phase 4.1 | Directed fault and transition verification. |
| Phase 4.2 | Metrics, instrumentation, evidence validation, and aggregation. |
| Phase 4.3 | Deterministic parameter sensitivity analysis across 17 approved configurations. |

Authoritative Phase 4.3 review artifacts:

- [Final reconciliation](verification/results/phase43-analysis/aggregation-audit/phase43-final-reconciliation.md)
- [Aggregation audit](verification/results/phase43-analysis/aggregation-audit/phase43-aggregation-audit.md)
- [Sensitivity report](verification/results/phase43-analysis/sensitivity-analysis/phase43-sensitivity-analysis.md)
- [Run summary](verification/results/phase43-analysis/sensitivity-analysis/phase43-run-summary.csv)
- [Controlled contrasts](verification/results/phase43-analysis/sensitivity-analysis/phase43-controlled-contrasts.csv)
- [Event-level analysis](verification/results/phase43-analysis/sensitivity-analysis/phase43-event-level-analysis.csv)
- [Promotion opportunities](verification/results/phase43-analysis/sensitivity-analysis/phase43-promotion-opportunities.csv)
- [Degraded-mode analysis](verification/results/phase43-analysis/sensitivity-analysis/phase43-degraded-mode-analysis.csv)
- [Machine-readable results](verification/results/phase43-analysis/sensitivity-analysis/phase43-sensitivity-analysis.json)
- [Reproducible analysis driver](verification/results/phase43-analysis/sensitivity-analysis/analyze_phase43_sensitivity.py)
- [Sensitivity matrix](configs/phase43-sensitivity-matrix.yaml)
- [Eligibility manifest](configs/phase43-eligibility-v1.json)

The 17 approved Phase 4.3 run-evidence bundles are retained in this repository.
GHDL's generated `ghdl_work/` compiler intermediates and the superseded failed
`phase43-b1-w2` run are excluded. The parent evidence directory remains ignored
for future campaign output; newly generated runs are not automatically added.
See [release-artifact inventory](docs/project/release-artifact-inventory.md).

### Phase 4.3 consistency

B2 W isolation and B3 W isolation are separate populations:

- B3 W: W1 SDR 3/3 and IL 0/3; W2 SDR 2/3 and IL 0/2; W3 SDR 1/3 and IL 0/1.
- B2 W at M=2: W1 IL 3/6; W2 IL 3/5; W3 IL 3/4.
- The D-suppression audit retains 38 promotion opportunities: 36 populated
  interval lists and 2 empty lists for M1 W-delay isolation opportunities.

## Technical documents

- [System Architecture Specification](docs/architecture/system-architecture-specification.md)
- [System Requirements Specification](docs/requirements/system-requirements-specification.md)
- [Interface Control Document](docs/architecture/interface-control-document.md)
- [Verification and Validation Plan](docs/verification/verification-and-validation-plan.md)
- [Metric specification](docs/verification/phase-4.2-metric-specification.md)
- [Instrumentation schema](docs/verification/phase-4.2-instrumentation-schema.md)
- [Phase 4.3 verification guide](docs/verification/phase-4.3-sensitivity-analysis.md)
- [Requirements traceability](docs/verification/requirements-traceability.csv)
- [Local development setup](docs/project/local-development-setup.md)
- [Literature review](docs/research/literature-review-and-gap-assessment.md)
- [ADR-0001](docs/decisions/ADR-0001-simulation-first.md)

## Engineering principles and research position

- Every implemented requirement should trace to executable verification or
  an explicitly justified review activity.
- Fault injection and golden-reference behavior belong in testbench and
  verification code, not synthesizable operational RTL.
- Transaction completion and valid computed output are distinct concepts.
- Simulation evidence must retain configuration, tool provenance, logs,
  assertion status, and relevant measurements.
- A simulation pass is evidence only for the declared RTL model and testbench
  fault assumptions.

TMR, spare-channel architectures, fault injection, mismatch diagnosis, and
recovery are established research topics. The project does not claim novelty
for implementing these features individually. Its candidate contribution is
a reproducible, configuration-driven RTL experiment workflow and a controlled
comparison of static TMR, diagnosis-only TMR, and guarded warm-standby recovery.
That contribution remains provisional pending a broader prior-art review.

## Limitations

- This is a simulation-first VHDL prototype, not a flight-hardware demonstration.
- No FPGA resource use, timing closure, radiation testing, or environmental
  qualification is claimed.
- The project is not certified avionics software and makes no claim of
  DO-178C, DO-254, ARP4754A, or ARP4761A compliance.
- The simulation results do not establish aircraft-level safety or certification.
- Single-fault and common-mode assumptions do not cover every real system fault.
- Formal verification, hardware validation, safety assessment, independent
  review, fault campaign expansion, and substantial engineering work would be
  required before any real avionics application.
