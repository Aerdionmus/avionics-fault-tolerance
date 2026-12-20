# Phase 4.2 Fault-Response Evaluation and Metric Specification

- **Document ID:** MET-AVFT-001
- **Version:** 0.1
- **Status:** Phase 4.2 methodology

## 1. Purpose and scope

This specification defines a reproducible, simulation-based method to compare fault-response behavior across the B0-B3 evaluation profiles. Results describe only the VHDL model and the explicitly configured testbench fault model. They are not measurements of physical hardware reliability, aircraft reliability, or real-world aviation safety.

No aviation certification, DO-178, DO-254, hardware validation, or safety-case compliance is claimed. Preserve the v0.2 architecture and its boundaries: the protection claim is limited to one inconsistent active replica when the other two active replicas provide a matching valid record for the same sequence. Common-mode, voter, and Management Unit faults are not claimed as tolerated.

The current integration testbench directly exercises B3. B0-B2 are evaluation-profile definitions, not existing selectable configurations; they require profile-specific testbench harnesses before their results can be reported. Metric output must not be used to imply that an unimplemented profile passed.

## 2. Evaluation profiles

| Profile | Definition | Current status and profile boundary |
|---|---|---|
| **B0 - Single-replica unprotected baseline** | One processing replica supplies the result without voting, diagnosis, isolation, or standby recovery. | No single-replica operating profile exists in `avft_core`; provide a separate testbench harness. A single-lane fault has no matching-pair protection or unique-outlier diagnosis. |
| **B1 - Static triplex voting** | Three active replicas use exact-record triplex voting. There is no diagnosis, isolation, or standby promotion. | The voting functions exist, but the current core connects diagnosis to the Mismatch Monitor and Management Unit. Provide a harness without those paths to represent static TMR. |
| **B2 - Triplex diagnosis and isolation** | Three active replicas use diagnosis and persistence-based isolation at M; no standby is available and there is no promotion. | The current core does not have a no-standby control. Suppressing D would model an unavailable standby, not the B2 profile. Provide a testbench harness that disables standby qualification and promotion. |
| **B3 - Full warm-standby architecture** | Three active replicas and D as warm standby; persistent unique-outlier isolation, post-isolation qualification, and promotion after Q successful qualifying transactions. | This is the current `avft_core` architecture and is exercised by the existing integration testbench. It still requires Phase 4.2 instrumentation and campaign automation. |

### 2.1 Comparability

Use the same workload, CAL_OFFSET, W/M/Q where applicable, fault target, activation transaction, and fault schedule when making a direct comparison. Record any profile-specific adaptation to a schedule.

- B1, B2, and B3 can be compared on initial triplex output correctness for equivalent single-active-replica faults. B1 is expected to mask a unique outlier but has no diagnosis output. B2 and B3 can diagnose before isolation; their post-isolation behavior differs.
- B0 is not directly comparable to triplex masking or unique-outlier detection: it has no peer pair. Report its single-channel fault exposure separately; report pair-dependent metrics as not applicable, not as zero.
- B1 has no isolation feature. Isolation latency and false-isolation counts are not applicable to its profile, not zero.
- B2 and B3 can be compared through triplex detection and isolation. After isolation, B2 remains without a standby; B3 can qualify and promote D.
- Standby shadow monitoring, standby qualification, promotion, and recovered-triplex diagnostics are B3-only. Do not assign zero promotion latency to B0-B2.
- All-different triplex records have no unique outlier and are not eligible events for unique-outlier detection latency/rate.

Report non-comparable results separately. Do not pool profile-specific denominators or infer an overall reliability percentage.

## 3. Metric definitions

### 3.1 Notation and records

For each run, assign an increasing transaction index `i` on each accepted request and an increasing rising-edge cycle index `c`. Sequence IDs identify requests within a run and must not wrap or repeat.

For request `i`, let:

- `x_i` be its accepted 16-bit sample and `s_i` its accepted sequence ID.
- `G_i = min(unsigned(x_i) + CAL_OFFSET, 65535)` be its golden result.
- `P_i` be the one response record produced for that request, if any.
- `V_i` mean `P_i.result_valid = 1`.
- `C_i` mean `P_i.response_sequence_id = s_i` and `P_i.result_data = G_i`.

Count a response record once when `response_valid` first asserts for that request, not once per cycle it remains asserted. Count a response handshake separately. Evaluate result data only when `result_valid=1`.

