# Verification and Validation Plan (VVP)

**Document ID:** VVP-AVFT-001  
**Version:** 0.1 — proposed baseline  
**Date:** 2026-12-19  
**Status:** Draft for review

## 1. Objective

Define how each requirement in SRS-AVFT-001 will be verified using VHDL simulation, assertions, fault injection, and reproducible experiment campaigns. Validation means checking that this prototype meets its stated model and requirements; it does not establish aircraft suitability or certification.

## 2. Verification levels

1. **Static review:** naming, package use, synthesizable/testbench separation, reset/clock discipline, inferred latches, warnings, and requirements traceability.
2. **Unit simulation:** each RTL entity tested independently.
3. **Integration simulation:** voter, mismatch monitor, Management Unit, standby qualifier, and output supervisor connected.
4. **Directed fault injection:** deterministic fault schedule with a known expected result.
5. **Seeded random campaigns:** deterministic pseudo-random scenarios with recorded seeds and replay support.
6. **Optional formal/property checking:** investigated only after the simulation baseline is stable and tool compatibility is demonstrated.

GHDL simulation and VHDL assertions are the required baseline. GHDL's VHDL-2008 support is partial, so the implementation should initially use a conservative VHDL-2002-compatible subset. Formal model checking is not an acceptance dependency.

## 3. Unit test plan

| Test ID | Unit | Stimulus | Expected result |
|---|---|---|---|
| TB-UNIT-001 | Processing replica | Boundary and representative input samples | Deterministic output matches independent golden function |
| TB-UNIT-002 | Consensus unit | All equal; A/B equal; A/C equal; B/C equal; all distinct; invalid record; sequence mismatch | Correct selected complete record or no consensus; never synthesize a hybrid word |
| TB-UNIT-003 | Outlier diagnosis | One unique outlier in each possible replica position | Correct outlier candidate identified |
| TB-UNIT-004 | Mismatch monitor | 1…M-1 consecutive mismatches, clean recovery, then M consecutive mismatches | No premature isolation; counter clears on clean sample; threshold event occurs exactly as specified |
| TB-UNIT-005 | Standby qualifier | Q-1 matching samples, one mismatch, then Q matching samples | No early qualification; mismatch clears window; qualification only after Q consecutive matches |
| TB-UNIT-006 | Output supervisor | Nominal, degraded, no-consensus, unavailable status | Validity and quality flags follow the specified policy |
| TB-UNIT-007 | Timeout/omission monitor | Missing, late, and stale-sequence responses | Deadline and mismatch policy applied deterministically |

## 4. Integration and fault-injection test plan

| Test ID | Scenario | Expected result | Requirements |
|---|---|---|---|
| TB-INT-001 | Fault-free four-replica startup | A/B/C are active; D is standby; nominal outputs match golden model | FR-001–004, FR-013, FR-018, FR-020 |
| TB-INT-002 | One active replica has a persistent stuck-at or arbitrary wrong output | Majority output remains correct while a unique pair exists; outlier isolated at M; system enters degraded mode | FR-005–008, FR-010 |
| TB-INT-003 | Remaining pair disagrees after isolation | Output suppressed; system reports no consensus/unavailable | FR-011–012 |
| TB-INT-004 | Standby agrees with surviving pair for Q consecutive samples | Promotion occurs only after Q; active set returns to three; old replica remains quarantined | FR-014–017 |
| TB-INT-005 | Standby has one mismatch during qualification | Qualification counter resets; no premature promotion | FR-015 |
| TB-INT-006 | One-cycle transient corruption | Wrong replica is masked by the matching pair; no isolation when M > 1 | FR-005–008 |
| TB-INT-007 | Omission/timeout in one active replica | Remaining matching pair may maintain output; omission counted against the missing replica | FR-005–008 |
| TB-INT-008 | All three active records differ | No majority invented; output invalid for the sample | FR-009 |
| TB-INT-009 | Two active replicas share the same wrong value | Demonstrate silent miscorrection possibility; document as outside single-fault guarantee | Limitations |
| TB-INT-010 | Common-mode error affects all replicas | Compare against independent golden model; document that voting may not detect it | Limitations |
| TB-INT-011 | Standby never qualifies | Remain degraded; never promote standby | FR-014–015 |
| TB-INT-012 | Fault in voter or Management Unit | Demonstrate/document baseline single-point-of-failure limitation; no protection claim | Limitations |
| TB-INT-013 | Repeated faults around M threshold | Verify counter reset and no cross-sample contamination | FR-007–008 |
| TB-INT-014 | Sequence wraparound/boundary values | No stale sample is accepted as a current result | Data/interface requirements |

