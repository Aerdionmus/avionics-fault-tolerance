# Phase 4.2.3 Campaign Instrumentation and Data Schema

- **Document ID:** INS-AVFT-001
- **Version:** 0.1
- **Status:** Design specification; implementation pending

## 1. Purpose and architecture

This document specifies the run artifacts and observation schema for future Phase 4.2 campaign instrumentation. It is compatible with the definitions and denominator policies in the [Phase 4.2 metric specification](./phase-4.2-metric-specification.md). It does not implement a runner, data writer, metric aggregator, or baseline harness.

Keep four responsibilities separate:

1. **VHDL testbench instrumentation** observes accepted requests, replica records, public response signals, mode/mask changes, reset, and stimulus-commanded fault profiles. It writes raw observations. It may record the existing independent golden result, but it does not calculate aggregate detection, masking, unsafe-valid, or availability metrics.
2. **Python run metadata generation** records the campaign configuration, repository and simulator provenance, exact commands, timestamps, and process result.
3. **Raw transaction, replica, and event records** preserve what the testbench observed and what stimulus was commanded. Do not replace missing records with fabricated values.
4. **Python metric aggregation**, planned for Phase 4.2.4, validates and correlates raw records, independently checks golden results, classifies outcomes, and calculates metrics.

The testbench is the source of cycle-level design observations. Python may derive classifications and metrics from those records, but must not reinterpret a commanded fault as proof that the fault behavior occurred.

## 2. Run output structure

Use the existing verification evidence area as the proposed run root:

```text
verification/results/phase42/<run_id>/
    run_metadata.json
    transactions.csv
    replica_records.csv
    events.csv
    ghdl.log
    metrics.json                 # Phase 4.2.4 aggregator output; not produced now
```

`verification/results/` already exists and currently contains only its placeholder. There is no `phase42/` directory, and this specification does not create one. The repository has no tracked regression runner or build script; `verification/scripts/` and `analysis/scripts/` contain placeholders only. The `.gitignore` ignores common simulator/build artifacts and the root `results/tmp/` path, but does **not** ignore `verification/results/phase42/`. Run outputs there would appear as untracked files unless deliberately retained or later covered by a Git policy. Decide whether to retain selected evidence in the repository or place generated campaigns in an explicitly ignored/external location when implementing the runner; do not silently discard evidence.

| Artifact | Generator | Contents |
|---|---|---|
| `run_metadata.json` | Python runner | Campaign inputs and run provenance, finalized with simulator results after the process ends. |
| `transactions.csv` | VHDL testbench | Exactly one row per accepted request, finalized when the request terminates or the run ends. |
| `replica_records.csv` | VHDL testbench | One sampled raw/adapted record row for each present logical replica and accepted request. |
| `events.csv` | VHDL testbench | Ordered raw observations of request, fault, response, state, reset, and run events. |
| `ghdl.log` | Python runner capturing GHDL stdout and stderr | Exact process output, including assertion reports and simulator diagnostics. |
| `metrics.json` | Future Python aggregator | Derived classifications, metrics, numerators, denominators, and exclusions. Not part of this phase's implementation. |

The Python runner creates a unique run directory before simulation. A future testbench may receive that directory through a string generic and use VHDL-2002 `TEXTIO` to write the three CSV files. The current top entity has no output-directory generic, writer, or machine-readable record output.

## 3. Run metadata schema

`run_metadata.json` is UTF-8 JSON. Fields marked nullable use JSON `null`, never an invented default. Campaign configuration values are supplied to the runner; process and provenance values are collected by the runner.

| Field | Type | Source and meaning |
|---|---|---|
| `schema_version` | string | Runner constant identifying this metadata layout, initially `"1.0"`. |
| `run_id` | string | Runner-generated unique, path-safe ID; use ASCII letters, digits, `.`, `_`, and `-`. |
| `profile_id` | string | Campaign configuration: `B0`, `B1`, `B2`, or `B3`. |
| `scenario_id` | string | Campaign configuration, referring to the scenario matrix in the metric specification. |
| `git_commit` | string | Runner obtains the checked-out `HEAD` commit hash. |
| `git_worktree_clean` | boolean | Runner checks the full worktree, including staged, unstaged, and untracked non-ignored files. |
| `simulator_name` | string | Runner records the executable/tool name, expected to be `GHDL`. |
| `simulator_version` | string | Runner captures the complete simulator version output. |
| `vhdl_standard` | string | Campaign/build configuration, e.g. `"2002"`. |
| `top_entity` | string | Campaign configuration selecting the harness entity actually elaborated. |
| `compile_command` | array of strings | Runner records the exact argument vector used for analysis, including standard and source order. |
| `elaboration_command` | array of strings | Runner records the exact elaboration argument vector. |
| `run_command` | array of strings | Runner records the exact simulation argument vector, including generics and stop-time options. |
| `W` | integer or null | Campaign timeout generic; null when not applicable to a profile. |
| `M` | integer or null | Campaign mismatch-persistence generic; null when not applicable. |
| `Q` | integer or null | Campaign standby-qualification generic; null when not applicable. |
| `CAL_OFFSET` | integer or null | Campaign workload generic; null when not applicable. |
| `random_seed` | integer or null | Campaign seed; null for deterministic runs. |
| `start_timestamp` | string | Runner's UTC ISO-8601 timestamp immediately before launching GHDL. |
| `end_timestamp` | string | Runner's UTC ISO-8601 timestamp after GHDL exits and output capture closes. |
| `run_exit_status` | integer | GHDL process exit status as observed by the runner. |
| `assertion_failure_count` | integer | Runner's count of assertion failures parsed according to a documented GHDL-log policy. |
| `fatal_warning_count` | integer or null | Runner's count under an explicit fatal-warning policy; null if no reliable parser/policy exists. |

Profile, scenario, generic values, seed, language standard, and top entity are supplied by the campaign configuration. Commit/worktree state, simulator version, commands actually launched, timestamps, exit status, and parsed output counts belong to the runner. Do not report a configured command as executed if launch failed. No runner currently generates these fields.

## 4. `transactions.csv`

Write one row for every accepted request, including requests aborted by reset. Buffer the row while the request is in flight so its terminal status and any later handshake/reset information can be recorded before writing the final row. If the simulation reaches its planned end with a request still pending, finalize that row with the appropriate run-end status. If GHDL terminates abnormally before the testbench can flush it, the runner/aggregator must flag the missing row as incomplete evidence.