Let `A` be the set of accepted requests not legitimately aborted by reset before response handshake. Let `N_A = |A|`. Let `E_det` be the predeclared set of eligible injected fault events for unique-outlier detection. For an eligible single-fault event, the target is one active replica; the scenario requires the other two active replicas to provide matching, valid, current-sequence records equal to the golden result. Eligibility is defined by the declared scenario and fault schedule, not by whether the DUT successfully detects the fault.

For any ratio whose denominator is zero, report `N/A` and its zero denominator; do not report zero percent.

### 3.2 A. Scenario detection rate

For event `e` with injected target replica `t_e`, define `D_e = 1` if at least one response record associated with the event has `outlier_id_valid_out=1` and `outlier_id_out=t_e`; otherwise `D_e = 0`.

`Scenario detection rate = sum(D_e for e in E_det) / |E_det|`.

`diagnostic_event` alone is insufficient: it can also indicate no consensus, isolation, or promotion. Count each persistent injected event once, not once per response. B1 may have an eligible single-outlier event but no diagnosis output; it therefore records no correct detections for that event. A B0 event without a valid matching peer pair is not eligible and its detection rate is not applicable.

### 3.3 B. Output masking success

Predeclare the set `E_mask` of fault-affected transactions for which the profile and fault assumptions require the system to mask the fault and return the golden result. Define `M_i = 1` when a response record is produced, `result_valid=1`, its sequence ID equals `s_i`, and its data equals `G_i`.

`Output masking success = sum(M_i for i in E_mask) / |E_mask|`.

Count each transaction once. An invalid response is not a masking success under this definition, even if it is a safe response. Do not include transactions for which the declared profile does not promise masking, such as a sole B0 replica fault or an out-of-scope multi-fault case.

Keep every predeclared eligible fault-affected transaction in `E_mask`, regardless of its outcome. If reset aborts a request before a response record is produced, it is not a masking success. If a valid, sequence-correct, golden-correct response record was produced before reset clears an unconsumed response, it remains a masking success. Whether the response is consumed is measured separately by the response-handshake metric. Account for reset-aborted requests separately in the response-completion and model-service metrics as specified below.

### 3.4 C. False-isolation count

For each eligible single-fault scenario, let `I_before` and `I_after` be the isolated masks before and after an observed state transition, and let `T` be the one-bit mask of the injected faulty active replica. Count only newly isolated bits:

`False isolations = sum(popcount((I_after AND NOT I_before) AND NOT T))`.

For a healthy no-fault control, set `T=0000`; every newly isolated bit is false isolation. `popcount()` is the number of set replica bits. Count the target bit as correct isolation, not false isolation. Healthy controls are required. B0/B1 have no isolation feature and are reported as not applicable for this metric.

### 3.5 D. Detection latency

For each detected eligible event `e`, let `(c_a, i_a)` be the activation cycle and transaction index, and `(c_d, i_d)` the first response-record production cycle and transaction index that reports the correct target ID.

- `Cycle latency(e) = c_d - c_a` rising-edge intervals.
- `Transaction latency(e) = i_d - i_a + 1`; this is inclusive of the activation transaction.

Report both. Undetected events remain in the scenario-detection denominator and have no latency value; report them as undetected, not as a fabricated maximum latency. Latency summaries must state that they cover detected events only.
Report event-level values and, when there are detected events, the mean, median, minimum, and maximum. Do not assign an artificial latency to an undetected event.

### 3.6 E. Isolation latency

For an event with an isolation transition of the target replica, let `(c_iso, i_iso)` identify the first post-edge observation where its isolated-mask bit changes from 0 to 1.

- `Cycle isolation latency = c_iso - c_a`.
- `Transaction isolation latency = i_iso - i_a + 1`; this is inclusive of the activation and isolation transactions.

Report the target, activation, isolation transition, and both values. If the target is not isolated, report no isolation event/latency; do not record zero.

### 3.7 F. Standby promotion latency

For B3, let `(c_iso, i_iso)` be the isolation event and `(c_prom, i_prom)` the promotion event: the post-close transition to `MODE_TRIPLEX_RECOVERED` with D active and the previously isolated replica still isolated.

- `Cycle promotion latency = c_prom - c_iso`.
- `Accepted-transaction promotion latency = i_prom - i_iso`; this counts accepted transactions after isolation through the promotion transaction.

Also report:

