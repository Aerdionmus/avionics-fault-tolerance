# System Architecture Specification (SAS)

**Document ID:** SAS-AVFT-001  
**Version:** 0.1 — proposed baseline  
**Date:** 2026-12-19  
**Status:** Draft for review; not an implementation authorization

## 1. Purpose

Specify a simulation-first RTL architecture for studying redundancy management on an avionics-inspired deterministic sensor-processing workload. This document constrains the implementation so that the project remains achievable without a physical FPGA board.

## 2. System boundary

### 2.1 In scope

- A single synchronous clock domain.
- Four logically independent processing replicas: three active and one warm standby.
- Identical deterministic processing of a common input sample.
- Full-record exact consensus over `(valid, sequence_id, data)`.
- Detection of a unique outlier when two active replicas agree and the third does not.
- Persistence/debounce before isolating a repeatedly inconsistent replica.
- Standby qualification against the two surviving replicas.
- Logical role reassignment at a clock boundary.
- A degraded mode and output suppression when a valid consensus cannot be established.
- Testbench-only fault injection and repeatable simulation campaigns.

### 2.2 Out of scope

- Physical FPGA implementation, board bring-up, timing closure, power measurement, or resource utilisation.
- FPGA configuration-memory SEU injection, scrubbing, or dynamic partial reconfiguration.
- Real sensor interfaces, ARINC 653, AFDX, CAN, or physical inter-channel networks.
- Multi-clock/asynchronous lane operation.
- Full implementation of the DLR RMC/CLI/CCI framework or generation of FPGA IP.
- Actual flight-control laws, flight dynamics, or operational aircraft data.
- Certification or compliance claims against DO-254, DO-178C, ARP4754A, or ARP4761A.
- General Byzantine fault-tolerant consensus.

## 3. Terminology

- **Replica / processing lane:** One instance of the deterministic processing function. The project uses “replica” in its own model to avoid conflating the DLR paper's channel and lane hierarchy.
- **Active replica:** A replica whose result participates in operational consensus.
- **Warm standby:** A replica that processes the same input stream but is excluded from voting until promoted.
- **Consensus:** Two or more active replicas produce the same complete valid result record for the same input sequence.
- **Outlier:** The one active replica whose complete record differs when the other two active replicas agree. This identifies inconsistency; it does not prove the outlier's internal root cause.
- **Quarantine / isolation:** A replica is excluded from operational voting.
- **Promotion:** A qualified warm-standby replica takes the place of an isolated active replica.
- **Golden reference:** Testbench-side expected result, independent of the DUT. It is used for evaluation and is not an operational voter input.

## 4. Design assumptions

A1. All four replicas share one clock and reset in the first implementation.  
A2. The workload is deterministic and stateless: each output depends only on the current input sample and fixed configuration. This makes a warm standby meaningfully synchronised without state-transfer logic.  
A3. All replicas receive the same input sample and sequence identifier.  
A4. The initial fault model injects faults at the replica output/interface boundary. It does not model transistor-level, routing, configuration-memory, radiation, metastability, or physical communication faults.  
A5. The voter and Management Unit are trusted in the baseline architecture. Fault injection into these single points of failure is used to document limitations, not to claim protection against them.  
A6. No more than one active replica is assumed faulty for successful TMR masking and unique-outlier diagnosis. Multi-replica and common-cause faults are negative/limitation tests.  
A7. A single matching pair is necessary for a valid triplex consensus. If all three complete records differ, no majority is inferred.  
A8. A standby promotion is a logical RTL role change, not FPGA partial reconfiguration.

## 5. Workload model

Use a small, deterministic 16-bit sensor-conditioning transform as a representative workload. The exact transform and arithmetic semantics (including overflow/saturation) must be frozen in the requirements before RTL work. It is a synthetic verification workload, not an air-data equation, flight-control law, or certified sensor algorithm.

Each result record comprises:

- `valid`: indicates whether the result is available for this sample;
- `sequence_id`: identifies the input sample being processed;
- `data`: the 16-bit processed value.

The consensus unit compares the complete record. It must not perform independent bitwise majority voting that could construct a word not produced by any replica.

## 6. Logical architecture

### 6.0 Architecture overview

```mermaid
flowchart LR
    IN[Sample + sequence ID] --> A[Replica A — active]
    IN --> B[Replica B — active]
    IN --> C[Replica C — active]
    IN --> D[Replica D — warm standby]
    A --> V[Exact consensus unit]
    B --> V
    C --> V
    V --> M[Mismatch monitor + Management Unit]
    D --> Q[Standby qualifier]
    M --> O[Output supervisor]
    M --> Q
    Q --> M
    O --> OUT[Valid / degraded / invalid result]
    M --> STATUS[Mode and health status]
```

Fault injection adapters and the golden reference exist only in the testbench around the RTL interfaces; they are intentionally omitted from the operational data path.

### 6.1 Top-level data path

`input_sample + sequence_id` fans out to replicas A, B, C, and D. A, B, and C are initially active. D is warm standby. Each replica returns a result record. The consensus unit examines only the active set. The Management Unit receives consensus diagnostics and channel health information. The output supervisor publishes data only when the selected operating mode permits it.