## 5. Required assertions / properties

The implementation should express the following as VHDL assertions where practical, with equivalent testbench checks where simulator limitations apply:

- **P-001:** If `result_valid = 1` in triplex mode, the output record equals a valid matching pair for the same sequence.
- **P-002:** If no valid matching pair exists, `result_valid = 0`.
- **P-003:** An isolated or quarantined replica never participates in voting.
- **P-004:** A one-off mismatch does not isolate a replica when the persistence threshold is greater than one.
- **P-005:** Standby promotion cannot occur before Q consecutive matching qualification samples.
- **P-006:** A failed qualification sample resets the qualification streak.
- **P-007:** In degraded mode, output validity requires agreement from both surviving active replicas and output quality is degraded.
- **P-008:** If degraded replicas disagree, output validity is zero.
- **P-009:** Promotion updates the active mask atomically; no cycle may expose an invalid intermediate membership set.
- **P-010:** The output data is judged only when result_valid is asserted.

## 6. Experimental baselines

- **B0 — Single replica:** Reference behaviour with no redundancy; used only to establish baseline fault exposure.
- **B1 — Static TMR:** Three active replicas with exact full-record consensus; no isolation or spare promotion.
- **B2 — TMR with diagnosis:** Three active replicas with persistence-based outlier diagnosis and isolation; no standby promotion.
- **B3 — Guarded warm standby:** Three active plus one warm standby, with persistence-based isolation and Q-sample spare qualification/promotion.

Comparisons must use identical input vectors and equivalent injected fault schedules wherever the architecture permits.

## 7. Metrics and definitions

- **Scenario detection rate:** detected, correctly classified injected events divided by events pre-classified as detectable under the declared fault model. Report undetected and misclassified events separately.
- **Output masking success:** injected fault intervals for which the output remains valid and equal to the independent golden result, divided by eligible injected-fault intervals.
- **False-isolation count:** healthy replicas isolated in fault-free or non-targeted scenarios.
- **Detection latency:** number of completed sample transactions from injection activation to diagnostic detection; report cycles and samples explicitly.
- **Isolation latency:** number of transactions from fault activation to isolation commit.
- **Promotion latency:** transactions from the isolation event to standby promotion commit.
- **Degraded duration:** transactions spent in degraded mode before promotion or unavailability.
- **Unsafe-valid output count:** transactions where result_valid is asserted but the result differs from the golden result.
- **Service availability in the model:** valid-output transactions divided by total offered input transactions. Report nominal and degraded availability separately.

Do not combine these metrics into one opaque “reliability percentage.” State denominators and excluded scenarios. Common-mode and voter failures are not to be quietly excluded; report them in a separate limitation table.

## 8. Parameter sweeps

After directed tests pass, vary (initial deterministic baseline: M=2, Q=3, response timeout=2 cycles):

- mismatch persistence threshold M in {1, 2, 3, 4};
- standby qualification window Q in {1, 3, 5};
- response timeout in {1, 2, 3} cycles;
- transient fault duration;
- persistent fault onset sample;
- omission duration / response deadline;
- fault target replica;
- single-replica versus multi-replica/common-cause injection.

The experiment runner must preserve the exact YAML configuration and random seed. Start with a deterministic campaign before randomised campaigns.

## 9. Regression and evidence policy

Every run must retain:

- commit hash;
- simulator name and version;
- command line and generics;
- configuration file;
- random seed, if any;
- simulator log;
- assertion summary;
- metrics CSV/JSON;
- waveform file for selected representative failures and passing cases.

A waveform screenshot alone is not sufficient proof of a test pass. The testbench must have assertions and machine-readable pass/fail output.

## 10. Exit criteria for implementation phases

- **Phase 1 (toolchain):** clean checkout, GHDL version shown, GTKWave opens a known waveform, baseline smoke test documented.
- **Phase 2 (TMR):** all consensus unit tests and fault-free integration tests pass.
- **Phase 3 (diagnosis):** mismatch threshold and all directed single-replica fault cases pass.
- **Phase 4 (management):** all specified system-mode transitions pass.
- **Phase 5 (recovery):** standby qualification, failed qualification, and promotion cases pass.
- **Phase 6 (campaigns):** all deterministic campaigns pass; random campaigns replay from seed.
- **Phase 7 (analysis):** metrics are computed from raw run records and independently spot-checked.

## 11. Claims boundary

Results establish only behaviour of the RTL model and the explicitly injected fault models. They do not establish physical FPGA behaviour, radiation reliability, hardware fault coverage, timing closure, power, or certification compliance.