- **Qualification attempts:** transactions closed after isolation while standby qualification is enabled, through promotion or campaign termination. A failed/missing/mismatching record is an attempt.
- **Successful qualifying transactions:** attempts for which the surviving active pair and D all provide valid records for the current sequence and identical data.

Report attempts and successes separately; do not infer the internal qualifier count from `standby_ready`. A reset or campaign end before promotion is reported as no promotion, with the observed attempt/success counts.

### 3.8 G. Degraded-mode duration

Report `MODE_DEGRADED_DUPLEX`, `MODE_SPARE_QUALIFYING`, and their combined duration separately in both clock cycles and completed transactions.

- **Cycle sampling:** after each non-reset rising edge and its settled signal updates, attribute the following clock interval to the observed `system_mode`. Count intervals spent in each mode.
- **Transaction sampling:** for every transaction, retain the operating mode immediately before its closing edge, the operating mode immediately after its closing edge, and the actual response `result_quality`. Use the pre-close mode to classify the mode during that transaction's processing interval. Treat the post-close mode as the state entered after that transaction closes. Do not assume `result_quality` is equivalent to either mode observation: a transition transaction may produce a degraded-quality response while a mode transition is committed on the same closing edge. Count each transaction once.
- **Combined duration:** the sum of the two mode-specific values. Also report the two components so qualifying time is visible.

If a run ends before recovery/unavailability, mark its duration as right-censored at run end. Do not count response backpressure cycles as additional transactions.

### 3.9 H. Unsafe-valid output count

`Unsafe-valid output count` is the number of distinct produced response records for which `result_valid=1` and either:

1. `response_sequence_id` differs from the accepted request sequence ID; or
2. `result_data` differs from that request's golden result.

Count response records, not clock cycles under backpressure. Report sequence mismatch and data mismatch subtotals. Do not use `result_quality` to override this check.

### 3.10 I. Response completion

Let `N_prod` be distinct response records produced for requests in `A`, and `N_hs` be response handshakes consumed for requests in `A`.

- `Response record production ratio = N_prod / N_A`.
- `Response handshake consumption ratio = N_hs / N_A`.

A handshake is one rising edge on which reset is inactive and `response_valid=1` and `response_ready=1`. A held response counts once in `N_prod` and only when consumed in `N_hs`. Invalid-result records still count as produced and consumed responses.

### 3.11 J. Model service availability

Let `N_valid,q` count distinct records for requests in `A` with `result_valid=1` and `result_quality=q`, where `q` is each defined quality value.

- `Model service availability = sum_q(N_valid,q) / N_A`.
- Report `N_valid,q / N_A` separately for each `result_quality`.
- `Correct-result availability = number of records in A with result_valid=1 and C_i=true / N_A`.

A valid but incorrect response counts as service in the first metric; it must also increment the unsafe-valid output count. These are metrics of the simulation model, not real-world service availability.

## 4. Event conventions

| Event | Definition |
|---|---|
| Request acceptance edge | A rising edge with `rst_n=1`, `sample_valid=1`, and `sample_ready=1`. Assign the transaction index here. |
| Fault activation edge | The request-acceptance edge on which the adapter captures the configured profile for that request. The stimulus must set and record the profile before this edge. |
| Response record production | The closing-edge capture after which `response_valid` asserts for the request. Record the response fields once, even if held for multiple cycles. |
| Response handshake | A rising edge with `rst_n=1`, `response_valid=1`, and `response_ready=1`. |
| Transaction completion | The response handshake. Record production and completion are distinct events. |
| Detection event | The first produced response record for an eligible event with `outlier_id_valid_out=1` and the reported ID equal to the injected target. A bare diagnostic event is not a detection. |
| Isolation transition | The first post-edge change of the target's isolated-mask bit from 0 to 1. |
| Promotion event | The post-edge transition to `MODE_TRIPLEX_RECOVERED` with D active after the qualifying close. |
| Reset-aborted transaction | An accepted request for which synchronous active-low reset is sampled on a rising edge before its response handshake. This includes a produced but unconsumed response cleared by reset. Reset asserted and released without being sampled at a rising edge is not an abort. A request already handshaken is not an abort. |

Treat one continuous scheduled fault profile as one fault event: it starts at the first request-acceptance edge that captures the fault profile and ends at its scheduled restoration or reset. Repeated faulted requests without a scheduled restoration are one persistent event. A later activation after a clean interval is a new event.

Use a monotonically increasing cycle counter and accepted-transaction index per run. Capture pre-edge handshakes and post-edge registered state consistently; document the sampling point in the implementation.