### 4.1 Header and field meanings

The stable column order is:

```text
run_id,profile_id,scenario_id,transaction_index,request_sequence_id,accepted_cycle,accepted_sample,golden_result,response_produced,response_production_cycle,response_handshake,response_handshake_cycle,response_sequence_id,result_valid,result_data,result_quality,diagnostic_event,outlier_id_valid,outlier_id,transaction_close_cycle,pre_close_mode,post_close_mode,pre_close_active_mask,post_close_active_mask,pre_close_suspect_mask,post_close_suspect_mask,pre_close_isolated_mask,post_close_isolated_mask,pre_close_standby_ready,post_close_standby_ready,reset_aborted,reset_abort_cycle,transaction_terminal_status
```

| Field | Definition |
|---|---|
| `run_id`, `profile_id`, `scenario_id` | Copy the run identity and profile/scenario from metadata/configuration. |
| `transaction_index` | Per-run, monotonically increasing integer assigned at request acceptance; starts at 1 and does not reset on DUT reset. |
| `request_sequence_id` | Sequence ID sampled with the accepted request. |
| `accepted_cycle` | Global rising-edge cycle index at the acceptance edge. |
| `accepted_sample` | Input sample value sampled at acceptance. |
| `golden_result` | Independent saturating-offset result for this sample and configured `CAL_OFFSET`; output the 16-bit value. The aggregator independently recomputes and checks it. |
| `response_produced` | `1` iff a response record was observed for this request, otherwise `0`. |
| `response_production_cycle` | Cycle of the first settled observation of `response_valid=1` for the request. |
| `response_handshake` | `1` iff `response_valid=1`, `response_ready=1`, and reset is inactive at a rising edge before reset abort; otherwise `0`. |
| `response_handshake_cycle` | Rising-edge cycle at which the response handshake is sampled. |
| `response_sequence_id`, `result_valid`, `result_data`, `result_quality`, `diagnostic_event` | Actual public response fields sampled when the response record is produced. Record `result_valid=0` and its actual response fields for a produced invalid-result record. |
| `outlier_id_valid` | Actual public `outlier_id_valid_out` value for the response record. |
| `outlier_id` | Raw two-bit ID value when `outlier_id_valid=1`; otherwise `NA`, not the interface's default ID value. |
| `transaction_close_cycle` | Closing rising-edge cycle, if observed or accurately derived as described below; otherwise `NA`. |
| `pre_close_mode`, `post_close_mode` | Public `system_mode` immediately before and after the closing edge. |
| `pre_close_active_mask`, `post_close_active_mask` | Public active mask immediately before and after the closing edge. |
| `pre_close_suspect_mask`, `post_close_suspect_mask` | Public suspect mask immediately before and after the closing edge. |
| `pre_close_isolated_mask`, `post_close_isolated_mask` | Public isolated mask immediately before and after the closing edge. |
| `pre_close_standby_ready`, `post_close_standby_ready` | Recommended B3 extension: public `standby_ready` immediately before and after the close; `NA` for profiles without this output. This is observational state, not the internal qualification count. |
| `reset_aborted` | `1` iff synchronous reset is sampled before the response handshake for this accepted request; otherwise `0`. |
| `reset_abort_cycle` | Rising-edge cycle at which reset aborts the request; otherwise `NA`. |
| `transaction_terminal_status` | One value from the terminal-status set below. |

The core exposes neither `transaction_close` nor its controller state. For the inspected `transaction_controller`, in an uninterrupted transaction the close edge is exactly `accepted_cycle + W`: the controller accepts in `IDLE`, collects for W cycles, and asserts its combinational close condition for the following sampled edge. This is a documented derivation, not an internal hierarchy observation. Set `transaction_close_cycle=NA` if reset aborts before close. Record response production independently from this derivation; source inspection shows the current `response_supervisor` captures a record on the sampled close edge, but the writer must preserve and validate both observations rather than assuming they always match.

### 4.2 Terminal status and missing values

Allowed `transaction_terminal_status` values:

| Value | Meaning |
|---|---|
| `RESPONSE_HANDSHAKEN` | A response record was produced and its response handshake was consumed before reset or run end. |
| `RESET_ABORTED_BEFORE_PRODUCTION` | Synchronous reset was sampled before a response record was produced and before handshake. |
| `RESET_ABORTED_AFTER_PRODUCTION_BEFORE_HANDSHAKE` | A response record was produced but reset cleared it before handshake. |
| `PRODUCED_UNCONSUMED_AT_RUN_END` | A response record was produced but remained unconsumed when the planned run ended without a sampled reset abort. |
| `NO_RESPONSE_AT_RUN_END` | No response record was produced by planned run end, with no reset abort. |

When no response record was produced, all response payload/diagnostic fields (`response_production_cycle`, `response_sequence_id`, `result_valid`, `result_data`, `result_quality`, `diagnostic_event`, `outlier_id_valid`, and `outlier_id`) are `NA`. Do not encode a missing record as `result_valid=0`, zero data, nominal quality, or a fabricated response. For a produced invalid-result record, retain the actual response fields; `result_valid=0` is distinct from no record. If a transaction did not reach a close edge, its close snapshots are `NA`.

## 5. `replica_records.csv`

Write one row per present logical replica per accepted transaction. The header order is:

```text
run_id,profile_id,scenario_id,fault_event_id,transaction_index,request_sequence_id,replica_id,replica_present,commanded_fault_type,commanded_fault_enabled,commanded_data_xor_mask,commanded_sequence_xor_mask,commanded_delay_cycles,raw_record_valid,raw_sequence_id,raw_data,adapted_record_valid,adapted_sequence_id,adapted_data,record_sample_cycle,adapted_valid_assert_cycle
```

