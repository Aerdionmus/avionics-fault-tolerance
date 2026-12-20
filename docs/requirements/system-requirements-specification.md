# System Requirements Specification (SRS)

**Document ID:** SRS-AVFT-001<br>
**Version:** 0.2 — approved working baseline<br>
**Date:** 2026-12-19<br>
**Status:** Draft for review

## 1. Purpose and scope

Define testable requirements for the simulation-only VHDL prototype described by SAS-AVFT-001. These are prototype requirements, not aircraft-level safety requirements and not evidence of certification compliance.

## 2. Functional requirements

| ID | Requirement | Priority | Verification |
|---|---|---|---|
| FR-001 | The system shall accept a sample request only when `sample_valid` and `sample_ready` are asserted on a rising edge and shall use active-low synchronous reset `rst_n`. | Must | TB-INT-001, TB-INT-017 |
| FR-002 | Four processing replicas shall compute the same deterministic workload from the same captured sample and configuration in fault-free operation. | Must | TB-UNIT-001 |
| FR-003 | A, B, and C shall be the initial active set; D shall be excluded from voting as warm standby. | Must | TB-INT-001 |
| FR-004 | Two records shall be equal only when both are valid and their sequence identifiers and data fields match exactly. | Must | TB-UNIT-002 |
| FR-005 | In triplex mode, a result shall be valid only when at least one pair of active replicas provides an identical valid record for the same sequence. | Must | TB-UNIT-002, TB-INT-002 |
| FR-006 | When exactly one active replica differs or is unavailable while the other two provide a valid matching pair, the system shall identify that replica as the unique outlier candidate. | Must | TB-UNIT-003 |
| FR-007 | A unique outlier shall be reported but shall not be isolated before the configured persistence threshold M is reached. | Must | TB-UNIT-004, TB-INT-006 |
| FR-008 | The system shall isolate an active replica after it is the unique outlier for M consecutive completed triplex transactions. | Must | TB-UNIT-004, TB-INT-002, TB-INT-013 |
| FR-009 | The system shall not infer a correct result when no valid matching pair exists in triplex mode. | Must | TB-UNIT-002, TB-INT-008 |
| FR-010 | After one active replica is isolated, the system shall enter degraded duplex operation using the two remaining active replicas. | Must | TB-INT-002 |
| FR-011 | In degraded mode, a result shall be valid only when both remaining active replicas provide identical valid records for the same sequence; the quality shall be degraded. | Must | TB-INT-003 |
| FR-012 | In degraded mode, disagreement or a missed response deadline shall produce an invalid result response. | Must | TB-INT-003 |
| FR-013 | D shall process the captured input but shall not affect the normal triplex vote before promotion. | Must | TB-INT-001 |
| FR-014 | D shall be eligible for promotion only after matching both surviving active replicas for Q consecutive completed post-isolation transactions. | Must | TB-UNIT-005, TB-INT-004 |
| FR-015 | A failed, missing, late, invalid, or mismatching standby qualification transaction shall reset the qualification streak. | Must | TB-UNIT-005, TB-INT-005 |
| FR-016 | Promotion shall update the active set atomically at the response-closing edge of the Q-th qualifying transaction. | Must | TB-INT-004 |
| FR-017 | After promotion, the isolated replica shall remain quarantined and D shall become active; no standby remains. | Must | TB-INT-004 |
| FR-018 | The system shall expose persistent system mode, active/suspect/isolated masks, standby readiness, response validity, and response quality. | Must | TB-INT-001 |
| FR-019 | Testbench fault injection shall be separated from synthesizable operational RTL. | Must | Static review |
| FR-020 | A testbench-side golden model shall calculate expected outputs independently of the DUT implementation. | Must | TB-UNIT-001, TB-INT-001 |
| FR-021 | The experiment configuration shall support static TMR, diagnosis-only TMR, and triplex-plus-warm-standby profiles. | Should | TB-SW-001 |
| FR-022 | The experiment runner shall record configuration, random seed, simulator command/version, simulation result, and metrics for every run. | Should | TB-SW-002 |
| FR-023 | Under normal operation, every accepted request shall produce exactly one response record, including when no trustworthy result exists; response completion is governed by `response_valid`/`response_ready` and shall not depend on `result_valid`. If synchronous active-low reset is sampled before the response handshake is consumed, reset may abort the pending transaction or clear the unconsumed response, and that reset-aborted request is exempt from the normal response-completion obligation. Reset shall clear `response_valid` to `'0'`, `response_sequence_id` to `x"0000"`, `result_valid` to `'0'`, `result_data` to `x"0000"`, `result_quality` to `RESULT_QUALITY_NOMINAL`, `diagnostic_event` to `'0'`, `outlier_id_valid_out` to `'0'`, and `outlier_id_out` to `"00"`; no pre-reset response may reappear after reset release. | Must | TB-UNIT-006, TB-UNIT-007, TB-INT-003, TB-INT-008, TB-INT-016, TB-INT-017 |
| FR-024 | While synchronous reset is inactive, all response fields shall remain stable while `response_valid=1` and `response_ready=0`, until the response handshake is consumed. Synchronous reset may clear an unconsumed response as specified by FR-023. | Must | TB-UNIT-006, TB-INT-016 |
| FR-025 | A late replica response shall not alter a closed response or be attributed to a later transaction. | Must | TB-UNIT-007, TB-INT-014, TB-INT-017 |
| FR-026 | Before isolation, D shall be shadow-monitored without accumulating a promotion qualification streak. | Must | TB-INT-001 |
| FR-027 | The Q-th qualifying transaction shall be returned as degraded; the promoted active set shall apply to the next accepted transaction. | Must | TB-INT-004 |

