# Interface Control Document (ICD)

**Document ID:** ICD-AVFT-001<br>
**Version:** 0.2 — approved working baseline<br>
**Date:** 2026-12-19<br>
**Status:** Draft for review; not an implementation authorization

## 1. Clock and reset

- One rising-edge clock domain: `clk`.
- Reset is active-low and synchronous: `rst_n`. All stateful entities sample reset on the rising edge of `clk`.
- Reset clears pending transaction state, response state, counters, diagnostics, and replica-role state. Initial roles are A/B/C active and D standby.
- No asynchronous clock-domain crossing is modelled.

## 2. External transaction interface

The top-level uses ready/valid request and response handshakes. The initial release supports **one outstanding transaction**. A transaction always produces a response, including when no trustworthy result can be computed.

### 2.1 Input request

| Signal | Direction | Width | Meaning |
|---|---|---:|---|
| `sample_valid` | In | 1 | Producer presents a sample request |
| `sample_ready` | Out | 1 | System can accept a new request |
| `sample_data` | In | 16 | Unsigned raw synthetic sensor sample |
| `sample_sequence_id` | In | 16 | Transaction identifier |

A request is accepted on a rising edge when `sample_valid = 1` and `sample_ready = 1`. The producer holds all request fields stable until acceptance. A sequence identifier must not be reused within a campaign. Campaigns do not wrap the 16-bit sequence space in v0.2; boundary and stale-tag behaviour are tested, but wraparound support is not claimed.

### 2.2 Response interface: completion versus result validity

| Signal | Direction | Width | Meaning |
|---|---|---:|---|
| `response_valid` | Out | 1 | A transaction has completed and its response record is available |
| `response_ready` | In | 1 | Consumer can accept the response record |
| `response_sequence_id` | Out | 16 | Sequence identifier of the completed request |
| `result_valid` | Out | 1 | The response contains a trustworthy computed result |
| `result_data` | Out | 16 | Result data; meaningful only when `result_valid = 1` |
| `result_quality` | Out | 2 | `00` nominal, `01` degraded, `10` invalid; `11` reserved |
| `diagnostic_event` | Out | 1 | Transaction-scoped diagnostic event indicator |
| `outlier_id_valid` | Out | 1 | `outlier_id` is meaningful when asserted |
| `outlier_id` | Out | 2 | 0=A, 1=B, 2=C, 3=D |

**Critical distinction:** `response_valid` means the transaction has completed. `result_valid` means the computed data is trustworthy under the declared voting policy. They are not interchangeable.

Every accepted request must eventually produce exactly one response record. If no valid consensus exists, the system asserts `response_valid = 1`, sets `result_valid = 0`, sets `result_quality = INVALID`, and returns the original `response_sequence_id`. The system must not wait for `result_valid` to become true before retiring the transaction.

A response is consumed on a rising edge when `response_valid = 1` and `response_ready = 1`. All response fields, including diagnostics, remain stable while `response_valid = 1` and `response_ready = 0`.

When `result_valid = 0`, `result_data` is driven to a deterministic benign value of zero. Consumers and testbenches must ignore `result_data` unless `result_valid = 1`. `result_quality = INVALID` is meaningful for a completed response even when `result_valid = 0`.

`diagnostic_event`, `outlier_id_valid`, and `outlier_id` are part of the response record and remain stable under response backpressure. They are not one-clock pulses that can disappear before the consumer accepts the response.

### 2.3 Diagnostic and state outputs

| Signal | Direction | Width | Meaning |
|---|---|---:|---|
| `system_mode` | Out | 4 | Encoded current system mode from named package constants |
| `active_replica_mask` | Out | 4 | Bit 0=A, 1=B, 2=C, 3=D; `1` means voting-active |
| `suspect_replica_mask` | Out | 4 | Current suspect/outlier indication |
| `isolated_replica_mask` | Out | 4 | Replica excluded/quarantined |
| `standby_ready` | Out | 1 | Combinational pre-close indication that the current transaction-closing edge is eligible for standby promotion; asserted before the Q-th closing edge and deasserted after promotion commits. It is not persistent readiness after D has been promoted. |

These state outputs describe the current architecture state, not necessarily the historical state at the start of a response transaction. If transaction-start state is required for analysis, it must be recorded in the testbench evidence.

The status encoding values are defined once in a package and referenced symbolically. They must not be duplicated as unexplained literals.

