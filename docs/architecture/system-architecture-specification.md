# System Architecture Specification (SAS)

**Document ID:** SAS-AVFT-001<br>
**Version:** 0.2 — approved working baseline<br>
**Date:** 2026-12-19<br>
**Status:** Draft for review; not an implementation authorization

## 1. Purpose

Specify a simulation-first VHDL RTL architecture for studying redundancy management on an avionics-inspired deterministic sensor-processing workload. The project is deliberately simulation-only and does not require a physical FPGA board.

## 2. System boundary

### 2.1 In scope

- One synchronous clock domain and synchronous active-low reset.
- Four logically independent processing replicas: three active and one warm standby.
- Identical deterministic processing of a captured input sample.
- Full-record exact consensus over `(valid, sequence_id, data)`.
- `active_set_voter` is the operational voter for initial, degraded, and recovered active sets.
- Unique-outlier diagnosis when two active replicas agree and the third does not.
- Transaction-counted persistence filtering before isolation.
- Degraded duplex operation after one isolation.
- Post-isolation standby qualification and atomic logical promotion.
- Explicit distinction between transaction completion and result validity.
- Testbench-only fault injection, assertions, and repeatable campaigns.

### 2.2 Out of scope

- Physical FPGA implementation, board bring-up, timing closure, power, or resource utilisation.
- Configuration-memory SEU injection, scrubbing, partial reconfiguration, or radiation testing.
- Real sensor interfaces, ARINC 653, AFDX, CAN, or physical inter-channel networks.
- Multi-clock/asynchronous operation.
- Full implementation of the DLR RMC/CLI/CCI framework or generation of FPGA IP.
- Actual flight-control laws, flight dynamics, or operational aircraft data.
- Certification or compliance claims against DO-254, DO-178C, ARP4754A, or ARP4761A.
- General Byzantine fault-tolerant consensus.
- Automatic reintegration or automatic second-fault isolation after D has been promoted.

## 3. Terminology

- **Replica:** One instance of the deterministic processing function.
- **Active replica:** A replica whose result participates in operational consensus.
- **Warm standby:** D, which processes the same captured transaction but is excluded from triplex voting until promoted.
- **Shadow monitoring:** Pre-isolation observation of D for analysis only; no promotion streak is accumulated.
- **Consensus:** At least two active replicas produce the same complete valid record for the same transaction.
- **Unique outlier:** The one active replica whose complete record differs or is unavailable while the other two provide a valid matching pair.
- **Isolation/quarantine:** Exclusion of a replica from operational voting.
- **Promotion:** Atomic role change that makes qualified D active in place of the isolated replica.
- **Response completion:** Retirement-capable response to an accepted request, regardless of whether a trustworthy result exists.
- **Result validity:** Whether the completed response contains a trustworthy result under the stated voting policy.
- **Golden reference:** Independent testbench-side expected result; never an operational voter input.
- **Operational voter:** `active_set_voter`, which supports the approved four-bit active masks and agreement masks.
- **Legacy voter:** `consensus_unit`, an independently tested A/B/C-only component not instantiated in the integrated operational path.

## 4. Design assumptions

A1. All four replicas share one clock and synchronous reset.<br>
A2. The workload is deterministic and stateless; each output depends only on the current sample and fixed configuration.<br>
A3. All replicas receive the same captured sample and sequence identifier.<br>
A4. Faults are injected at replica output/interface boundaries; transistor, routing, configuration-memory, radiation, metastability, and physical communication faults are not modelled.<br>
A5. The voter and Management Unit are trusted in the baseline architecture. Their failure is a limitation case, not a protected fault class.<br>
A6. Successful TMR masking and unique-outlier diagnosis assume no more than one active replica is faulty at a time.<br>
A7. A valid matching pair is necessary for a triplex result. No majority is inferred from three distinct records.<br>
A8. Promotion is a logical RTL role change, not FPGA partial reconfiguration.<br>
A9. One request may be outstanding. The system does not accept another request until the previous response is consumed.<br>
A10. Sequence IDs are unique within each campaign; wraparound is excluded from v0.2.

## 5. Workload model

The initial synthetic workload is unsigned saturating offset addition:

`result = min(sample_data + CAL_OFFSET, 65535)`

The input and result are 16-bit unsigned values. `CAL_OFFSET` is a non-negative generic in 0..65535, default 16. The arithmetic uses an extended intermediate width so saturation is explicit. This workload is a deterministic verification function, not an air-data equation, physical sensor model, flight-control law, or certified algorithm.

Each replica record contains `valid`, `sequence_id`, and `data`. Equality compares the complete record: both records valid, same sequence ID, and same data. The voter must not perform independent bitwise majority voting that could create a hybrid word no replica produced.