## 3. Non-functional requirements

| ID | Requirement | Priority | Verification |
|---|---|---|---|
| NFR-001 | RTL numeric operations shall use `ieee.numeric_std` and standard IEEE logic packages only. | Must | Static review/compile |
| NFR-002 | The initial codebase shall target a conservative VHDL-2002-compatible subset. | Must | Compile |
| NFR-003 | The design shall be partitioned into independently testable entities with explicit interfaces. | Must | Architecture/code review |
| NFR-004 | The default regression shall be deterministic; random campaigns shall record and replay their seed. | Must | TB-SW-004 |
| NFR-005 | Failed assertions, compile errors, and designated fatal warnings shall fail the regression command. | Must | CI/local regression |
| NFR-006 | Simulation output shall be machine-readable (CSV or JSON) and retained with the run configuration. | Should | TB-SW-003 |
| NFR-007 | No implementation claim shall imply physical FPGA validation, hardware timing, area, power, radiation immunity, or certification. | Must | Documentation review |
| NFR-008 | The repository shall provide one documented command for the baseline compile/test flow once RTL exists. | Should | Clean-checkout test |

## 4. Interface and data requirements

- Data width: 16 bits.
- Sequence identifier: unsigned 16-bit tag, unique within a campaign. Sequence wraparound is excluded in v0.2.
- Every accepted request carries a distinct sequence identifier.
- `response_valid` is authoritative for response-record availability and handshake.
- `result_valid` is authoritative for result trustworthiness. `result_data` is ignored unless `result_valid=1`.
- `result_quality`: `00` nominal, `01` degraded, `10` invalid, `11` reserved.
- Initial defaults: M=2, Q=3, response timeout=2 cycles, CAL_OFFSET=16.
- Workload: `min(sample_data + CAL_OFFSET, 65535)`, with unsigned saturating arithmetic and an extended intermediate width.
- CAL_OFFSET legal range: 0..65535.

## 5. Fault assumptions and limitations

The initial protection claim is limited to one inconsistent active replica when the other two active replicas provide an identical valid record for the same sequence. The design does not claim to tolerate two faulty active replicas, shared common-mode faults, voter faults, Management Unit faults, or arbitrary Byzantine behaviour at system level.

## 6. Acceptance criteria

The simulation prototype is acceptable only when:

1. All mandatory functional requirements have passing linked tests or approved static-review evidence.
2. Under normal operation, every accepted request produces exactly one response, including no-consensus and unavailable outcomes; this obligation is independent of `result_valid`. A request aborted by synchronous reset before its response handshake is consumed is exempt. Reset clears `response_valid` and response fields to their specified reset values, and no pre-reset response reappears after reset release.
3. No invalid consensus outcome produces `result_valid=1`.
4. Single-replica transient faults are masked under the declared assumptions.
5. A persistent unique outlier is isolated exactly at the M-th consecutive unique-outlier transaction.
6. No isolation occurs from an ambiguous all-different transaction.
7. Standby promotion does not occur before Q consecutive post-isolation qualifying transactions.
8. A failed qualification transaction resets the streak.
9. The Q-th qualification response is degraded; the next transaction uses the promoted active set.
10. After promotion, exactly three replicas participate in voting and the former replica remains quarantined.
11. Response fields remain stable under backpressure; late results cannot contaminate later transactions; synchronous reset clears an unconsumed response and prevents it from reappearing after reset release.
12. Results are reproducible from a clean checkout with recorded tool versions, commands, configurations, and seeds.
13. Limitations and unprotected components are clearly documented.

## 7. Integration contract status and pending decisions

This section is informative and does not add or revise a functional requirement.

The approved operational integration path uses `active_set_voter` for the supported four-bit active masks. `consensus_unit` remains an independently tested A/B/C-only legacy component and is not instantiated in that path. The integration contract, including top-level signal mapping, derived control signals, shared transaction-closing edge, and integration scenarios, is documented in the ICD and VVP.

Automatic reintegration and automatic second-fault isolation after D is promoted remain outside the v0.2 implementation scope.

Recovered-triplex response quality remains an **open architectural decision**, not an approved requirement:

| Recovered B/C/D outcome | Proposed quality (pending approval) |
|---|---|
| Unanimous valid agreement | `NOMINAL` |
| Unique outlier with a valid matching pair | `DEGRADED` |
| No consensus | `INVALID` |

The recovered-quality proposal below does not change existing FR text or FR-to-test mappings. Before adopting it, approve the policy, decide whether to add or amend a requirement, and update the requirements-to-tests traceability and Response Supervisor unit/integration verification accordingly. In particular, FR-008's scope (“triplex transactions”) must be explicitly resolved against the no-second-fault-isolation boundary; this note does not reinterpret or amend FR-008.