## 3. Replica processing interface

Each replica receives the captured `sample_data` and `sample_sequence_id` and returns:

- `replica_valid`;
- `replica_sequence_id`;
- `replica_data`.

The baseline replica transform is combinational from a transaction register captured at request acceptance. The captured transaction register is updated at edge `t0`; replica records become stable after the corresponding VHDL delta-cycle settling. The collector samples the records on a later rising edge. This avoids relying on one clocked process observing another process's newly assigned registered outputs on the same edge.

There is no replica backpressure. The testbench may inject omission, corruption, stale sequence tags, or delay at the replica-result boundary.

## 4. Workload arithmetic

The synthetic workload is unsigned saturating offset addition:

`result = min(sample_data + CAL_OFFSET, 65535)`

- `sample_data` and `result` are unsigned 16-bit values.
- `CAL_OFFSET` is a non-negative generic with legal range 0 through 65535; default 16.
- Arithmetic uses `ieee.numeric_std` and an extended intermediate width of at least 17 bits before saturation.
- The independent golden model implements the mathematical definition separately; it must not call or share the DUT arithmetic function.
- The workload is synthetic and is not a physical sensor model, air-data equation, flight-control law, or certified avionics algorithm.

## 5. Cycle-level transaction timing

### 5.1 Baseline timing convention

Let `t0` be the rising edge at which the request handshake is accepted.

1. At `t0`, the system captures sample data and sequence ID and marks one transaction pending.
2. After `t0` and VHDL delta-cycle settling, the four deterministic replica transforms present their result records for the captured transaction.
3. The collection window is measured in rising edges after `t0`. At edge `t0 + W`, where `W = LANE_RESPONSE_TIMEOUT_CYCLES`, the collector closes the window and evaluates all active-replica records that are valid, have the captured sequence ID, and are stable by that edge.
4. The baseline response is registered at the closing edge. It is therefore available after the closing edge and delta-cycle settling. It is not consumed on that same edge.
5. The response remains stable until the `response_valid && response_ready` handshake.
6. No new request is accepted while a transaction is pending or a response is waiting to be consumed.

The nominal replica record is available after `t0` and is sampled at the first eligible collection edge. A timeout of 1 therefore closes the window at `t0+1`; values 2 and 3 permit additional cycles for delayed replicas. The timeout generic has a legal minimum of 1.

### 5.2 Timing table

| Event | Edge / interval | Required behaviour |
|---|---|---|
| Request accepted | `t0` | Capture input and sequence ID; begin one transaction |
| Replica records settle | After `t0` delta cycles | Nominal deterministic records become available |
| Earliest collection/close | `t0+1` for W=1 | Sample eligible replica records and decide |
| Later close | `t0+W` | Close collection window; missing/late records are unavailable for this transaction |
| Response presented | After `t0+W` | `response_valid` asserted; response fields registered |
| Response consumed | Any later rising edge with ready=1 | Retire response; a subsequent request may be accepted |

A response arriving after the collection window closes is stale for that transaction and must not alter the already registered response or be attributed to a later transaction. Since the baseline allows one outstanding transaction and uses sequence tags, stale responses are detectable and ignored.

### 5.3 Collection and consensus rules

- A valid record must have `replica_valid = 1` and a sequence ID equal to the captured request sequence ID.
- Invalid, missing, stale-sequence, or late records do not count as matching votes.
- In triplex mode, a matching pair by the deadline establishes consensus even if the third active replica is missing. The missing or differing replica is the outlier candidate.
- If all three active records differ or fewer than two valid matching records exist, the response is completed with `result_valid = 0` and `result_quality = INVALID`. No outlier is uniquely identified.
- In degraded duplex mode, both remaining active replicas must provide matching valid records by the deadline. A single response is insufficient.
- The standby record is monitored independently. Before isolation, its mismatch does not suppress a valid triplex result. After isolation, it participates in the Q-sample qualification rule.
- A timeout or no-consensus outcome still produces a response record and retires the transaction.

## 6. Persistence, isolation, and promotion timing

### 6.1 Mismatch persistence

`MISMATCH_PERSISTENCE` (M) counts consecutive completed triplex transactions in which the same active replica is the unique outlier against a matching pair.

