# Interface Control Document (ICD)

**Document ID:** ICD-AVFT-001  
**Version:** 0.1 — proposed baseline  
**Date:** 2026-12-19  
**Status:** Draft; ports are not yet authorised for RTL implementation

## 1. Clock and reset

- One rising-edge clock domain: `clk`.
- Reset: active-low, synchronous (`rst_n`). All stateful entities sample reset on the rising edge of `clk`.
- No asynchronous clock-domain crossing is modelled.

## 2. External transaction interface

The top-level uses a simple ready/valid request and response interface. It supports **one outstanding sample transaction** in the initial release. This deliberately simplifies alignment, timeout handling, and recovery reasoning; pipelining is deferred.

### 2.1 Input request

| Signal | Direction | Width | Meaning |
|---|---|---:|---|
| `sample_valid` | In | 1 | Producer presents a sample request |
| `sample_ready` | Out | 1 | System can accept a new request |
| `sample_data` | In | 16 | Unsigned raw synthetic sensor sample |
| `sample_sequence_id` | In | 16 | Unique transaction identifier during a run |

A request is accepted on a rising edge when `sample_valid = 1` and `sample_ready = 1`. The producer must hold request fields stable until acceptance. A sequence identifier must not be reused during one simulation run. Tests must cover boundary values; wraparound during a single campaign is avoided by keeping the campaign shorter than the sequence space.

### 2.2 Output response

| Signal | Direction | Width | Meaning |
|---|---|---:|---|
| `result_valid` | Out | 1 | A completed response is available |
| `result_ready` | In | 1 | Consumer can accept the response |
| `result_data` | Out | 16 | Selected result; meaningful only when valid |
| `result_sequence_id` | Out | 16 | Sequence identifier of the accepted input |
| `result_quality` | Out | 2 | `00` nominal, `01` degraded, `10` invalid; `11` reserved |

A response is consumed on a rising edge when `result_valid = 1` and `result_ready = 1`. The system holds the response and its metadata stable while `result_valid = 1` and `result_ready = 0`. `result_data` must be ignored when `result_valid = 0`; the implementation should drive a deterministic benign value in that case to simplify waveform inspection.

### 2.3 Diagnostic/status outputs

| Signal | Direction | Width | Meaning |
|---|---|---:|---|
| `system_mode` | Out | 4 | Encoded system mode from a package of named constants |
| `active_replica_mask` | Out | 4 | Bit 0=A, 1=B, 2=C, 3=D; `1` means voting-active |
| `suspect_replica_mask` | Out | 4 | Replica currently flagged as inconsistent |
| `isolated_replica_mask` | Out | 4 | Replica excluded/quarantined |
| `standby_ready` | Out | 1 | D has passed its configured health qualification |
| `diagnostic_event` | Out | 1 | One-transaction diagnostic event pulse |
| `outlier_id_valid` | Out | 1 | `outlier_id` is meaningful when asserted |
| `outlier_id` | Out | 2 | 0=A, 1=B, 2=C, 3=D |

The status encoding values must be defined once in a package and referenced symbolically. They must not be duplicated as unexplained literals across RTL and testbench files.

## 3. Processing replica interface

Each replica receives the same accepted `sample_data` and `sample_sequence_id` and returns:

- `replica_valid`;
- `replica_sequence_id`;
- `replica_data`.

Nominal processing latency is one rising-edge cycle from accepted request to registered result, with the same latency for all four replicas. The testbench may inject omission or delay at the replica result boundary. No replica backpressure is modelled.

## 4. Workload arithmetic

The initial synthetic sensor-conditioning workload is unsigned saturating offset addition:

`result = min(sample_data + CAL_OFFSET, 65535)`

- `sample_data` and `result` are unsigned 16-bit values.
- `CAL_OFFSET` is a generic; the initial default is 16.
- Arithmetic must use `ieee.numeric_std` and an extended intermediate width so overflow is detected before saturation.
- The golden model must implement the mathematical definition independently in the testbench/software analysis, not call the RTL function.

This workload exists to provide a deterministic and reviewable processing function. It is not a physical sensor model, airspeed equation, flight-control law, or certified avionics algorithm.

## 5. Transaction collection and timeout

- Only one request may be outstanding.
- At edge `t0`, the request handshake is accepted and the system captures the sample and sequence identifier. The processing replicas operate from that captured request. Under nominal operation, a replica's result record is stable for collection at edge `t0 + 1`. The implementation must preserve this edge-level contract; VHDL delta-cycle behaviour must not be used as an implicit timing assumption.
- After acceptance, the system collects results from all currently active replicas until either all have responded for the same sequence identifier or `LANE_RESPONSE_TIMEOUT_CYCLES` expires. The timeout is measured in rising clock edges after `t0`; its minimum legal value is 1.
- The active-set collection window closes at the deadline. Missing, invalid, or wrong-sequence responses are treated as non-matching records for that transaction.
- In triplex mode, a matching valid pair at window closure can establish consensus even if the third response is missing; the missing replica becomes the outlier candidate.
- In degraded duplex mode, both remaining active replicas must return matching valid records by the deadline. One response is not sufficient.
- The warm standby response is monitored independently. A missing or mismatching standby response clears its qualification streak but does not suppress a valid active triplex output.
- Once the collection window closes, the consensus/management decision is registered and the response is presented through `result_valid/result_ready`. The response remains stable until consumed.
- The transaction in which the M-th consecutive unique-outlier observation occurs is selected from the matching pair and marked `DEGRADED`; isolation is committed before the next request is accepted. The Q-sample standby qualification window starts with the next accepted request after isolation.
- The system does not accept another sample until the response is consumed. This means no queueing, pipelining, or throughput claim in the initial version.
- `NO_CONSENSUS` and `UNAVAILABLE` describe the current transaction's inability to produce a valid result; they do not permanently latch the architecture into a failed state. A later transaction can restore consensus, but it does not automatically clear an already isolated replica.
- If no unique pair is found in a triplex transaction, no replica is identified as the outlier and all per-replica consecutive-outlier streaks are cleared.

## 6. Parameter semantics

| Parameter | Unit | Meaning |
|---|---|---|
| `MISMATCH_PERSISTENCE` (M) | Completed sample transactions | Number of consecutive unique-outlier transactions for the same replica before isolation |
| `STANDBY_QUALIFY_SAMPLES` (Q) | Completed sample transactions | Number of consecutive matching transactions required before D can be promoted |
| `LANE_RESPONSE_TIMEOUT_CYCLES` | Clock cycles | Maximum collection window after accepting a request |
| `CAL_OFFSET` | Unsigned data units | Offset used by the synthetic workload |

**Initial baseline defaults (for reproducible first experiments, not claimed optimal):** `M = 2`, `Q = 3`, `LANE_RESPONSE_TIMEOUT_CYCLES = 2`, and `CAL_OFFSET = 16`. Nominal replica output is expected at `t0 + 1`; a timeout of 2 permits one additional collection cycle. Parameter sweeps will vary `M` over `{1, 2, 3, 4}`, `Q` over `{1, 3, 5}`, and timeout over `{1, 2, 3}` where relevant.

A clean matching transaction resets the corresponding active-replica mismatch streak. A failed standby qualification transaction resets D's qualification streak. M and Q are positive integer generics and must be tested at their boundary values.

## 7. Testbench-only fault injection boundary

The testbench inserts fault adapters between each replica and the consensus unit. These adapters can corrupt data, suppress `valid`, alter sequence IDs, or delay a response. They are not instantiated in the synthesizable production top-level. Multi-replica common-cause and voter/Management Unit fault scenarios are separate limitation campaigns.
