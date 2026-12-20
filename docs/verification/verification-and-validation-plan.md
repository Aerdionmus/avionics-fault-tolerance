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
| TB-UNIT-002 | Legacy `consensus_unit` | All equal; each matching pair; all distinct; invalid record; stale sequence | Correct A/B/C complete record or no consensus; never construct a hybrid word |
| TB-UNIT-003 | Outlier diagnosis | Unique outlier in A, B, and C; omission in each position | Correct unique outlier only when other two provide a valid pair |
| TB-UNIT-004 | Mismatch monitor | 1..M-1 outliers, clean reset, then M consecutive outliers; ambiguous all-different | No premature isolation; correct reset and exact threshold event |
| TB-UNIT-005 | Standby qualifier | Q-1 matches, failure, then Q matches; missing/late/mismatch | Failure resets streak; qualification only after Q consecutive qualifying transactions |
| TB-UNIT-006 | Response supervisor | Nominal, degraded, invalid, and backpressured response | Every transaction completes; result_valid independent of response_valid; fields stable until handshake |
| TB-UNIT-007 | Transaction/timeout controller | W=1,2,3; late result; stale sequence; response backpressure | Correct close edge; late result ignored; no transaction overlap or deadlock |
| TB-UNIT-008 | Active-set voter | All supported active masks; complete agreement, each matching pair, missing/stale records, unsupported masks | Exact four-bit agreement mask and outlier result; inactive replicas do not influence voting |

## 4. Integration and fault-injection test plan

The scenarios below use a system-level integration testbench. Unit tests verify components independently, while directed integration tests exercise the connected voter, management, qualification, and response paths, including shared closing-edge behavior. Section 4.3 records the completed Phase 4.1 subset; other entries remain planned or are covered by the previously completed unit and integration baseline as stated there. The table is a plan and traceability index, not a claim that every listed requirement has passed.

| Test ID | Scenario | Expected result | Requirements |
|---|---|---|---|
| TB-INT-001 | Initial A/B/C triplex, warm-standby exclusion, and D shadow monitoring | A/B/C active (`0111`); a D-only disagreement does not affect their vote or report D as an active outlier; more than Q matching D observations before isolation leave `standby_ready=0` | FR-001–004, FR-013, FR-018, FR-020, FR-026 |
| TB-INT-002 | Persistent unique outlier isolation for A, B, and C in initial triplex | For each target, no isolation before M consecutive unique-outlier transactions; isolation commits on the M-th close with the target-specific masks and degraded response; surviving-pair operation is checked | FR-005–008, FR-010 |
| TB-INT-003 | Degraded duplex after each possible A/B/C isolation | Exercise masks `0110`, `0101`, and `0011`; matching surviving pairs produce valid degraded results; missing/disagreeing pairs produce completed invalid responses | FR-011–012, FR-023 |
| TB-INT-004 | D matches the surviving pair for Q post-isolation transactions | No promotion before Q qualifying closes; the Q-th response is degraded; promotion commits at that close; the next transaction uses `1110` | FR-014–017, FR-027 |
| TB-INT-005 | D mismatch/missing/late during qualification | Counter resets; no premature promotion | FR-015 |
| TB-INT-006 | Transient single-replica outlier | Matching pair masks the fault; outlier is diagnostic; no isolation for M=2 | FR-005–008 |
| TB-INT-007 | Active replica omission/timeout | A matching triplex pair establishes a result and identifies the missing replica; a missing active duplex record produces an invalid result | FR-005–008, FR-012 |
| TB-INT-008 | All three active A/B/C records are valid for the expected sequence but pairwise differ | Completed response with `result_valid=0`, zero result data, invalid quality, and no unique outlier | FR-005, FR-009, FR-023 |
| TB-INT-009 | Two active replicas share same wrong value | Demonstrate silent miscorrection possibility; report limitation | Limitations |
| TB-INT-010 | Common-mode error affects all replicas | Compare to independent golden model; document voting limitation | Limitations |
| TB-INT-011 | Standby never qualifies | Remain degraded; no promotion | FR-014–015 |
| TB-INT-012 | Voter or Management Unit fault | Document baseline single-point-of-failure limitation; no protection claim | Limitations |
| TB-INT-013 | Fault streak interrupted near M threshold | Verify reset and no cross-sample contamination | FR-007–008 |
| TB-INT-014 | Late/stale response and sequence boundary | Closed response unchanged; stale record not reused; no wraparound claim | FR-025 |
| TB-INT-015 | Recovered B/C/D operation and outlier diagnostics | Under `1110`, verify `1100`/B/ID `01`, `1010`/C/ID `10`, and `0110`/D/ID `11`; no automatic second-fault isolation or reintegration and no mode/mask change; response-quality assertion remains subject to the open policy | FR-006, FR-017; v0.2 architecture boundary (no dedicated FR yet) |
| TB-INT-016 | Response backpressure | With reset inactive, response record and diagnostics remain stable until shared `response_valid && response_ready` handshake; no new request is accepted on the retirement edge | FR-023–024 |
| TB-INT-017 | Reset during an outstanding transaction | Synchronous reset clears pending collection or an unconsumed held response; the reset-aborted request is exempt from normal completion, and no pre-reset response reappears after release | FR-001, FR-023–025 |
| TB-INT-018 | Shared transaction-closing edge | Confirm the voter record, mismatch/qualification look-aheads, Management Unit state change, and Response Supervisor capture all correspond to the same pre-edge transaction state | FR-008, FR-016, FR-025, FR-027 |
| TB-INT-019 | Fault-free production-wrapper smoke test | Instantiate `avionics_fault_tolerance_top` without fault controls; verify external request/ready, response/ready, payload, sequence, and status wiring on nominal traffic | FR-001–004, FR-018, FR-023 |