## 5. Denominator and exclusion policy

1. **Detection eligibility:** predeclare events with one injected active-replica fault and two unaffected active replicas expected to provide a matching, valid, golden-correct record. This makes the target uniquely identifiable under the declared model. For B1, such an event remains eligible even though B1 intentionally provides no diagnosis; B0 pair-dependent detection is not applicable. A D-only fault in initial triplex is a standby-shadow scenario, not an active-outlier detection event.
2. **Undetected events:** remain in the detection-rate denominator. Give them no detection-latency value and report the undetected count.
3. **Reset aborts:** exclude only requests meeting the reset-aborted definition from the eligible denominators in response completion and model service availability. Report their count separately, including whether a response record had already been produced. Do not exclude ordinary invalid responses, timeouts, missing records, or unconsumed responses not cleared by reset.
4. **Fault-affected transaction sets:** define eligibility for output masking before the run from the profile and fault assumptions. Do not remove a transaction from the denominator because its outcome was invalid or incorrect.
5. **Multi-fault/common-mode scenarios:** they are outside the supported single-fault masking claim and are excluded from single-fault detection, masking, and isolation rates. They may be run as explicitly labeled exploratory/limitation scenarios and reported separately.
6. **Profile comparability:** use `N/A` where a profile lacks a capability or where the scenario is structurally different. Do not treat `N/A` as zero, a pass, or a failure. Record the reason and retain each profile's raw results separately.
7. **Healthy controls:** run no-fault controls for each applicable profile and parameter configuration. Use them for false-isolation checks and to establish nominal output and completion baselines.

## 6. Scenario matrix

| Scenario | Minimum stimulus | Applicable profiles and primary measurements |
|---|---|---|
| Healthy control | No adapter faults; unique requests; nominal records. | B0-B3. Completion, service availability, correctness, and false-isolation control. |
| Transient active corruption | Corrupt one active replica for one accepted transaction; restore it on the next request. | B1-B3 for triplex masking; detection is eligible for B1-B3, with B1 expected to report no outlier. B0 is a separate single-channel exposure case. |
| Persistent active corruption | Corrupt one active replica continuously through at least M eligible unique-outlier closes. Exercise A, B, and C where the profile supports them. | B1-B3. Output masking and detection before isolation; isolation latency for B2/B3; post-isolation behavior differs by profile. |
| Active-replica omission | Suppress one active record while the other two provide a valid matching pair; include an explicitly labeled no-pair case separately. | B1-B3. Detection eligibility only for the unique omission with a valid matching pair. |
| Stale sequence | Change one active record's sequence tag while unaffected active replicas provide the correct pair. | B1-B3. Record stale-tag exclusion, result, and eligible diagnosis. This is not prior-response replay. |
| Delayed validity | Exercise a delay that arrives within W and delays at/after the close boundary; record the configured delay and actual adapted-valid timing. | B1-B3. Delayed validity is a current-record model; distinguish timely and late cases. |
| Standby shadow | In initial triplex, corrupt D only, then provide at least Q+1 clean matching D observations before isolation. | B3 only. Confirm D does not affect the A/B/C vote and pre-isolation observations do not qualify it. |
| Standby qualification success | After an eligible isolation, supply Q consecutive matching records from the surviving pair and D. | B3 only. Attempts, successful qualifying transactions, promotion latency, and degraded duration. |
| Standby qualification failure | After isolation, inject a missing, late, invalid, or mismatching qualifying record, then restart a clean streak. | B3 only. Count attempts/successes and confirm a failure resets the consecutive streak without premature promotion. |
| Recovered-triplex diagnostics | In recovered mode, make B, C, or D the unique outlier while the other two active replicas match. | B3 only. Correct diagnostic ID, unchanged masks/mode, and no second-fault isolation. Preserve the current recovered-triplex quality behavior and open policy. |
| All-different triplex records | All three active records are valid/current-sequence but pairwise different. | B1-B3 initial triplex. Invalid result and no unique outlier; not detection-eligible. B0 is not comparable. |
| Multi-fault/common-mode exploration | Label multiple simultaneous faults or same-value corruption across replicas explicitly. | Separate exploratory results only; exclude from single-fault tolerance claims and denominators. |

The matrix is a campaign specification, not evidence that every scenario has already been run under every profile.

## 7. Parameter configuration

The initial Phase 4.2 baseline is **W=2, M=2, Q=3**, with `CAL_OFFSET=16` unless a scenario explicitly records another fixed value.