## 6. Logical architecture

```mermaid
flowchart LR
    subgraph PROD["Proposed avionics_fault_tolerance_top — not implemented"]
        REQ[Producer request] --> CORE
        subgraph CORE["Proposed avft_core — not implemented"]
            TC[Transaction Controller]
            V[Active-set voter]
            MM[Mismatch Monitor]
            MU[Management Unit]
            Q[Standby Qualifier]
            RS[Response Supervisor]
            TC --> V
            V --> MM
            V --> MU
            MM --> MU
            Q --> MU
            V --> RS
            MU --> RS
            TC --> RS
            RS --> TC
        end
        CORE --> RESP[Consumer response]
        CORE --> CAP[Captured sample and sequence outputs]
        CAP --> A[Processing replica A]
        CAP --> B[Processing replica B]
        CAP --> C[Processing replica C]
        CAP --> D[Processing replica D]
        A --> CORE
        B --> CORE
        C --> CORE
        D --> CORE
    end
```

The proposed production wrapper contains four processing replicas and one `avft_core`. The core contains the Transaction Controller, active-set voter, mismatch monitor, Management Unit, standby qualifier, and Response Supervisor. It accepts four replica records through entity ports and exposes the Transaction Controller's captured sample and sequence ID so the wrapper can drive the replicas. The wrapper connects replica outputs directly to those core record inputs; it contains no fault adapters or fault-injection controls.

The two integration entities are proposals, not implemented RTL. The VHDL-2002 integration testbench must instantiate `avft_core` and the four processing replicas separately. It inserts testbench-only fault adapters between replica outputs and the core's replica-record inputs. The core fans those same adapted records internally to the active-set voter and standby qualifier. The testbench does not intercept arbitrary internal signals of an encapsulated production wrapper. A separate fault-free wrapper smoke test instantiates `avionics_fault_tolerance_top` and verifies its external request/response wiring without fault controls.

The adapters and golden reference are testbench-only and are not part of the synthesizable operational data path.

### 6.1 Components

| Component | Responsibility | Synthesizable? | Verification |
|---|---|---:|---|
| `processing_replica` | Deterministic saturating-offset transform | Yes | Unit |
| `transaction_controller` | Request capture, one-outstanding sequencing, collection deadline, response retirement | Yes | Unit/integration |
| `active_set_voter` | Operational full-record comparison for supported four-bit active masks; selected record, agreement mask, and outlier metadata | Yes | Directed unit/integration |
| `consensus_unit` | Legacy A/B/C-only full-record comparison; independently tested and not instantiated in the integrated operational path | Yes | Directed/exhaustive unit |
| `mismatch_monitor` | Per-replica consecutive unique-outlier counters | Yes | Unit/integration |
| `management_unit` | Persistent mode and replica role lifecycle | Yes | FSM/integration |
| `standby_qualifier` | Post-isolation Q-consecutive matching window | Yes | Unit/integration |
| `response_supervisor` | Always-completing response, result-valid and quality policy | Yes | Unit/integration |
| Replica record wiring | Directly fans out valid, sequence, and data fields; there is no standalone `replica_interface` RTL entity | Top-level wiring | Integration |
| `fault_injector` | Controlled interface faults | No; testbench only | Fault campaigns |
| `golden_model` | Independent expected-result calculation | No; testbench only | Oracle checks |
| Python campaign runner | Configuration validation, simulator invocation, aggregation | Software tooling | Software tests |

### 6.2 Roles

| Replica | Initial role | Voting |
|---|---|---|
| A | Active | Yes |
| B | Active | Yes |
| C | Active | Yes |
| D | Warm standby / shadow monitoring | No |

After one active replica is isolated, D enters qualification. On promotion, D becomes active and the isolated replica remains quarantined. No spare remains. Automatic reintegration is deferred.

The recovered active set is B/C/D (`1110`). Unique outliers remain available as transaction diagnostics. Automatic second-fault isolation after promotion is not implemented in v0.2.

### 6.3 Proposed integration entities (not implemented)

| Proposed entity | Boundary and responsibility |
|---|---|
| `avft_core` | Contains the Transaction Controller, Active-Set Voter, Mismatch Monitor, Management Unit, Standby Qualifier, and Response Supervisor. Accepts external request/response handshake signals and four complete replica records through ports. Exposes `captured_sample_data` and `captured_sequence_id` outputs for processing-replica connections, plus the system response/status outputs. Internal `transaction_pending` gates replica valid signals; the mode-derived `qualification_enable`, mode-gated `triplex_transaction_close`, and shared isolation/promotion look-aheads remain internal. |
| `avionics_fault_tolerance_top` | Production-facing wrapper. Instantiates four processing replicas and one `avft_core`; connects the core's captured sample/sequence outputs to every replica and directly connects each replica output record to the corresponding core record input. Exposes the ICD producer/consumer request-response interface and status outputs. Has no fault adapters or fault-injection controls. |