| Field | Definition |
|---|---|
| `run_id`, `profile_id`, `scenario_id`, `transaction_index`, `request_sequence_id` | Join keys copied from run and transaction identity. |
| `fault_event_id` | Per-run ID of the continuous fault episode targeting this row's `replica_id`. A persistent fault retains its ID on that replica's row for every affected accepted transaction. Other, untargeted replica rows and healthy transactions use `NA`. |
| `replica_id` | `A`, `B`, `C`, `D`, or B0's single logical `R0`. |
| `replica_present` | `1` for every emitted row. Do not emit placeholder rows for absent lanes. |
| `commanded_fault_type` | Adapter command: `NONE`, `DATA_CORRUPTION`, `VALID_SUPPRESSION`, or `STALE_SEQUENCE`. |
| `commanded_fault_enabled` | Stimulus `fault_enable` value latched at this request's acceptance, encoded `0`/`1`. |
| `commanded_data_xor_mask`, `commanded_sequence_xor_mask` | Stimulus masks captured for this request. |
| `commanded_delay_cycles` | Stimulus delay setting captured for this request. Delay is orthogonal to the adapter's two-bit `fault_type`. |
| `raw_record_valid`, `raw_sequence_id`, `raw_data` | Processing-replica outputs before the fault adapter. |
| `adapted_record_valid`, `adapted_sequence_id`, `adapted_data` | Fault-adapter outputs presented to the core, sampled at the initial settled record sample. Preserve the observed valid value even if it is low because of suppression/delay. |
| `record_sample_cycle` | Cycle associated with the settled raw/adapted sample, normally the acceptance cycle after signal updates settle. |
| `adapted_valid_assert_cycle` | First cycle at or after acceptance when the adapted valid signal is observed high for this transaction; `NA` if never observed high before reset/run end. If it is already high at the initial settled sample, use the acceptance cycle. |

The adapter captures the commanded profile and delay on `request_accept`; the processing replicas are combinational and receive the core's public captured sample and sequence. For each accepted request, sample raw and adapted record fields after the acceptance-edge signal updates settle, and continue observing adapted validity until the transaction terminates. The commanded profile is not proof of actual fault effect: raw-versus-adapted fields and validity timing preserve the behavior observed at the testbench boundary.

For B0, emit only the row for `R0`. For B1/B2, emit only the logical lanes instantiated by that profile (normally A/B/C). For B3, emit A/B/C/D, including D while it is a warm standby. Do not make up a D row for a profile without a standby. Each targeted replica row carries that replica's event ID; untargeted replicas use `NA` even when another replica is faulted in the same transaction. When a target's normal profile is captured, the restoration-acceptance row for that replica uses `NA`; other replicas' rows retain their own active IDs if their fault episodes continue.

## 6. `events.csv`

The stable header order is:

```text
run_id,observation_id,fault_event_id,event_index,cycle_index,simulation_time,edge_phase,transaction_index,event_type,replica_id,fault_type,reported_outlier_id,response_sequence_id,mode_before,mode_after,active_mask_before,active_mask_after,suspect_mask_before,suspect_mask_after,isolated_mask_before,isolated_mask_after,detail_code
```

`observation_id` identifies one underlying observed event and is unique per run (for example, `OB000001`). Every `events.csv` row has a non-`NA` observation ID. Rows emitted as associations for the same underlying observation share its ID; `event_index` remains unique per CSV row and defines row order. `fault_event_id` remains the identity of an injected fault episode and is not an observation identifier. In particular, if a response-production, response-handshake, diagnostic, outlier-report, or mode/state observation has association rows for multiple fault episodes, all those rows share one `observation_id`. The aggregator counts that underlying observation once, not once per association row. A distinct underlying observation receives a fresh ID.

`simulation_time` is the VHDL simulation time string at observation (recommended from `time'image(now)`). `edge_phase` distinguishes `PRE_FIRST_RISING`, `PRE_RISING`, `POST_RISING_SETTLED`, `FALLING`, and `BETWEEN_EDGES`; this preserves sub-cycle placement for reset transitions. `cycle_index` remains the global rising-edge index. Fields not applicable to an event are `NA`.

Emit at least these event types:

| `event_type` | Emit when |
|---|---|
| `RUN_START` | The testbench begins the run. |
| `REQUEST_ACCEPT` | Emit exactly one row for each rising edge that samples `sample_valid=1`, `sample_ready=1`, and reset inactive. Set `fault_event_id=NA` unconditionally. Do not duplicate this transaction-level event for simultaneous faults; target-specific `FAULT_ACTIVATION` events and `replica_records.csv` rows provide fault-event association. |
| `FAULT_ACTIVATION` | A replica's first acceptance edge captures a non-normal profile for a new episode. For delay-only cases, record `fault_type=DELAYED_VALIDITY`; retain exact adapter controls in that replica row. Emit exactly once per target episode, not once per affected transaction. |
| `FAULT_RESTORATION` | A later acceptance captures the normal profile for the targeted replica and ends that episode. Carry the ending ID and target; record restoration at profile capture, not when stimulus controls merely change between requests. Emit one restoration per ended target episode. |
| `FAULT_RESET_TERMINATION` | A rising edge samples reset low while a target episode is active. Emit one row per terminated episode, carrying its ID and target; this is not a normal-profile restoration. |
| `RESPONSE_PRODUCTION` | A response record is first observed after `response_valid` asserts for the request. Carry the associated transaction's target ID; if multiple episodes apply, emit one association row per ID in A/B/C/D order. |
| `RESPONSE_HANDSHAKE` | The pre-edge values at a rising edge satisfy `response_valid=1`, `response_ready=1`, and reset is inactive. Carry the associated transaction's target ID, with one association row per ID when multiple episodes apply. |
| `DIAGNOSTIC_EVENT` | A produced response has `diagnostic_event=1`. Carry the associated target ID, with one association row per ID when multiple episodes apply. This is a raw observation, not proof of correct detection. |
| `OUTLIER_REPORTED` | A produced response has `outlier_id_valid_out=1`; record the reported raw two-bit ID and carry the associated target ID, with one association row per applicable ID when multiple episodes apply. |
| `ISOLATION_TRANSITION` | A public isolated-mask bit changes from 0 to 1. Carry the ID of the targeted replica episode associated with the transition; otherwise use `NA`. |
| `PROMOTION_TRANSITION` | The public mode/active mask changes to the recovered-triplex state. Carry the associated target ID, with one association row per ID when multiple episodes apply; otherwise use `NA`. |
| `MODE_TRANSITION` | The public operating mode changes. Carry the associated target ID, with one association row per ID when multiple episodes apply; otherwise use `NA`. |
| `ADAPTED_VALID_ASSERT` | Adapted validity is first observed high for a transaction, including validity already high at its initial settled sample. Carry the ID for that `replica_id`, or `NA` if it is not targeted; required to measure delayed-validity timing. |
| `RESET_ASSERTED` | `rst_n` changes from high to low. Carry the active target ID if exactly one exists; use one association row per active ID if several exist, otherwise `NA`. |
| `RESET_DEASSERTED` | `rst_n` changes from low to high. Use `NA` unless explicitly associated with an active target episode; if several apply, use one association row per ID. |
| `RESET_ABORT` | A rising edge samples reset low while an accepted transaction has not handshaken. Carry the associated target ID, with one association row per ID when multiple episodes apply; otherwise `NA`. This is the abort point, distinct from the possibly earlier assertion edge. |
| `RUN_END` | The testbench reaches its planned end. Carry the active target ID, with one association row per ID if multiple episodes remain active; otherwise `NA`. |

