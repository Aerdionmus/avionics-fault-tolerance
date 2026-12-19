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
    IN[Accepted sample + sequence ID] --> REG[Transaction register]
    REG --> A[Replica A — active]
    REG --> B[Replica B — active]
    REG --> C[Replica C — active]
    REG --> D[Replica D — standby]
    A --> FI[TB fault adapters]
    B --> FI
    C --> FI
    D --> Q[Standby monitor / qualifier]
    FI --> V[Exact-record consensus]
    V --> MM[Mismatch monitor]
    MM --> MU[Management Unit]
    Q --> MU
    V --> OS[Response supervisor]
    MU --> OS
    OS --> RESP[Completed response record]
    MU --> STATUS[Current mode and replica masks]
```

The fault adapters and golden reference are testbench-only. They are not part of the synthesizable operational data path.

### 6.1 Components

| Component | Responsibility | Synthesizable? | Verification |
|---|---|---:|---|
| `processing_replica` | Deterministic saturating-offset transform | Yes | Unit |
| `transaction_controller` | Request capture, one-outstanding sequencing, collection deadline, response retirement | Yes | Unit/integration |
| `replica_interface` | Carries valid, sequence, and data records | Yes | Unit/integration |
| `consensus_unit` | Full-record comparison, selected record, agreement/outlier metadata | Yes | Directed/exhaustive unit |
| `mismatch_monitor` | Per-replica consecutive unique-outlier counters | Yes | Unit/integration |
| `management_unit` | Persistent mode and replica role lifecycle | Yes | FSM/integration |
| `standby_qualifier` | Post-isolation Q-consecutive matching window | Yes | Unit/integration |
| `response_supervisor` | Always-completing response, result-valid and quality policy | Yes | Unit/integration |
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

## 7. Consensus and response policy

### 7.1 Triplex mode

- Three matching valid records: complete a response with `result_valid=1`, `quality=NOMINAL`.
- Exactly one matching pair: complete a response using the matching record. Before the M threshold, quality is nominal and the outlier is diagnostic-only. On the M-th consecutive unique-outlier transaction, isolate the outlier at response close and mark that transaction degraded.
- No valid matching pair: complete a response with `result_valid=0`, `quality=INVALID`. No outlier is uniquely identified and all outlier streaks are cleared.

### 7.2 Persistence filter

M counts consecutive completed transactions in which the same active replica is the unique outlier. A clean three-way match resets all streaks. A unique outlier increments that replica and resets the others. An all-different/no-pair outcome clears all streaks. A missing/invalid replica is a unique outlier only if the other two provide a valid matching pair.

### 7.3 Degraded duplex

After isolation, both surviving active replicas must provide identical valid records for the same sequence by the collection deadline. If they agree, complete the response with `result_valid=1`, `quality=DEGRADED`. If either is missing or they disagree, complete the response with `result_valid=0`, `quality=INVALID`.

Duplex agreement is not TMR majority protection. Documentation must not describe degraded duplex as equivalent to TMR.

### 7.4 Transaction completion

Every accepted request produces exactly one response. `response_valid` indicates a completed response waiting for consumer acceptance. `result_valid` indicates whether that response carries a trustworthy result. An invalid result must not block response retirement or future requests.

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
- triplex, degraded, no-consensus, and unavailable response policies;
- standby shadow/qualification/promotion lifecycle;
- configuration schema;
- requirements-to-tests traceability;
- clean-checkout toolchain smoke-test procedure.