The wrapper should pass one common `CAL_OFFSET` to all four processing replicas. `avft_core` should pass its timeout, mismatch-persistence, and standby-qualification generics to the corresponding contained components. These proposed top-level entities and their ports have not yet been implemented.

## 7. Consensus and response policy

### 7.1 Initial triplex mode (A/B/C)

- Three matching valid records: complete a response with `result_valid=1`, `quality=NOMINAL`.
- Exactly one matching pair: complete a response using the matching record. Before the M threshold, quality is nominal and the outlier is diagnostic-only. On the M-th consecutive unique-outlier transaction, isolate the outlier at response close and mark that transaction degraded.
- No valid matching pair: complete a response with `result_valid=0`, `quality=INVALID`. No outlier is uniquely identified and all outlier streaks are cleared.

### 7.2 Persistence filter

M counts consecutive completed transactions in initial A/B/C triplex mode in which the same active replica is the unique outlier. A clean three-way match resets all streaks. A unique outlier increments that replica and resets the others. An all-different/no-pair outcome clears all streaks. A missing/invalid replica is a unique outlier only if the other two provide a valid matching pair. The A/B/C mismatch monitor is not used to isolate a second fault after promotion.

### 7.3 Degraded duplex

After isolation, both surviving active replicas must provide identical valid records for the same sequence by the collection deadline. If they agree, complete the response with `result_valid=1`, `quality=DEGRADED`. If either is missing or they disagree, complete the response with `result_valid=0`, `quality=INVALID`.

Duplex agreement is not TMR majority protection. Documentation must not describe degraded duplex as equivalent to TMR.

### 7.4 Transaction completion

Every accepted request produces exactly one response. `response_valid` indicates a completed response waiting for consumer acceptance. `result_valid` indicates whether that response carries a trustworthy result. An invalid result must not block response retirement or future requests.

### 7.5 Recovered-triplex result quality — pending decision

The following is a proposal requiring architectural approval; it is not an approved policy or a change to the existing requirements:

| Recovered B/C/D outcome | Proposed `result_quality` |
|---|---|
| Unanimous valid agreement | `NOMINAL` |
| Unique outlier with a valid matching pair | `DEGRADED` |
| No consensus | `INVALID` |

The current Response Supervisor does not classify a valid recovered-mode unique-outlier result as degraded solely because `outlier_id_valid` is asserted. Do not change that RTL, the existing requirements, or their linked tests until this policy is approved and traced to a requirement and verification case.

## 8. Standby qualification and promotion

Before isolation, D is monitored in shadow mode but does not accumulate a qualification streak.

After isolation, D must match the two surviving active replicas for Q consecutive completed transactions. A missing, invalid, late, or mismatching standby record resets the streak. The surviving pair must also agree. Promotion is committed atomically at the response-closing edge of the Q-th qualifying transaction. That Q-th response is degraded because D was standby during its processing; the next transaction uses the promoted triplex active set. The isolated replica remains quarantined.

The workload is stateless, so no state checkpoint transfer is required. If stateful processing is introduced, the architecture must be revised to specify state synchronisation.

## 9. Persistent system modes and replica health

Persistent system modes:

- `INITIALISING`
- `TRIPLEX_NOMINAL`
- `TRIPLEX_SUSPECT`
- `DEGRADED_DUPLEX`
- `SPARE_QUALIFYING`
- `TRIPLEX_RECOVERED` (three active replicas; no spare remains)

`NO_CONSENSUS` and `UNAVAILABLE` are transaction outcomes, not sticky persistent system modes. They are represented in the response record by `result_valid=0`, `quality=INVALID`, and appropriate diagnostics.

Replica health states:

- `ACTIVE`
- `STANDBY_SHADOW`
- `STANDBY_QUALIFYING`
- `STANDBY_READY`
- `SUSPECT`
- `ISOLATED`
- `QUARANTINED`

The system mode and per-replica health state are separate concepts.

## 10. Fault model and limitations

Supported replica-output fault injections:

- Single-bit and multi-bit transient corruption.
- Persistent stuck-at-zero and stuck-at-one data.
- Persistent arbitrary wrong data.
- Omission (`valid=0`).
- Delayed/stale sequence response and timeout.
- Finite-duration burst corruption.
- Two-replica/common-cause faults as negative/limitation tests.