### 4.1 Integration wiring and injection boundary

The fault-injection integration testbench shall instantiate the proposed `avft_core` and four processing replicas as separate instances. Drive the processing replicas from `avft_core.captured_sample_data` and `.captured_sequence_id`; route each output record through a testbench-only adapter and then into the corresponding `avft_core.replica_[a-d]_*` record ports. The core fans the same adapted records internally to the `active_set_voter` and `standby_qualifier`. `consensus_unit` is not instantiated in this operational path; it retains its independent unit test.

Replica-valid gating using the core's internal `transaction_pending`, the mode-derived `qualification_enable`, the mode-gated `triplex_transaction_close`, and shared isolation/promotion look-aheads are implemented inside `avft_core`; the testbench does not inspect arbitrary internal signals. The production wrapper must not instantiate adapters or expose fault-injection controls. A separate fault-free smoke test instantiates `avionics_fault_tolerance_top` itself and verifies only its external ports; it must not attempt internal interception.

### 4.2 Recovered-triplex response quality decision

The proposed recovered-mode quality mapping is pending architectural approval and is not an acceptance criterion until approved and traced:

| Recovered B/C/D outcome | Proposed quality |
|---|---|
| Unanimous valid agreement | `NOMINAL` |
| Unique outlier with a valid matching pair | `DEGRADED` |
| No consensus | `INVALID` |

After approval, assign or amend the appropriate SRS requirement(s), add explicit Response Supervisor unit tests and an integration quality test, and update the requirements-to-tests traceability. Until then, verify recovered outlier diagnostics and the no-second-fault boundary without imposing the proposed quality change.

### 4.3 Completed Phase 4.1 directed verification campaign

The following directed integration coverage has completed. It supplements the previously completed unit and integration testing; it does not establish that every SRS requirement has passed.

**A. Initial-triplex isolation (TB-INT-002/003).** Persistent unique outliers in A, B, and C are exercised through the configured M-th transaction. Pre-threshold responses retain triplex-suspect state; isolation commits at the M-th close with the target-specific active/isolated masks and a degraded response. A subsequent transaction checks the surviving pair in degraded duplex for each isolation outcome.

**B. Recovered-triplex diagnostics (TB-INT-015).** In active mask `1110`, B, C, and D are each tested as the unique outlier, producing diagnostic IDs `01`, `10`, and `11`, respectively. The matching pair is selected; mode and active/suspect/isolated masks remain unchanged, and no automatic second-fault isolation occurs. Valid recovered outlier responses retain the current implementation's nominal quality assertion; the separate recovered-triplex quality policy remains open and is not changed by this campaign.

**C. All-different triplex records (TB-INT-008).** A, B, and C each provide a valid record for the expected sequence, with pairwise-different data. The completed response is invalid (`result_valid=0`, zero result data, invalid quality); no unique outlier is reported and no replica is isolated.

**D. Initial standby shadow monitoring (TB-INT-001).** A D-only data disagreement leaves the A/B/C golden vote and nominal response unchanged; D is not reported as an active outlier. The test then supplies Q+1 clean matching D records before isolation and checks `standby_ready=0` throughout while mode and masks remain initial triplex. This is consistent with the RTL qualification enable being inactive in initial nominal mode. The existing post-isolation TB-INT-004 sequence separately verifies qualification progress only after isolation; together, these tests show qualification is gated to post-isolation operation.

The integrated regression passed all three configurations below with **GHDL 4.1.0** using **VHDL-2002**:

| W (response timeout) | M (mismatch persistence) | Q (standby qualification) | Result |
|---:|---:|---:|---|
| 2 | 2 | 3 | Pass |
| 1 | 3 | 2 | Pass |
| 3 | 4 | 4 | Pass |

These are directed simulation results for the listed configurations only. Remaining work includes seeded/randomised campaigns, quantitative evaluation of the B0–B3 baselines and defined metrics, and software experiment infrastructure (configuration validation, campaign runner, aggregation, and retained machine-readable results). In particular, FR-021, FR-022, and NFR-006 are not completed by these simulations. No formal verification, hardware validation, or certification is claimed.

## 5. Required assertions / properties

- **P-001:** If `response_valid=1` and `result_valid=1` in triplex mode, the result equals a valid matching pair for the response sequence.
- **P-002:** If no valid matching pair exists, `result_valid=0`.
- **P-003:** Under normal operation, every accepted request eventually produces exactly one response, including invalid outcomes, independent of `result_valid`. A request aborted by synchronous reset before its response handshake is consumed is exempt; reset clears the response fields and no pre-reset response reappears after release.
- **P-004:** While reset is inactive, response fields remain stable while `response_valid=1` and `response_ready=0`, until handshake consumption.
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
- **P-015:** In `TRIPLEX_RECOVERED`, unique outliers remain diagnostic and do not change the active, suspect, or isolated masks or initiate another isolation or recovery cycle.
- **P-016:** Fault adapters exist only in the integration testbench; the adapted replica record is used consistently by the voter and standby qualifier.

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
- **Phase 2 — static TMR:** active-set voter tests and fault-free integration tests pass. The legacy consensus-unit tests remain independent.
- **Phase 3 — diagnosis:** mismatch threshold and directed single-replica fault cases pass.
- **Phase 4 — management:** persistent mode and role transitions pass.
- **Phase 5 — recovery:** standby qualification, failed qualification, and promotion tests pass.
- **Phase 6 — campaigns:** deterministic campaigns pass; random campaigns replay from seed.
- **Phase 7 — analysis:** metrics are computed from raw records and independently spot-checked.

## 12. Claims boundary

Results establish only behaviour of the RTL model and explicitly injected fault models. They do not establish physical FPGA behaviour, radiation reliability, hardware fault coverage, timing closure, power, or certification.
