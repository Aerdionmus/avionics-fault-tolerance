# System Requirements Specification (SRS)

**Document ID:** SRS-AVFT-001  
**Version:** 0.1 — proposed baseline  
**Date:** 2026-12-19  
**Status:** Draft for review

## 1. Purpose and scope

Define testable requirements for the simulation-only VHDL prototype specified in `system-architecture-specification.md`. The SRS does not establish aircraft-level safety requirements or certification compliance.

## 2. Functional requirements

| ID | Requirement | Priority | Verification |
|---|---|---|---|
| FR-001 | The system shall accept a sample request only when `sample_valid` and `sample_ready` are asserted on a rising clock edge; it shall use an active-low synchronous reset (`rst_n`). | Must | TB-INT-001 |
| FR-002 | Four processing replicas shall compute the same deterministic workload from the same input sample and configuration. | Must | TB-UNIT-001 |
| FR-003 | Replicas A, B, and C shall be the initial active set; D shall be excluded from voting as warm standby. | Must | TB-INT-001 |
| FR-004 | A result record shall be considered equal only when both records are valid and their sequence identifiers and data fields match. | Must | TB-UNIT-002 |
| FR-005 | In triplex mode, the consensus unit shall publish a result only when at least one pair of active replicas provides an identical valid record for the same sequence. | Must | TB-UNIT-002 |
| FR-006 | When exactly one active replica is inconsistent with the matching pair, the system shall identify it as an outlier candidate. | Must | TB-UNIT-003 |
| FR-007 | A one-transaction mismatch shall be reported but shall not cause isolation unless the configured persistence threshold is met. | Must | TB-UNIT-004 |
| FR-008 | The system shall isolate an outlier candidate after it remains the unique outlier for M consecutive completed sample transactions. | Must | TB-INT-002 |
| FR-009 | The system shall not infer a correct result when no unique matching pair exists in triplex mode. | Must | TB-UNIT-002 / TB-INT-008 |
| FR-010 | After one replica is isolated, the system shall enter degraded duplex mode using the two remaining active replicas. | Must | TB-INT-002 |
| FR-011 | In degraded mode, output shall be valid only when both remaining active replicas provide identical valid records for the same sequence; the output shall be marked degraded. | Must | TB-INT-003 |
| FR-012 | In degraded mode, disagreement or a missed response deadline shall cause output suppression for that sample. | Must | TB-INT-003 |
| FR-013 | The warm standby shall process the same input stream but shall not affect the normal triplex vote before promotion. | Must | TB-INT-001 |
| FR-014 | The standby shall be eligible for promotion only after matching the two surviving replicas for Q consecutive valid sample transactions. | Must | TB-INT-004 |
| FR-015 | A failed standby qualification sample shall reset the consecutive qualification count. | Must | TB-UNIT-005 |
| FR-016 | Promotion shall update the active set atomically at a defined clock boundary. | Must | TB-INT-004 |
| FR-017 | After successful promotion, the isolated replica shall remain quarantined; automatic reintegration is not required in the initial release. | Must | TB-INT-004 |
| FR-018 | The system shall expose system mode, active-replica mask, suspect mask, isolated mask, output-valid, and result-quality status for verification. | Must | TB-INT-001 |
| FR-019 | Testbench fault injection shall be separated from synthesizable operational RTL. | Must | Code review / repository inspection |
| FR-020 | A testbench-side golden model shall calculate expected outputs independently of the DUT. | Must | Testbench review |
| FR-021 | The experiment configuration shall support at least static TMR and triplex-plus-warm-standby profiles. | Should | Campaign runner tests |
| FR-022 | The experiment runner shall record the configuration, random seed, simulator command/version, simulation result, and metrics for every run. | Should | Campaign runner tests |

## 3. Non-functional requirements

| ID | Requirement | Priority | Verification |
|---|---|---|---|
| NFR-001 | The RTL shall use `numeric_std` for numeric operations and shall not depend on non-standard arithmetic packages. | Must | Static review / compile |
| NFR-002 | The initial codebase shall target a conservative VHDL-2002-compatible subset for portability across GHDL and common commercial simulators. | Must | Compile with selected simulator |
| NFR-003 | The design shall be partitioned into independently testable entities with explicit interfaces. | Must | Architecture/code review |
| NFR-004 | The default regression shall be deterministic. Randomised campaigns shall record and replay their seed. | Must | Repeat-run comparison |
| NFR-005 | A failed assertion, compile error, or unexpected simulator warning designated as fatal shall fail the regression command. | Must | CI/local regression |
| NFR-006 | Simulation output shall be machine-readable (CSV or JSON) and retained with run configuration. | Should | Campaign runner tests |
| NFR-007 | No implementation claim shall imply physical FPGA validation, hardware timing, area, power, radiation immunity, or certification. | Must | Documentation review |
| NFR-008 | The repository shall provide one documented command for the baseline compile/test flow once RTL exists. | Should | Clean-checkout test |

## 4. Interface and data requirements

- Data width baseline: 16 bits.
- Sequence identifier: unsigned 16-bit tag; identifiers must be unique within a campaign, and campaign length must not wrap the sequence space.
- Every accepted input sample must carry a distinct sequence identifier during a test run.
- Output validity is authoritative. The output data bus may contain a benign value when invalid, but consumers and testbenches must ignore it unless `result_valid = 1`.
- Exact consensus is the first-release policy. Approximate numeric consensus is deferred.
- Initial experiment defaults are `M = 2`, `Q = 3`, `LANE_RESPONSE_TIMEOUT_CYCLES = 2`, and `CAL_OFFSET = 16`; these are baseline settings, not optimised values.
- The initial workload is unsigned saturating offset addition: `result = min(sample_data + CAL_OFFSET, 65535)`, with `CAL_OFFSET` initially proposed as 16. The independent golden model shall implement this mathematical definition separately. The workload is synthetic, not an air-data equation.

## 5. Fault assumptions and limitations

The initial protection claim is limited to one inconsistent active replica when the other two active replicas provide an identical valid record for the same sequence. The design does not claim to tolerate two faulty replicas, shared common-mode faults, voter faults, Management Unit faults, or arbitrary Byzantine behaviour at system level.

## 6. Acceptance criteria

The initial implementation is acceptable for the simulation prototype only when:

1. All mandatory functional requirements have linked passing tests.
2. No test reports an unexpected valid output when the architecture has no permitted consensus.
3. Single-replica transient faults are masked under the stated assumptions.
4. Persistent unique outliers are isolated after the specified M-th consecutive mismatch transaction.
5. The standby is not promoted before Q consecutive matching qualification transactions.
6. A failed qualification never promotes the standby.
7. After promotion, exactly three replicas participate in voting and the former replica remains quarantined.
8. Results are reproducible from a clean checkout with recorded tool versions and seeds.
9. Limitations and unprotected components are clearly documented.