`observation_id` identifies one underlying event observation, independently of fault identity. Assign IDs in observation order as `OB000001`, `OB000002`, and so on, using at least six zero-padded decimal digits; never reuse an ID within a run. If an observation requires multiple association rows, all rows share the same `observation_id`, while each row keeps its own unique `event_index`. This applies to response production, response handshake, diagnostic, outlier-report, and mode/state observations, as well as any other event represented by multiple associations. The aggregator deduplicates these rows by `observation_id` when counting underlying observations.

`fault_event_id` is an opaque correlation key, not the reported outlier ID. One ID represents one continuous injected fault episode on one targeted logical replica. Assign IDs in first-activation order as `FE000001`, `FE000002`, and so on, using at least six zero-padded decimal digits; never reuse an ID within a run. If multiple replicas are activated on the same acceptance edge, allocate IDs in `A`, `B`, `C`, `D` order. Each target has its own ID and `FAULT_ACTIVATION` row. A persistent fault on the same replica retains its ID across every affected accepted transaction; do not emit another activation for each request.

An episode for one replica ends when that replica's normal adapter profile is captured at a later acceptance. Emit one `FAULT_RESTORATION` carrying the ending ID and target. The restoration transaction's row for that replica has `fault_event_id=NA`; other replicas' rows retain their own IDs if their episodes remain active. A subsequent activation on the same or another replica receives a fresh ID. Merely changing stimulus controls between requests does not restore the adapter profile. If reset terminates active episodes before normal profiles are captured, emit one `FAULT_RESET_TERMINATION` per active target ID and do not emit normal restorations. If the run ends with episodes active, retain each ID on its `RUN_END` association row and treat it as unrestored/censored. A change to an active target's command without first capturing normal is invalid for that target's episode; reject it rather than reusing or guessing an ID. Simultaneous episodes on different replicas are supported by separate IDs, not a shared `COMBINED` ID.

For `FAULT_ACTIVATION` and `FAULT_RESTORATION`, `replica_id` identifies the injected target; the corresponding replica row carries that `fault_event_id` for each affected transaction. Transaction-scoped events carry the associated target ID directly. If one observation is associated with multiple active target episodes, emit one association row per ID in A/B/C/D order; these rows describe one underlying observation and must not be counted as repeated responses. `OUTLIER_REPORTED` preserves the raw reported ID separately from `replica_id` (the injected target) and `fault_event_id`. This directly joins the report to the activation and target without Python inferring event identity from timestamps. `fault_type` in an event is a logical scenario class: `NONE`, `DATA_CORRUPTION`, `VALID_SUPPRESSION`, `STALE_SEQUENCE`, `DELAYED_VALIDITY`, or `COMBINED`. The `replica_records.csv` fields remain the exact adapter command. For simultaneous controls, use each target's own event ID and adapter controls; `COMBINED` may describe the scenario class but does not collapse per-replica IDs. Do not create a `DETECTION` event; the aggregator decides whether the raw reported ID matches the injected target and eligible event.

Use `NA` for every healthy transaction and event unrelated to an active fault episode. A transaction-scoped event associated with one episode carries that target's ID; when several episodes apply to one observation, emit one association row per target ID in A/B/C/D order. Lifecycle events carry the ID of the target episode they start or end. Thus every outlier-report association joins directly to exactly one `FAULT_ACTIVATION` and target, with no timestamp inference. This is correlation metadata only: it preserves the metric specification's definition of one continuous scheduled fault profile as one event, does not make `diagnostic_event` a detection, and does not change event eligibility, detection classification, or any metric denominator.

Use a controlled `detail_code` vocabulary: `NA` when no detail applies; otherwise values such as `DELAY_ONLY`, `COMBINED_CONTROL`, `RESET_BEFORE_PRODUCTION`, `RESET_AFTER_PRODUCTION`, and `MODE_AND_MASK_CHANGED`. Do not put free-form diagnostics in this field; retain simulator messages in `ghdl.log`.

### 6.1 Same-cycle ordering

Assign a unique increasing `event_index` to every CSV row in row order. Rows that associate one underlying observation with multiple fault episodes share one `observation_id` and are adjacent, ordered by target replica ID `A`, `B`, `C`, `D`. Distinct observations receive distinct observation IDs in observation order. When several events share a rising edge, use this deterministic tie order:

1. Reset assertion/deassertion signal transitions already observed at that simulation time.
2. Pre-edge request acceptance (exactly one row, with `fault_event_id=NA`), then lifecycle events for each target whose profile activates or restores on this edge. Allocate new fault IDs in A/B/C/D order; emit one activation/restoration observation per affected target. Each activation/restoration observation has its own `observation_id`. A continuing persistent episode retains its ID on its target replica row and does not emit another activation.
3. Pre-edge response handshake for an already-produced record.
4. Post-edge-settled adapted-valid observations.
5. Post-edge response production, diagnostic event, and raw outlier report. For each underlying observation, emit one association row per applicable target ID in A/B/C/D order, sharing one `observation_id` across those rows.
6. Post-edge isolation, promotion, and mode transitions. Rows associating the same mode/state observation share one `observation_id`.
7. Fault-event termination by sampled reset, followed by any associated reset-abort event.
8. Run end.

Within a category, order by replica ID `A`, `B`, `C`, `D`, then `R0`. Every event at a given time retains the same cycle/time and is distinguished by `event_index`. If a simulator scheduling observation makes this ordering ambiguous, defer emission until the post-edge snapshot is complete and apply the ordering explicitly; do not rely on process execution order.

## 7. Encoding and integrity rules