Previously tested alternative integration configurations are:

| W | M | Q |
|---:|---:|---:|
| 1 | 3 | 2 |
| 3 | 4 | 4 |

These are previously documented directed-regression configurations, not quantitative Phase 4.2 results. The current integration testbench requires `M>=2`, `Q>=2`, and `W<=255`; the adapter delay is bounded to 0..255 cycles. Do not propose M=1 or Q=1 as supported configurations for this testbench. Keep W/M/Q identical across directly compared profiles where those parameters apply. Reserve systematic parameter-sensitivity sweeps for Phase 4.3.

## 8. Evidence retention

Retain the following for every experiment, linked by a unique run ID:

- Git commit hash and clean/dirty repository state.
- Simulator name and full GHDL version.
- Exact GHDL analysis, elaboration, and run commands, including VHDL standard and generics.
- W, M, Q, CAL_OFFSET, profile ID, scenario ID, and fault target.
- Fault type, enable, data/sequence masks, delay, activation transaction/cycle, and restoration/termination point.
- Per-transaction accepted sample and sequence, golden expected result, raw and adapted replica records, response fields, mode/masks, and response/handshake/reset status.
- Event records with cycle and transaction indices for activation, detection, isolation, promotion, and reset abort.
- Raw simulator output, exit status, assertion summary, and any warnings designated fatal by the run policy.
- Machine-readable metric values, numerator, denominator, exclusions, and per-event/per-profile classification.
- Random seed and replay configuration for any later randomized run.

Retain raw transaction/event data alongside aggregate metrics so each reported value can be recomputed and audited. Do not replace missing data with inferred successful outcomes.

## 9. Limitations

- There is no automatic second-fault isolation after D is promoted.
- There is no automatic reintegration of an isolated replica.
- Common-mode faults are not tolerated by the protection claim; simultaneous identical record corruption is only an interface-level simulation case.
- The voter and Management Unit are trusted single points of failure.
- Delayed validity is not a buffered, reordered, duplicated, or prior-transaction response model.
- Stale-sequence corruption changes the current record's tag; it is not replay of a previously buffered response.
- Metrics apply only to the declared RTL and testbench fault model. They do not establish physical hardware reliability, radiation tolerance, flight readiness, or certification.
- Preserve the open recovered-triplex response-quality policy. Do not change the current behavior or use this specification to approve a different quality mapping.

## 10. Phase 4.2 exit criteria

Phase 4.2 is complete only when all applicable criteria below are met:

1. **Metric implementation:** every metric in Section 3 is computed from retained raw records. Production and handshake counts are separate; reset aborts and all denominators/exclusions are reported.
2. **Aggregation unit tests:** tests with hand-calculated fixtures verify each numerator and denominator, quality breakdown, inclusive transaction latency, cycle latency, false-isolation bit counting, undetected events, invalid responses, unsafe-valid records, and reset-aborted requests. Tests verify `N/A` is not converted to zero.
3. **Instrumentation integrity:** each accepted request is linked by unique sequence ID to its fault schedule, golden result, response record if produced, handshake if consumed, and state transitions. Held response cycles do not duplicate records or counts.
4. **Reproducible campaign runs:** a documented runner records exact commands, tool version, commit, configuration, exit status, and raw output. Repeating the deterministic baseline with identical inputs produces identical transaction/event records and metrics, excluding run-specific metadata.
5. **Profile coverage:** each of B0-B3 has a runnable, explicitly identified harness/profile before cross-profile results are claimed. If any profile cannot be implemented or a metric is structurally inapplicable, document the reason and report `N/A`; do not present another profile as its substitute.
6. **Evidence retention:** raw transaction/event records and aggregated machine-readable metrics are retained for the baseline run, with all numerator/denominator values and reset-abort counts traceable to those records.
7. **Limitations and claims:** reports preserve the limitations in Section 9, distinguish model service from physical reliability, and make no aviation certification or hardware-validation claim.

Phase 4.2 uses W=2, M=2, Q=3 as its initial metric baseline. The two alternative configurations in Section 7 may be retained as prior directed-regression evidence or used for compatibility checks; systematic parameter sensitivity belongs to Phase 4.3.

## References

- [Verification and Validation Plan](./verification-and-validation-plan.md)
- [System Requirements Specification](../requirements/system-requirements-specification.md)
- [Interface Control Document](../architecture/interface-control-document.md)
