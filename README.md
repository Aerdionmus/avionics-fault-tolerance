# Avionics Fault-Tolerance Simulation Framework

**Working repository name:** `avionics-fault-tolerance`  
**Status:** Specification and research-baseline stage; no RTL implementation is approved yet.  
**Baseline date:** 2026-12-19

## Project intent

Develop and evaluate a simulation-first, VHDL RTL prototype of a configurable redundancy-management subsystem for an avionics-inspired deterministic sensor-processing workload. The initial architecture uses three active processing replicas and one warm standby replica. The project focuses on exact-word consensus, diagnosis of a single inconsistent replica, guarded standby qualification, and repeatable fault-injection experiments.

This is an educational/research prototype. It is **not** an aircraft system, an FPGA hardware implementation, a safety case, or a certified design. No DO-254, DO-178C, ARP4754A, or ARP4761A compliance is claimed.

## Current phase

Phase 0 — research and engineering specification. Execution is intentionally blocked until the architecture, requirements, and verification plan are reviewed and approved.

## Documents

- [System Architecture Specification](docs/architecture/system-architecture-specification.md)
- [System Requirements Specification](docs/requirements/system-requirements-specification.md)
- [Interface Control Document](docs/architecture/interface-control-document.md)
- [Requirements Traceability Matrix](docs/verification/requirements-traceability.csv)
- [Local Development Setup](docs/project/local-development-setup.md)
- [Verification and Validation Plan](docs/verification/verification-and-validation-plan.md)
- [Literature Review and Research-Gap Assessment](docs/research/literature-review-and-gap-assessment.md)
- [ADR-0001: Simulation-first toolchain and scope](docs/decisions/ADR-0001-simulation-first.md)

## Intended toolchain

- VHDL RTL, using a conservative VHDL-2002-compatible subset
- GHDL for analysis, elaboration, and simulation
- GTKWave for waveform inspection
- VS Code for editing
- Python for later experiment orchestration and analysis
- Git and GitHub for version control and reproducibility

## Engineering rules

1. No generated RTL is accepted without review against the requirements and architecture.
2. Every implemented feature must have one or more verification cases.
3. Fault injection belongs in testbench/verification code, not in synthesizable operational RTL.
4. Simulation results must be reproducible and retain configuration, seed, logs, and metrics.
5. Do not claim hardware validation, FPGA resource use, timing closure, radiation tolerance, or certification.
6. A simulation pass is evidence about the modeled design and fault assumptions only.

## Research position

TMR, spare-channel architectures, fault injection, and FDIR are established research topics. The project must not claim novelty for implementing these features individually. The candidate contribution is a reproducible, configuration-driven RTL experiment workflow and a controlled comparison of static TMR against a guarded spare-admission/recovery policy. Novelty is provisional and requires further prior-art review.