Limitations:

- Two faulty replicas can agree on the same wrong record and defeat majority voting.
- Three distinct records provide no basis for selecting a correct result.
- A common-mode defect can produce unanimous but incorrect output.
- The voter and Management Unit are trusted single points of failure.
- Physical configuration-memory upsets and radiation effects are not modelled.
- The system is not a general Byzantine fault-tolerant protocol.

## 11. Timing and interface contract

The ICD is authoritative for signal semantics and cycle-level timing. The key contract is: request accepted at t0; transaction register captures the request; replica records settle after t0; collection closes at t0+W; the response is registered after that closing edge; response fields remain stable until consumed. A new request is blocked until response consumption.

No implementation may rely on one clocked process observing another process's newly assigned signal value on the same edge. M and Q count completed transactions, not clock cycles.

### 11.1 System integration connections

The approved port-by-port wiring and derived glue signals are specified in the ICD. At a high level:

- The Transaction Controller's captured sample and sequence feed all four replicas. Its `transaction_pending` signal gates each testbench-adapted replica-valid signal before it fans out to the operational voter and standby qualifier; processing replicas themselves have no valid input.
- The Management Unit's active mask feeds the active-set voter and standby qualifier. The voter returns its four-bit `agreement_mask` and unique-outlier fields to the Management Unit.
- A mode decode from the registered Management Unit mode drives both `standby_qualifier.qualification_enable` and `management_unit.standby_qualification_active`. It remains asserted across inter-transaction idle gaps in degraded/qualifying modes.
- The mismatch monitor sees `transaction_close` only while the registered mode is initial triplex (`TRIPLEX_NOMINAL` or `TRIPLEX_SUSPECT`). This avoids applying its A/B/C counters to recovered B/C/D outliers.
- The same isolation and promotion look-ahead signals feed the Management Unit and Response Supervisor. The close signal fans out to the Management Unit, qualifier, Response Supervisor, and mode-gated mismatch monitor.
- Response Supervisor `response_valid` feeds Transaction Controller `response_valid`. The external consumer's `response_ready` fans out to both components. The Response Supervisor, not the Transaction Controller, drives response payload and diagnostics to the external interface.

No separate operational voter instance is wired from `consensus_unit`; it remains independently tested legacy RTL.

### 11.2 Closing-edge sequence

At t0 the Transaction Controller captures the request. Replica outputs, adapted records, and voter/qualifier combinational decisions settle after the capture edge. Before t0+W, `transaction_close` is asserted as a look-ahead. All synchronous consumers sample the same pre-edge records, mode, masks, and look-ahead requests at t0+W. The Management Unit commits isolation/promotion, persistence and qualification counters update, and the Response Supervisor registers the response on that edge. Any post-edge active-mask change may recompute the combinational voter, but cannot alter the registered response. Response consumption occurs on a later rising edge; a new request can only be accepted on a subsequent edge.

## 12. Configuration model

The later Python campaign runner reads YAML and maps supported settings to VHDL generics and testbench scenarios. YAML is not parsed inside synthesizable RTL.

Initial fields: architecture profile (`static_tmr`, `tmr_diagnosis`, `triplex_warm_spare`), data width, sequence width, M, Q, response timeout, CAL_OFFSET, fault scenario list, target replica, fault type, start transaction, duration, payload/mask, and deterministic seed.

Reject unknown fields, invalid replica IDs, non-positive timing values, impossible active/standby combinations, and malformed scenarios.

## 13. Candidate experimental contribution

The implementation is not claimed to be novel. Candidate contribution:

> A reproducible, configuration-driven RTL experiment workflow comparing static TMR, persistence-based diagnosis, and guarded warm-standby admission/recovery under specified transient, persistent, omission, and multi-replica fault scenarios, with explicit measurement of output correctness, false isolation, detection/isolation latency, degraded duration, promotion latency, and unsafe-valid outputs.

This remains provisional until broader prior-art review of diagnosis debounce, spare qualification, and comparable TMR-plus-spare systems is completed.

## 14. Approval gates

Do not start RTL implementation until the following are approved together:

- synthetic workload and arithmetic semantics;
- request/response completion and result-valid semantics;
- cycle-level timing and collection deadline;
- M and Q counting and reset semantics;
- integration test coverage for the approved top-level connection contract and same-edge transitions;
- recovered-triplex result quality and its requirements traceability;
- triplex, degraded, no-consensus, and unavailable response policies;
- standby shadow/qualification/promotion lifecycle;
- configuration schema;
- requirements-to-tests traceability;
- clean-checkout toolchain smoke-test procedure.