- Use UTF-8 without a byte-order mark, one header row, stable column order, comma delimiters, and standard CSV quoting for commas, quotes, and line breaks.
- Encode booleans as `0` or `1`.
- Encode cycle and transaction indices as base-10 integers; cycle indices are global to the run, transaction indices are acceptance-ordered, and neither resets with DUT reset.
- Encode 16-bit sample, sequence, and data values as four uppercase hexadecimal digits without a prefix, e.g. `00AF`. Encode raw two-bit outlier IDs as exactly two binary digits.
- Encode replica masks as exactly four binary digits in A/B/C/D bit order, e.g. `0111`.
- Encode mode values by package name: `INITIALISING`, `TRIPLEX_NOMINAL`, `TRIPLEX_SUSPECT`, `DEGRADED_DUPLEX`, `SPARE_QUALIFYING`, `TRIPLEX_RECOVERED`.
- Encode result quality by package name: `NOMINAL`, `DEGRADED`, `INVALID`, `RESERVED`.
- Encode `observation_id` as `OB` followed by a per-run decimal sequence number padded to at least six digits. Rows for the same underlying observation share the ID; distinct observations never reuse it.
- Encode `fault_event_id` as `FE` followed by a per-run decimal sequence number padded to at least six digits; preserve the ID on that target's affected replica rows and all event-association rows linked to the episode.
- Encode adapter fault commands as `NONE`, `DATA_CORRUPTION`, `VALID_SUPPRESSION`, and `STALE_SEQUENCE`. Encode event classes and event types using the enumerations in Section 6.
- Use the exact string `NA` for unavailable or not-applicable CSV values. Do not use empty fields, zero, or a default enum value as a substitute. Use JSON `null` for nullable JSON metadata.
- `run_id` is unique per run. `observation_id` is unique per underlying observed event within that run and is reused only by association rows for that same observation. `fault_event_id` is unique per fault event within that run and is never reused. `transaction_index` is unique and monotonic within a run. `event_index` is unique and monotonic within a run. The tuple `(run_id, transaction_index, replica_id)` uniquely identifies a replica row.
- Associate records by `run_id` and `transaction_index`; associate a fault event across files by `(run_id, fault_event_id)`. Associate an event with a request by `transaction_index`, and with a replica by `replica_id` where applicable. A `NA` transaction index is valid for run-level events.
- A reset does not restart cycle or transaction counters. Keep all accepted requests in the transaction ledger; identify reset aborts and their cycle rather than dropping the row. Response fields are observations made before reset only; reset-default output values are not a response record.
- A held response generates one underlying `RESPONSE_PRODUCTION` observation and one production record. Its association rows share one `observation_id`. If consumed, it generates one underlying `RESPONSE_HANDSHAKE` observation, with association rows sharing one `observation_id`. Backpressure cycles do not duplicate underlying observations or records.
- Each output row must have exactly the documented number of fields. The aggregator rejects malformed widths, invalid enums, duplicate keys, and unrecognized `NA` use.

## 8. Cycle and sampling conventions

### 8.1 Cycle and transaction origins

Start `cycle_index` at 0 on the first rising edge of the simulation clock and increment it on every subsequent rising edge. It is an instrumentation counter and continues across reset. Start `transaction_index` at 1 for the first accepted request and increment only on an accepted request; reset does not restart it. The sequence ID remains the request's protocol correlation value and must not be used as a substitute for either index.

The current testbench clock toggles every 5 ns. A monitoring process should capture pre-edge values immediately upon `rising_edge(clk)`, then sample settled registered/combinational outputs after an explicit small delay (the existing stimulus uses `wait for 1 ns`) before the next rising edge. Do not sample post-edge register updates in the same active simulation region as the rising edge.

### 8.2 Signal sampling

| Observation | Sampling convention | Availability |
|---|---|---|
| Request acceptance | Before rising-edge registered updates, sample `rst_n=1`, `sample_valid=1`, `sample_ready=1`; the existing `request_accept` testbench signal is their combinational conjunction. Capture sample/sequence values at this edge. | Existing testbench signals and public core port. |
| Raw replica records | After the acceptance edge and signal updates settle, sample the `raw_[a-d]_valid`, sequence, and data signals driven by the processing replicas from `captured_sample_data`/`captured_sequence_id`. | Existing testbench signals. |
| Adapted records | At the same settled sample, capture adapter outputs presented to the core. Continue observing adapted valid after each rising edge until transaction terminal status, so the first valid observation can be timestamped. | Existing testbench signals; time/index capture requires instrumentation. |
| Fault command | At the acceptance edge, capture the stimulus-side enable, adapter fault type, masks, and delay that `request_accept` causes the adapter to latch. A control change between requests is not itself proof of adapter-profile restoration. | Existing testbench signals. |
| Response production | Detect the first settled low-to-high observation of public `response_valid` for the outstanding request; capture all response outputs once at that observation. Current RTL captures in `response_supervisor` on the sampled close edge, so production is post-edge visible at that edge after signal updates settle. Still record production from the signal independently. | Existing public signals; edge timestamp requires instrumentation. |
| Response handshake | Sample pre-edge public `response_valid`, `response_ready`, and `rst_n` at a rising edge. A handshake occurs only when all required conditions are true. | Existing public signals; counter/correlation requires instrumentation. |
| Pre-close mode/masks | On the closing edge, capture public mode/masks in the pre-update sampling region. Associate with the close edge from `accepted_cycle + W` only if no reset interrupted collection. | Existing public signals; close edge derivable as documented. |
| Post-close mode/masks | After the same close edge's updates settle, capture public mode/masks and associate with the accepted transaction. | Existing public signals; sampling requires instrumentation. |
| Reset abort | Detect `rst_n=0` sampled at a rising edge while one accepted request remains unhandshaken. Record whether a response record had already been produced; classify the abort before- or after-production accordingly. | Existing reset and response signals; correlation/counter requires instrumentation. |
| Delayed adapted validity | Record the first cycle at/after acceptance where the adapter's public-to-testbench adapted-valid signal is observed high. If validity is never observed by reset/run end, write `NA`. Do not substitute commanded delay for observed timing. | Existing testbench signal; edge tracking requires instrumentation. |
| Mode/mask transition events | Compare public pre-edge and settled post-edge snapshots; emit events only for actual changes. | Existing public outputs; event writer requires instrumentation. |