- A clean three-way agreement resets all active outlier streaks.
- A unique outlier increments that replica's streak and resets the other active replicas' streaks.
- An all-different/no-pair transaction clears all active outlier streaks; it does not identify or isolate a replica.
- A missing/invalid active record is an outlier candidate only when the other two active replicas provide a valid matching pair.
- Isolation is committed at the response-closing edge of the M-th consecutive unique-outlier transaction.
- The M-th transaction's response is selected from the matching pair, marked `DEGRADED`, and carries the outlier diagnostic. The active mask after that edge shows the isolated replica removed.
- The next request cannot be accepted until the M-th response is consumed. The system is then in degraded duplex mode.

### 6.2 Standby qualification

Before an active replica is isolated, D is in **shadow-monitoring** state: its result can be observed for diagnostic experiments, but it does not vote and no promotion qualification streak is accumulated.

After isolation:

- The qualification counter starts at zero.
- Each subsequent completed transaction qualifies only if both surviving active replicas agree with each other and D provides the same valid complete record for the same sequence by the deadline.
- A failed, missing, invalid, late, or mismatching D record resets the qualification counter to zero.
- A failure of the surviving active pair prevents qualification and produces an invalid response for that transaction.
- `standby_ready` is asserted as a pre-close look-ahead for the Q-th qualifying transaction.
- Promotion is committed atomically at the closing edge of the Q-th qualifying transaction.
- The Q-th transaction's response remains `DEGRADED`, because D was standby during that transaction. The promoted active set applies to the next accepted transaction.
- Automatic second-fault isolation after D has been promoted is outside the v0.2 implementation scope.
- After promotion, D is active, the isolated replica remains quarantined, and no standby remains. Automatic reintegration is out of scope.

### 6.3 Parameter semantics

| Parameter | Unit | Meaning | Legal baseline range |
|---|---|---|---|
| `MISMATCH_PERSISTENCE` (M) | Completed transactions | Consecutive unique-outlier transactions before isolation | Positive integer |
| `STANDBY_QUALIFY_SAMPLES` (Q) | Completed transactions | Consecutive matching post-isolation transactions before promotion | Positive integer |
| `LANE_RESPONSE_TIMEOUT_CYCLES` | Clock cycles | Collection-window length after request acceptance | Integer >= 1 |
| `CAL_OFFSET` | Unsigned data units | Synthetic workload offset | 0..65535 |

Baseline defaults: M=2, Q=3, timeout=2 cycles, CAL_OFFSET=16. Planned sweeps: M in {1,2,3,4}, Q in {1,3,5}, timeout in {1,2,3}. These are experiment settings, not optimised values.

## 7. System and response status

`system_mode` describes persistent architecture state. `NO_CONSENSUS` and `UNAVAILABLE` are **transaction outcomes**, not sticky system modes. They are represented by `result_valid=0`, `result_quality=INVALID`, and transaction diagnostics. The system returns to its existing persistent mode after the response is consumed unless a separate defined state transition occurred.

Suggested persistent modes:

- `INITIALISING`
- `TRIPLEX_NOMINAL`
- `TRIPLEX_SUSPECT`
- `DEGRADED_DUPLEX`
- `SPARE_QUALIFYING`
- `TRIPLEX_RECOVERED` (three active, no spare remaining)

Suggested replica health states:

- `ACTIVE`
- `STANDBY_SHADOW`
- `STANDBY_QUALIFYING`
- `STANDBY_READY`
- `SUSPECT`
- `ISOLATED`
- `QUARANTINED`

System mode and per-replica health are separate concepts.

## 8. Testbench-only fault injection boundary

The testbench inserts fault adapters between replica outputs and the consensus/management logic. Adapters may corrupt data, suppress valid, alter sequence IDs, or delay responses. They are not instantiated in the synthesizable operational top-level. Multi-replica/common-cause and voter/management faults are limitation campaigns, not covered-fault claims.

## 9. Interface acceptance checks

Before RTL approval, the design review must confirm:

1. Every accepted request produces exactly one response, even when invalid.
2. Response fields remain stable under backpressure.
3. Invalid result data is ignored and driven to zero.
4. A late replica response cannot contaminate a later transaction.
5. M and Q count completed transactions, not clock cycles.
6. Isolation and promotion take effect atomically at the specified response-closing edge.
7. The Q-th qualification response is degraded; the next transaction uses the promoted active set.
8. The timing table is implemented by the RTL and testbench without delta-cycle assumptions.
