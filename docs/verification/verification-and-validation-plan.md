# Verification and Validation Plan (VVP)

**Document ID:** VVP-AVFT-001<br>
**Version:** 0.2 — proposed correction<br>
**Date:** 2026-12-19<br>
**Status:** Draft for review

## 1. Objective

Define verification of SRS-AVFT-001 using VHDL simulation, assertions, fault injection, software tests, and reproducible experiment campaigns. Validation means checking that the prototype meets its declared model and requirements; it does not establish aircraft suitability or certification.

## 2. Verification levels

1. **Static review:** naming, package use, synthesizable/testbench separation, reset/clock discipline, inferred latches, warnings, interface consistency, and traceability.
2. **Unit simulation:** each RTL entity tested independently.
3. **Integration simulation:** transaction controller, replicas, voter, mismatch monitor, Management Unit, standby qualifier, and response supervisor connected.
4. **Directed fault injection:** deterministic fault schedule and known expected results.
5. **Seeded random campaigns:** deterministic pseudo-random scenarios with recorded seeds and replay.
6. **Software tests:** configuration schema, campaign execution, output aggregation, and replay metadata.
7. **Optional formal/property checking:** considered after the simulation baseline is stable; not an acceptance dependency.

GHDL is the required baseline simulator. Use a conservative VHDL-2002-compatible subset. GTKWave is used for waveform inspection; a waveform screenshot alone is not proof of a passing test.

## 3. Unit test plan

| Test ID | Unit | Stimulus | Expected result |
|---|---|---|---|
| TB-UNIT-001 | Processing replica | 0, 1, 65519, 65520, 65535; CAL_OFFSET boundary values | Saturating result matches independent golden function |
| TB-UNIT-002 | Consensus unit | All equal; each matching pair; all distinct; invalid record; stale sequence | Correct complete record or no consensus; never construct a hybrid word |
| TB-UNIT-003 | Outlier diagnosis | Unique outlier in A, B, and C; omission in each position | Correct unique outlier only when other two provide a valid pair |
| TB-UNIT-004 | Mismatch monitor | 1..M-1 outliers, clean reset, then M consecutive outliers; ambiguous all-different | No premature isolation; correct reset and exact threshold event |
| TB-UNIT-005 | Standby qualifier | Q-1 matches, failure, then Q matches; missing/late/mismatch | Failure resets streak; qualification only after Q consecutive qualifying transactions |
| TB-UNIT-006 | Response supervisor | Nominal, degraded, invalid, and backpressured response | Every transaction completes; result_valid independent of response_valid; fields stable until handshake |
| TB-UNIT-007 | Transaction/timeout controller | W=1,2,3; late result; stale sequence; response backpressure | Correct close edge; late result ignored; no transaction overlap or deadlock |

## 4. Integration and fault-injection test plan

| Test ID | Scenario | Expected result | Requirements |
|---|---|---|---|
| TB-INT-001 | Fault-free startup and repeated requests | A/B/C active; D shadow standby; nominal outputs; one response per request | FR-001–004, FR-013, FR-018, FR-020, FR-026 |
| TB-INT-002 | Persistent single active replica corruption | Pair masks fault; same outlier isolated exactly at M; M-th response degraded | FR-005–008, FR-010 |
| TB-INT-003 | After isolation, surviving pair first agrees and then disagrees | Matching pair produces a valid degraded response; disagreement produces a completed invalid response; no deadlock | FR-011–012, FR-023 |
| TB-INT-004 | D matches surviving pair for Q post-isolation transactions | Q-th response degraded; promotion commits at close; next transaction triplex with D | FR-014–017, FR-027 |
| TB-INT-005 | D mismatch/missing/late during qualification | Counter resets; no premature promotion | FR-015 |
| TB-INT-006 | One-transaction transient corruption | Pair masks fault; no isolation for M>1 | FR-005–008 |
| TB-INT-007 | Active replica omission/timeout | Matching pair can establish triplex result; missing replica counted as outlier | FR-005–008 |
| TB-INT-008 | All three active records differ | `response_valid=1`, `result_valid=0`, quality invalid, transaction retires | FR-009, FR-023 |
| TB-INT-009 | Two active replicas share same wrong value | Demonstrate silent miscorrection possibility; report limitation | Limitations |
| TB-INT-010 | Common-mode error affects all replicas | Compare to independent golden model; document voting limitation | Limitations |
| TB-INT-011 | Standby never qualifies | Remain degraded; no promotion | FR-014–015 |
| TB-INT-012 | Voter or Management Unit fault | Document baseline single-point-of-failure limitation; no protection claim | Limitations |
| TB-INT-013 | Fault streak interrupted near M threshold | Verify reset and no cross-sample contamination | FR-007–008 |
| TB-INT-014 | Late/stale response and sequence boundary | Closed response unchanged; stale record not reused; no wraparound claim | FR-025 |

## 5. Required assertions / properties