The internal `transaction_close` signal is not a port. The inspected controller produces its close edge at acceptance plus W rising-edge intervals. The response supervisor samples that close and asserts registered `response_valid` on the same rising edge, visible after VHDL signal updates. Testbench instrumentation should retain both `transaction_close_cycle` (derived) and `response_production_cycle` (observed); the aggregator checks expected equality for uninterrupted current-RTL transactions. If that check fails, retain the mismatch as evidence rather than rewriting one cycle to match the other.

Synchronous active-low reset aborts a pending transaction only when low is sampled at a rising edge before response handshake. `RESET_ASSERTED`/`RESET_DEASSERTED` describe signal transitions, which may occur at a falling edge; `RESET_ABORT` is timestamped at the rising edge that samples reset and clears state. A produced but unconsumed response cleared by that edge is still a produced response record and is classified as a reset-aborted-after-production transaction.

### 8.3 Availability classification

The following labels distinguish existing signal sources from future capture work:

- `EXISTING_PUBLIC_SIGNAL`: available on the current `avft_core` interface.
- `EXISTING_TESTBENCH_SIGNAL`: already present as a signal in `tb_avft_core` or the fault adapter.
- `EXISTING_TESTBENCH_GENERIC`: declared as a generic on the current testbench entity and available as an elaboration parameter, not a runtime signal.
- `DERIVABLE_WITH_DOCUMENTED_FORMULA`: computed from captured values using a stated formula.
- `REQUIRES_TESTBENCH_ONLY_INSTRUMENTATION`: requires counters, snapshots, correlation, or a writer, but no RTL change.
- `NOT_CURRENTLY_OBSERVABLE`: no current testbench signal or run infrastructure emits the value. A future runner/configuration may supply it; if it is an internal DUT-only value, do not infer it or add hierarchy access.

For runner-owned metadata, `NOT_CURRENTLY_OBSERVABLE` means no current run infrastructure emits the value; it does not mean that future Python tooling cannot obtain it. Such fields are supplied by configuration or collected by the runner, not by inspecting DUT hierarchy.

| Metadata fields | Availability | Basis / future source |
|---|---|---|
| `schema_version`, `run_id`, `profile_id`, `scenario_id`, `random_seed` | `NOT_CURRENTLY_OBSERVABLE` | No current runner/configuration emits them; use runner constants/configuration. |
| `git_commit`, `git_worktree_clean` | `NOT_CURRENTLY_OBSERVABLE` | No current run collector; future runner obtains them from Git. |
| `simulator_name`, `simulator_version`, `compile_command`, `elaboration_command`, `run_command` | `NOT_CURRENTLY_OBSERVABLE` | No current runner captures these; future runner records the actual executable/version and launched argument vectors. |
| `vhdl_standard`, `top_entity` | `NOT_CURRENTLY_OBSERVABLE` | No current run metadata; future runner copies the selected build/profile configuration and command. |
| `W`, `M`, `Q`, `CAL_OFFSET` | `EXISTING_TESTBENCH_GENERIC` | These are declared generics in the current B3 testbench; future metadata should record the actual elaborated values, not just defaults. |
| `start_timestamp`, `end_timestamp`, `run_exit_status`, `assertion_failure_count`, `fatal_warning_count` | `NOT_CURRENTLY_OBSERVABLE` | No current process wrapper records them; future runner captures timestamps/status and parses counts under an explicit policy. |

**CSV fields**

| CSV fields | Availability | Basis / gap |
|---|---|---|
| Transaction identity: `run_id`, `profile_id`, `scenario_id` | `NOT_CURRENTLY_OBSERVABLE` | No current runner/configuration writer supplies these to the TB; future runner passes them to the writer. |
| `transaction_index` | `REQUIRES_TESTBENCH_ONLY_INSTRUMENTATION` | Acceptance counter and correlation state. |
| `request_sequence_id`, `accepted_sample` | `EXISTING_TESTBENCH_SIGNAL` | `sample_sequence_id`, `sample_data`, and public captured request outputs. |
| `accepted_cycle` | `REQUIRES_TESTBENCH_ONLY_INSTRUMENTATION` | Global rising-edge counter. |
| `golden_result` | `DERIVABLE_WITH_DOCUMENTED_FORMULA` | Existing independent TB `golden_result` function uses integer arithmetic; Python must independently recompute from `accepted_sample` and `CAL_OFFSET`. |
| `response_produced`, `response_sequence_id`, `result_valid`, `result_data`, `result_quality`, `diagnostic_event`, `outlier_id_valid`, `outlier_id` | `EXISTING_PUBLIC_SIGNAL` | Public response interface; `outlier_id` is meaningful only when its valid flag is 1. |
| `response_production_cycle`, `response_handshake_cycle` | `REQUIRES_TESTBENCH_ONLY_INSTRUMENTATION` | Detect post-settled production and pre-edge handshake with the cycle counter. |
| `response_handshake` | `DERIVABLE_WITH_DOCUMENTED_FORMULA` | `response_valid AND response_ready AND rst_n` sampled before the rising-edge updates. |
| `transaction_close_cycle` | `DERIVABLE_WITH_DOCUMENTED_FORMULA` | `accepted_cycle + W` for uninterrupted transactions in the inspected controller; no public close signal exists. |
| Pre/post-close mode and masks | `EXISTING_PUBLIC_SIGNAL` | Public `system_mode` and active/suspect/isolated masks; timestamped snapshots require instrumentation. |
| `pre_close_standby_ready`, `post_close_standby_ready` | `EXISTING_PUBLIC_SIGNAL` | Public `standby_ready` output; timestamped snapshots require instrumentation. |
| `reset_aborted`, `reset_abort_cycle`, `transaction_terminal_status` | `REQUIRES_TESTBENCH_ONLY_INSTRUMENTATION` | Correlate accepted request, reset sampling, production, handshake, and run end. |
| Replica `fault_event_id` | `REQUIRES_TESTBENCH_ONLY_INSTRUMENTATION` | Assign and retain a per-run ID on the targeted replica's row for each transaction covered by that replica's continuous fault episode; untargeted rows use `NA`. |
| Replica row identity (`run_id`, `profile_id`, `scenario_id`) | `NOT_CURRENTLY_OBSERVABLE` | Future runner/configuration supplies these join keys to the testbench writer. |
| Replica `transaction_index`, `request_sequence_id` | `DERIVABLE_WITH_DOCUMENTED_FORMULA` | Copy from the accepted-request ledger using the transaction association. |
| Replica raw and adapted data/valid fields | `EXISTING_TESTBENCH_SIGNAL` | `raw_[a-d]_*` and `adapter_[a-d]_*` signals already connect replicas, adapters, and core. |
| Replica commanded fault fields | `EXISTING_TESTBENCH_SIGNAL` | Stimulus-side adapter-control signals, sampled when `request_accept` latches the profile. Internal latched adapter registers are not public. |
| Replica `record_sample_cycle`, `adapted_valid_assert_cycle` | `REQUIRES_TESTBENCH_ONLY_INSTRUMENTATION` | Per-request cycle capture and validity history. |
| `replica_id`, `replica_present` | `DERIVABLE_WITH_DOCUMENTED_FORMULA` | Fixed profile topology; emit rows only for configured logical lanes. |
| Event `event_index`, `cycle_index`, `simulation_time`, `edge_phase` | `REQUIRES_TESTBENCH_ONLY_INSTRUMENTATION` | Event counter, cycle counter, `now`, and sampling-point label. |
| Event `fault_event_id` | `REQUIRES_TESTBENCH_ONLY_INSTRUMENTATION` | Maintain active per-replica episode IDs and attach the relevant ID to lifecycle and transaction-related event associations. |
| Event `transaction_index` | `DERIVABLE_WITH_DOCUMENTED_FORMULA` | Current accepted-request association; `NA` for run-level events. |
| Event `run_id` | `NOT_CURRENTLY_OBSERVABLE` | Future runner/configuration supplies the run ID to the writer. |
| Event types, replica ID, commanded fault class, detail code | `REQUIRES_TESTBENCH_ONLY_INSTRUMENTATION` | Event detection and mapping from captured stimulus/profile to stable codes. |
| Event reported outlier and response sequence | `EXISTING_PUBLIC_SIGNAL` | Public response fields, captured only for the corresponding produced record. |
| Event mode/mask before/after fields | `EXISTING_PUBLIC_SIGNAL` | Public state outputs; before/after timestamp snapshots require instrumentation. |