### 6.2 Components

| Component | Responsibility | Synthesizable RTL? | Verification owner |
|---|---|---:|---|
| `processing_replica` | Deterministic sensor-conditioning workload | Yes | Unit testbench |
| `replica_interface` | Carries result, valid, and sequence metadata | Yes | Unit/integration testbench |
| `consensus_unit` | Full-record pairwise comparison; selected result; agreement and outlier metadata | Yes | Exhaustive directed unit tests |
| `mismatch_monitor` | Per-replica consecutive mismatch counters and timeout tracking | Yes | Unit/integration testbench |
| `management_unit` | System mode and replica health/role lifecycle | Yes | FSM testbench |
| `standby_qualifier` | Requires a configured window of matching standby samples | Yes | Unit/integration testbench |
| `output_supervisor` | Validity, quality/degraded indication, fail-silent output policy | Yes | Integration testbench |
| `fault_injector` | Injects controlled faults into result interfaces | **No; testbench only** | Fault campaign |
| `golden_model` | Computes expected result independently | **No; testbench only** | Testbench oracle |
| Python campaign runner | Reads experiment configuration, invokes simulations, aggregates outputs | Software tooling | Script tests |

### 6.3 Proposed signal-level interfaces

The proposed entity ports and cycle-level handshake are defined in `interface-control-document.md`. The following is the intended logical contract, not final VHDL syntax.

**System inputs**

- `clk`, active-low synchronous reset `rst_n`
- `sample_valid`, `sample_ready`
- `sample_sequence_id`
- `sample_data[15:0]`

**Replica result interface (per replica)**

- `result_valid`
- `result_sequence_id`
- `result_data[15:0]`

**System outputs**

- `result_valid`, `result_ready`
- `result_sequence_id`
- `result_data[15:0]`
- `result_quality` (`NOMINAL`, `DEGRADED`, `INVALID`)
- `system_mode`
- `active_replica_mask[3:0]`
- `isolated_replica_mask[3:0]`
- `suspect_replica_mask[3:0]`
- one-cycle diagnostic/event indicators, where appropriate

### 6.4 Initial roles

| Replica | Initial role | Voting participation |
|---|---|---|
| A | Active | Yes |
| B | Active | Yes |
| C | Active | Yes |
| D | Warm standby | No; shadow processing/qualification only |

After a successful promotion, D becomes active and the isolated replica remains quarantined. Automatic reintegration of the quarantined replica is deferred.

## 7. Consensus and diagnosis policy

### 7.1 Record equality

Two records agree only when both are valid and their `sequence_id` and `data` fields match exactly. Invalid or stale/mismatched sequence results do not count as a matching vote.

### 7.2 Three-active mode

- If all three active records match, publish the common record with `NOMINAL` quality.
- If exactly one pair matches, publish the matching record and flag the third replica as an outlier candidate.
- If no pair matches, publish `result_valid = 0`, set quality to `INVALID`, and report `NO_CONSENSUS` for that sample. No channel is isolated solely from an ambiguous all-different observation.

### 7.3 Persistence filter

A one-sample disagreement is reported and masked when a unique pair exists, but it does not necessarily trigger isolation. The same replica must be the unique outlier for `M` consecutive completed sample transactions before it is isolated. A clean matching sample resets that replica's consecutive counter. `M` is a generic/configurable experiment parameter; the first deterministic baseline uses `M = 2`, with a planned sweep of 1, 2, 3, and 4.

### 7.4 Degraded two-active mode

After isolating one active replica, two active replicas remain. Their agreement is not a majority in the TMR sense. The prototype may publish their result only when both complete records match, and it must mark the output `DEGRADED`. If they disagree or either misses the deadline, suppress the output (`INVALID`). Documentation and reports must not describe this as TMR-level protection.

### 7.5 No-consensus mode

Whenever no valid matching pair exists in triplex mode, or the two remaining replicas disagree in degraded mode, the result supervisor must suppress the sample. It must not silently reuse stale data as a valid current result.

## 8. Standby qualification and promotion

D processes the same stateless input stream but does not participate in operational consensus.

Promotion is permitted only when:

1. One active replica has been isolated following the configured persistence rule.
2. The two remaining active replicas agree on complete records for the same sequence identifiers.
3. D agrees with that pair for `Q = 3` consecutive valid sample transactions in the initial baseline; the planned sweep is 1, 3, and 5.
4. The promotion decision is committed on a clock boundary.

If any qualification sample fails, the qualification counter resets. If D fails qualification, the system remains degraded and D is not promoted. The isolated replica remains quarantined. Reintroducing it is a future extension.

Because the workload is stateless and synchronous, this qualification method does not require state checkpoint transfer. If the workload becomes stateful, the architecture must be revised to specify state synchronisation; simply comparing outputs will not be sufficient.

## 9. System modes and replica health

### 9.1 System modes