- **P-001:** If `response_valid=1` and `result_valid=1` in triplex mode, the result equals a valid matching pair for the response sequence.
- **P-002:** If no valid matching pair exists, `result_valid=0`.
- **P-003:** Every accepted request eventually produces exactly one response, including invalid outcomes.
- **P-004:** Response fields remain stable while `response_valid=1` and `response_ready=0`.
- **P-005:** An isolated/quarantined replica never participates in voting.
- **P-006:** A one-off mismatch does not isolate a replica when M>1.
- **P-007:** Promotion cannot occur before Q consecutive post-isolation qualifying transactions.
- **P-008:** A failed qualification transaction resets the qualification streak.
- **P-009:** In degraded mode, a valid result requires agreement from both surviving active replicas and quality is degraded.
- **P-010:** If degraded replicas disagree or one misses the deadline, `result_valid=0`.
- **P-011:** Promotion updates the active mask atomically at the Q-th qualification close edge.
- **P-012:** The Q-th qualification response is degraded; the next transaction uses the promoted active set.
- **P-013:** Late/stale replica responses cannot alter a closed response or contaminate a later transaction.
- **P-014:** `result_data` is judged only when `result_valid=1`.

## 6. Experimental baselines

- **B0 — Single replica:** Reference behaviour without redundancy; baseline fault exposure.
- **B1 — Static TMR:** Three active replicas with exact full-record consensus; no diagnosis/isolation or standby promotion.
- **B2 — TMR with diagnosis:** Three active replicas with persistence-based outlier diagnosis/isolation; no standby promotion.
- **B3 — Guarded warm standby:** Three active plus one warm standby, persistence-based isolation, and Q-sample post-isolation qualification/promotion.

Use identical input vectors and equivalent injected fault schedules wherever the architecture permits. Report any scenario that cannot be made equivalent.

## 7. Metrics and definitions

- **Scenario detection rate:** correctly detected/classified injected events divided by events pre-classified as detectable under the declared fault model.
- **Output masking success:** eligible injected-fault intervals where output remains valid and equals the independent golden result divided by eligible intervals.
- **False-isolation count:** healthy replicas isolated in fault-free or non-targeted scenarios.
- **Detection latency:** completed transactions from fault activation to diagnostic detection; report cycles and transactions separately.
- **Isolation latency:** transactions from fault activation to isolation commit.
- **Promotion latency:** transactions from isolation to promotion commit.
- **Degraded duration:** transactions spent in degraded mode before promotion or unavailability.
- **Unsafe-valid output count:** responses where `result_valid=1` but data differs from the golden result.
- **Response completion ratio:** completed response records divided by accepted requests.
- **Model service availability:** responses with `result_valid=1` divided by accepted requests. Report nominal and degraded result availability separately.

Do not combine metrics into one opaque reliability percentage. State denominators, exclusions, and fault assumptions. Report common-mode and voter/management faults separately.

## 8. Parameter sweeps

Initial deterministic baseline: M=2, Q=3, timeout=2 cycles, CAL_OFFSET=16.

After directed tests pass, vary:

- M in {1,2,3,4};
- Q in {1,3,5};
- response timeout in {1,2,3} cycles;
- transient duration and persistent fault onset;
- omission duration;
- fault target replica;
- single-replica versus multi-replica/common-cause injection.

Begin with deterministic campaigns. Randomised campaigns must retain the exact configuration and seed.

## 9. Regression evidence policy

Every run retains:

- commit hash;
- simulator name/version;
- command line and generics;
- configuration file;
- random seed, if applicable;
- simulator log;
- assertion summary;
- machine-readable metrics CSV/JSON;
- waveform for selected representative passing/failing cases.

A waveform screenshot alone is not sufficient proof of a test pass.

## 10. Software test plan

| Test ID | Software area | Expected result |
|---|---|---|
| TB-SW-001 | Configuration validation | Reject unknown keys, invalid replica IDs, non-positive thresholds/timeouts, malformed schedules, and impossible profile combinations |
| TB-SW-002 | Campaign execution | Invoke the selected simulator with exact generics/configuration and preserve exit status/logs |
| TB-SW-003 | Results aggregation | Parse run outputs, compute defined metrics, and preserve raw data and denominators |
| TB-SW-004 | Reproducibility/replay | Re-run from stored configuration and seed; record tool/version and compare deterministic outputs |
| TB-SW-005 | Regression failure propagation | A compile error, failed assertion, or designated fatal warning produces a non-zero regression exit status |

## 11. Phase exit criteria

- **Phase 1 — toolchain:** clean checkout, GHDL version recorded, GTKWave opens a known waveform, smoke-test command documented.
- **Phase 2 — static TMR:** consensus unit tests and fault-free integration tests pass.
- **Phase 3 — diagnosis:** mismatch threshold and directed single-replica fault cases pass.
- **Phase 4 — management:** persistent mode and role transitions pass.
- **Phase 5 — recovery:** standby qualification, failed qualification, and promotion tests pass.
- **Phase 6 — campaigns:** deterministic campaigns pass; random campaigns replay from seed.
- **Phase 7 — analysis:** metrics are computed from raw records and independently spot-checked.

## 12. Claims boundary

Results establish only behaviour of the RTL model and explicitly injected fault models. They do not establish physical FPGA behaviour, radiation reliability, hardware fault coverage, timing closure, power, or certification.