There are public raw and adapted record signals for all four B3 lanes, and the current adapter's `adapted_valid` is observable in the testbench. Its internal registered fault profile, `delay_remaining`, core `transaction_close`, transaction-controller state, internal qualification enable/count, voter agreement mask, and Management Unit look-aheads are not public. Do not add hierarchy references to capture them. The qualification count is not exposed (`qualification_count` is mapped to `open`); successful qualifying observations can instead be derived from the recorded post-isolation replica records and mode as defined by the metric specification. No RTL modification is required for the specified schema fields, but sampling, correlation, counters, and file output do require testbench-only instrumentation.

## 9. Profile compatibility

Use the same headers for every profile, with `NA` for fields not applicable to that profile. Do not fabricate absent replica rows.

| Profile | Representation |
|---|---|
| **B0** | Use top entity and `profile_id=B0`; emit one logical replica row per accepted request with `replica_id=R0`. Mode/masks, diagnostics, and outlier fields are `NA` if the B0 harness does not implement them. W/M/Q are `null` in metadata when unused. |
| **B1** | Emit records for the three present active replicas, normally A/B/C. Diagnosis/isolation/promotion fields are `NA` if the static-voting harness has no such outputs. |
| **B2** | Emit the three present active replicas and any public diagnosis/isolation state implemented by its future harness. Promotion and standby-specific fields are `NA`; do not emit D as a nonexistent standby. |
| **B3** | Emit A/B/C/D records, including D while standby. Use the existing `tb_avft_core` interface and public response/mode/mask observations. |

`NA` means structurally unavailable/not applicable, not false, zero, invalid, or a failed test. Profile-specific harnesses remain future work; the current B3 testbench does not make B0-B2 selectable profiles.

## 10. Validation and consistency checks

The future writer/runner/aggregator shall fail the run or mark its data invalid when any applicable invariant is violated:

1. Every sampled accepted request has exactly one transaction row and exactly one `REQUEST_ACCEPT` event row, including requests reset-aborted before a response. `REQUEST_ACCEPT.fault_event_id` is always `NA`; simultaneous fault activations do not duplicate this event.
2. Transaction indices are unique, strictly increasing, and assigned only on acceptance.
3. Every response-production association row references one accepted transaction. A transaction has at most one underlying response-production observation; when linked to multiple fault episodes, its association rows share one `observation_id` and do not represent additional productions.
4. Every handshake references one produced response; it cannot precede production and cannot occur more than once for the transaction. Association rows for one underlying handshake share one `observation_id`.
5. Response fields are all `NA` if no record was produced; a produced invalid response retains its actual values and is not conflated with no response.
6. Reset-abort status agrees with the sampled reset edge, production history, and absence of an earlier handshake.
7. Fault-command fields in each replica row match the stimulus controls captured at that transaction's acceptance edge. Restoration events correspond to the adapter accepting the normal profile.
8. Each fault event has one unique `fault_event_id`, exactly one activation, and at most one normal-profile restoration or reset termination. A continuing persistent profile retains its ID and does not emit repeated activation events.
9. Each targeted replica row carries only its own active episode ID; untargeted/healthy rows use `NA`. Each transaction-event association carries the relevant target ID, with one row per applicable ID when an observation is associated with simultaneous episodes. Association rows for the same underlying observation share one `observation_id`; the aggregator counts that observation once. Every outlier-report association joins by `fault_event_id` to the corresponding activation and target without time-window inference.
10. Each replica row references one accepted transaction and one replica present in that profile; there is at most one row per `(run_id, transaction_index, replica_id)`.
11. `event_index` values are unique, strictly increasing, and define CSV row order; event cycle indices are nondecreasing. Simulation times are nondecreasing in event-index order except for this reset-sampling case: on one rising-edge cycle, a `MODE_TRANSITION` observed at `POST_RISING_SETTLED` may have a later physical timestamp than the immediately following reset-sampling events at `PRE_RISING`. Preserve those actual timestamps. This exception applies only when the event-index sequence follows Section 6.1: `MODE_TRANSITION`, then any `FAULT_RESET_TERMINATION` rows, then the associated `RESET_ABORT` row(s); if no fault episode is terminated, `MODE_TRANSITION` may be followed directly by `RESET_ABORT`. The reset-sampling rows in that sequence retain the same rising-edge timestamp and cycle, and their transaction and fault associations must satisfy the other applicable checks. No other timestamp decrease is permitted, including between unrelated events on the same cycle. Every event row has a non-`NA` `observation_id`. Each distinct underlying observation has one unique ID; all its association rows share that ID, agree on the underlying event fields, and are adjacent in deterministic target order. Same-edge event indices follow Section 6.1.
12. Pre/post mode and mask transition events agree with the corresponding transaction snapshots. A transition event is emitted only for an actual observed public-state change.
13. The derived close edge and observed response-production edge agree for uninterrupted transactions in the current B3 RTL. Preserve and report any discrepancy.
14. No response held under backpressure generates repeated production records or underlying production observations. If associated with multiple fault episodes, emit one `RESPONSE_PRODUCTION` association row per ID for the single observation, all sharing one `observation_id`. A handshake has one underlying observation, represented by one association row per applicable ID sharing one `observation_id`, only if a consuming edge occurs.
15. All CSV rows have the documented field count and legal encoding. Every non-`NA` enum and bit width validates.
16. The golden value in each transaction row agrees with an independent Python calculation from the accepted sample and run `CAL_OFFSET`.
17. Per-replica adapted-valid assertion timing agrees with the recorded adapted-valid observations; commanded delay alone must not supply the observed cycle.