- `INITIALISING`
- `TRIPLEX_NOMINAL`
- `TRIPLEX_SUSPECT`
- `DEGRADED_DUPLEX`
- `SPARE_QUALIFYING`
- `PROMOTION_COMMIT`
- `NO_CONSENSUS`
- `UNAVAILABLE`

### 9.2 Replica health states

- `ACTIVE`
- `STANDBY`
- `SUSPECT`
- `ISOLATED`
- `QUARANTINED`

System mode and replica health are separate concepts; do not collapse both into one overgrown FSM.

### 9.3 Main transitions

| Current mode | Condition | Action / next mode |
|---|---|---|
| INITIALISING | A/B/C provide valid initial records; initial configuration loaded | TRIPLEX_NOMINAL; D begins/continues standby qualification |
| TRIPLEX_NOMINAL | All three agree | Remain TRIPLEX_NOMINAL; publish nominal result |
| TRIPLEX_NOMINAL | Unique pair; outlier streak below M | TRIPLEX_SUSPECT; publish pair result as nominal, raise diagnostic |
| TRIPLEX_SUSPECT | Outlier clears | Return TRIPLEX_NOMINAL; clear its consecutive mismatch streak |
| TRIPLEX_SUSPECT | Same outlier persists for M transactions | Isolate outlier; enter DEGRADED_DUPLEX |
| Any triplex mode | No unique pair | NO_CONSENSUS for the affected sample; suppress output |
| DEGRADED_DUPLEX | Remaining pair agrees; D has not met Q | Remain DEGRADED_DUPLEX; publish degraded result |
| DEGRADED_DUPLEX | Remaining pair and D agree for Q consecutive samples | SPARE_QUALIFYING then PROMOTION_COMMIT |
| PROMOTION_COMMIT | Role update completes atomically | TRIPLEX_NOMINAL with D active; old replica quarantined; no spare remains |
| DEGRADED_DUPLEX | Remaining pair disagrees or misses deadline | UNAVAILABLE for that sample; suppress output |
| Any mode | Reset | INITIALISING; clear counters and restore initial roles |

The precise cycle-by-cycle sequencing of sample completion, mismatch counting, and role commitment must be written in a timing table before coding.

## 10. Fault model

### 10.1 Supported replica-output fault injections

- Single-bit transient corruption.
- Multi-bit transient corruption.
- Persistent stuck-at-zero and stuck-at-one data.
- Persistent arbitrary wrong data.
- Omission (`valid = 0`).
- Delayed/stale sequence response and timeout.
- A finite-duration burst.
- Two-replica/common-cause faults as limitation tests.

### 10.2 Diagnostic limitations to test and document

- Two faulty replicas can agree on the same wrong record and defeat majority voting.
- If all three active records differ, the voter cannot identify a correct result from those records alone.
- A common-mode defect in all replicas can produce unanimous but incorrect output.
- The voter and Management Unit are trusted single points of failure in the baseline design.
- The model does not inject physical configuration-memory upsets or model radiation effects.
- One arbitrary faulty replica does not make this a general Byzantine fault-tolerant protocol.

## 11. Interface and timing contract

The proposed external handshake and signal meanings are defined in `interface-control-document.md`. The initial system permits one outstanding sample transaction: a request is accepted using `sample_valid/sample_ready`; responses are held using `result_valid/result_ready`. The design is synchronous, single-clock, and follows the one-cycle nominal replica-response contract specified in the ICD. A bounded collection window handles omissions/delays. `M` and `Q` count completed sample transactions, not raw clock cycles. This deliberately trades throughput for a simpler and auditable first implementation.

## 12. Configuration model

The later experiment runner will read YAML and map supported settings to VHDL generics and testbench scenario inputs. YAML is not parsed inside synthesizable RTL.

Initial configuration fields:

- architecture profile (`static_tmr`, `triplex_warm_spare`)
- data width and sequence width
- mismatch persistence threshold `M`
- standby qualification window `Q`
- lane response deadline
- fault scenario list, target replica, fault type, start sample, duration, payload/mask, and deterministic seed

The schema must reject unknown fields, invalid replica identifiers, non-positive timing values, impossible active/standby combinations, and malformed scenarios.

## 13. Candidate experimental contribution

The implementation itself is not claimed to be novel. Candidate contribution:

> A reproducible, configuration-driven RTL experiment workflow for comparing static TMR with a guarded warm-standby admission and recovery policy under specified transient, persistent, omission, and multi-replica fault scenarios, with explicit measurement of output correctness, false isolation, detection latency, degraded duration, and recovery latency.

The research-gap claim remains provisional until a broader search compares this exact combination against existing TMR-plus-spare, fault-management, model-based FDIR, and automated fault-campaign frameworks.

## 14. Architecture approval gates

Do not start RTL implementation until the following are approved:

- exact synthetic workload and arithmetic semantics;
- reset and sample timing semantics;
- cycle-level definition of `M`, `Q`, and timeout;
- output policy in triplex, degraded, no-consensus, and unavailable modes;
- configuration schema;
- requirements-to-tests traceability;
- repository/toolchain smoke-test procedure.
