# Avionics Fault-Tolerance Simulation Framework

**Repository:** `avionics-fault-tolerance`<br>
**Specification baseline:** v0.2 — approved working implementation baseline<br>
**Baseline date:** 2026-12-19<br>
**Implementation status:** RTL implementation authorised; verification in progress.

## Project intent

Develop and evaluate a simulation-first VHDL RTL prototype of a configurable redundancy-management subsystem for an avionics-inspired deterministic sensor-processing workload. The baseline architecture uses three active processing replicas and one warm standby. It focuses on exact-record consensus, diagnosis of a single inconsistent active replica, guarded standby qualification, and repeatable RTL fault-injection experiments.

This is an educational/research prototype. It is not an aircraft system, an FPGA hardware implementation, a safety case, or a certified design. No DO-254, DO-178C, ARP4754A, or ARP4761A compliance is claimed.

## Current phase

**Phase 0 — specification correction and approval.** The v0.2 documents resolve the v0.1 transaction-completion deadlock, define a cycle-level timing contract, and clarify standby qualification. The four outstanding architecture decisions were reviewed and accepted on 2026-12-20.

## Documents

- [System Architecture Specification](docs/architecture/system-architecture-specification.md)
- [System Requirements Specification](docs/requirements/system-requirements-specification.md)
- [Interface Control Document](docs/architecture/interface-control-document.md)
- [Requirements Traceability Matrix](docs/verification/requirements-traceability.csv)
- [Verification and Validation Plan](docs/verification/verification-and-validation-plan.md)
- [Literature Review and Research-Gap Assessment](docs/research/literature-review-and-gap-assessment.md)
- [ADR-0001: Simulation-first toolchain and scope](docs/decisions/ADR-0001-simulation-first.md)
- [Local Development Setup](docs/project/local-development-setup.md)

## Intended toolchain

- VHDL RTL, initially restricted to a conservative VHDL-2002-compatible subset
- GHDL for analysis, elaboration, and simulation
- GTKWave for waveform inspection
- VS Code for editing
- Python for later experiment orchestration and analysis
- Git and GitHub for version control and reproducibility

## Engineering rules

1. No RTL is generated until SAS, SRS, ICD, VVP, and traceability are approved together.
2. Every implemented requirement must map to one or more executable verification cases or an explicitly justified review activity.
3. Fault injection and the golden reference belong in testbench/verification code, not synthesizable operational RTL.
4. A completed transaction and a valid computed result are distinct concepts. Invalid results must still complete and retire their transaction.
5. Simulation evidence must retain configuration, seed, tool version, logs, assertions, and metrics.
6. Do not claim hardware validation, FPGA resource use, timing closure, radiation tolerance, or certification.
7. A simulation pass is evidence only about the RTL model and declared fault assumptions.

## Research position

TMR, spare-channel architectures, fault injection, mismatch diagnosis, and recovery are established research topics. The project must not claim novelty for implementing these features individually. The candidate contribution is a reproducible, configuration-driven RTL experiment workflow and a controlled comparison of static TMR, diagnosis-only TMR, and guarded warm-standby recovery. Novelty remains provisional pending a broader prior-art review.