## 11. Implementation ownership and future file changes

No files in this table are modified by this specification. File additions/modifications are proposals for later implementation only.

| Output or component | Future owner | Proposed file work |
|---|---|---|
| B3 `transactions.csv`, `replica_records.csv`, `events.csv` | VHDL integration testbench | Modify `testbench/integration/tb_avft_core.vhd`; potentially add a small VHDL-2002 testbench-only writer package if shared formatting is justified. Do not modify operational RTL. |
| B3 commanded/observed adapter records | Existing testbench adapter boundary | `testbench/integration/tb_record_fault_adapter.vhd` already exposes raw/adapted record ports; modify only if an observation needed by the schema cannot be obtained from existing ports. Prefer passive testbench sampling, not new adapter state outputs. |
| B0 harness | Future VHDL testbench | Add a B0-specific testbench under `testbench/integration/` or a clearly named baseline directory. |
| B1 harness | Future VHDL testbench | Add a static-triplex harness under the selected baseline directory. |
| B2 harness | Future VHDL testbench | Add a diagnosis/isolation harness without standby promotion under the selected baseline directory. |
| `run_metadata.json`, directory creation, process invocation, `ghdl.log` | Python runner | Add a runner module/script, proposed under `verification/scripts/`, plus a configuration format if campaign configuration is externalized. |
| `metrics.json` and consistency/metric tests | Python aggregator | Add an aggregator and focused tests, proposed under `analysis/scripts/` and a new test location selected during Phase 4.2.4. |
| Output retention/ignore decision | Repository owner / campaign tooling | Decide whether run artifacts are curated in `verification/results/phase42/` or written outside the repository / to an ignored scratch root. A future `.gitignore` change may be needed for disposable output; none is made now. |

The current repository has no runner, campaign configuration schema, generated run metadata, CSV writer, or baseline harnesses. The only currently implemented harness among B0-B3 is the B3 integration testbench.

## 12. Open design questions

Resolve these points before implementation. Recommendations are design proposals, not verified existing capabilities.

| Question | Current evidence / ambiguity | Minimal recommendation |
|---|---|---|
| Exact transaction closing edge | `transaction_close` is internal to `avft_core`, not a public port. The inspected controller's close is derivable as acceptance cycle plus W when uninterrupted; the response supervisor captures on that same sampled edge. | Keep RTL unchanged. Derive and record close cycle from `accepted_cycle + W`, independently record first settled `response_valid`, and assert equality for uninterrupted B3 transactions. |
| Pre-edge vs post-edge VHDL values | The current stimulus waits for `rising_edge(clk)` and then `wait for 1 ns` before checking changed outputs. Sampling immediately at the edge sees pre-update registered values; after the delay sees settled post-update values. | Use one passive sampler that captures pre-edge values at the edge and settled post-edge values after a documented delay; never rely on simulator process ordering. |
| Raw/adapted record sampling with delay | Raw and adapted records are existing testbench signals. Adapter output validity can be delayed; internal delay state is not exposed. | Capture raw/adapted payload and initial validity after acceptance settles, then observe adapted-valid each cycle and record the first high cycle. Keep the commanded delay as separate stimulus data. |
| VHDL `TEXTIO` vs tagged stdout | No current output writer or convention exists. GHDL process output is otherwise captured by the runner. | Use VHDL-2002 `TEXTIO` for the three stable CSV files, with headers and a future string generic for the run directory. Keep assertions/diagnostics in `ghdl.log`; avoid parsing arbitrary assertion text as transaction data. |
| Run output location and Git retention | `verification/results/` exists, but its `phase42` child does not. Current `.gitignore` does not ignore `verification/results/phase42/`. | Use the proposed per-run directory for curated evidence; send disposable runs to an explicitly ignored/external location. Make any ignore-policy change in the runner implementation, not here. |
| Passing the output directory to VHDL | The current `tb_avft_core` has no output-directory generic, and VHDL `TEXTIO` does not create directories. | Let Python create the run directory before simulation, then pass its path through a future string generic. Validate quoting/path handling in GHDL; alternatively use a runner-controlled working directory with an explicit work-library path. |
| Testbench row finalization | A transaction's final handshake/reset/run-end status is not known at acceptance. | Buffer the single outstanding transaction and per-lane records, then write once terminal status is known. Flush a run-end row for any still-pending transaction. |
| Fatal warning policy | No runner parser or fatal-warning policy exists. | Define fatal warning classes before reporting a count; store JSON `null` until the runner can count them reproducibly. |

## References

- [Phase 4.2 Metric Specification](./phase-4.2-metric-specification.md)
- [Verification and Validation Plan](./verification-and-validation-plan.md)
- [B3 integration testbench](../../testbench/integration/tb_avft_core.vhd)
- [Fault adapter](../../testbench/integration/tb_record_fault_adapter.vhd)
- [AVFT core](../../rtl/top/avft_core.vhd)
- [Response Supervisor](../../rtl/top/response_supervisor.vhd)
- [Transaction Controller](../../rtl/top/transaction_controller.vhd)
