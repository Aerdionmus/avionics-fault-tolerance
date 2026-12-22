# Phase 4.3 deterministic parameter sensitivity analysis

## Executive summary

This analysis compares the 17 approved deterministic runs only within the predeclared
one-factor groups. It uses retained aggregation outputs and original CSV evidence; it
does not rerun simulations or aggregation. These results describe the configured
simulation model and testbench, not physical hardware or certified avionics.

No global winner is declared: no acceptance thresholds or design priorities were
provided, and the one-factor design does not establish W×M, W×Q, or M×Q interactions.
A deterministic observation is not a stochastic trial; no significance tests or
confidence intervals are appropriate.

- Approved source baseline: `e0cf091bfc795f5d581b2e5b64737fe44185fc5e`
- Runs: 17; metric outputs: 170
- Manifest SHA-256: `84c15b66a03115057fcd15514071ff0bf9cc28bf9bff9c4ba0d150fd9ffc9e59`
- Sensitivity matrix SHA-256: `bf9a234da039b24197a5192a6667ef6fc0d5d74d1017e64f3822a135a011e36e`
- Completed aggregation-audit record SHA-256: `eac324928b4ea96a0b4b4845f42e979922c95aee25de16b973606d583c6ef1fa`

## Metric status by profile

| Profile | ELIGIBLE | NOT_APPLICABLE |
|---|---|---|
| B1 | SDR, OM, DL, UV, RC, MS | FI, IL, SP, DD |
| B2 | SDR, OM, FI, DL, IL, DD, UV, RC, MS | SP |
| B3 | All ten metrics | None |

All per-run output statuses matched the manifest. NOT_APPLICABLE is retained as N/A,
never recoded as a zero.

## Observed W-delay timing

The commanded delays are 1, 2, and 3 cycles. The following values come from the
target replica's `adapted_valid_assert_cycle` and the transaction's recorded close
cycle. `adapted − close` is signed: negative is before close, zero is the close cycle,
and positive is after close. These observations explain changes in timeliness and
eligible IL populations; they are not inferred from W alone.

| Run | Activation tx | Commanded delay | Adapted-valid cycle | Close cycle | Adapted − close |
|---|---:|---:|---:|---:|---:|
| phase43-b1-w1 | 1 | 1 | 4 | 4 | 0 |
| phase43-b1-w1 | 3 | 2 | 11 | 10 | 1 |
| phase43-b1-w1 | 5 | 3 | 18 | 16 | 2 |
| phase43-b1-w2-r2 | 1 | 1 | 4 | 5 | -1 |
| phase43-b1-w2-r2 | 3 | 2 | 13 | 13 | 0 |
| phase43-b1-w2-r2 | 5 | 3 | 22 | 21 | 1 |
| phase43-b1-w3 | 1 | 1 | 4 | 6 | -2 |
| phase43-b1-w3 | 3 | 2 | 15 | 16 | -1 |
| phase43-b1-w3 | 5 | 3 | 26 | 26 | 0 |
| phase43-b2-w1-m2 | 1 | 1 | 4 | 4 | 0 |
| phase43-b2-w1-m2 | 3 | 2 | 13 | 12 | 1 |
| phase43-b2-w1-m2 | 5 | 3 | 22 | 20 | 2 |
| phase43-b2-w2-m2 | 1 | 1 | 4 | 5 | -1 |
| phase43-b2-w2-m2 | 3 | 2 | 15 | 15 | 0 |
| phase43-b2-w2-m2 | 5 | 3 | 26 | 25 | 1 |
| phase43-b2-w3-m2 | 1 | 1 | 4 | 6 | -2 |
| phase43-b2-w3-m2 | 3 | 2 | 17 | 18 | -1 |
| phase43-b2-w3-m2 | 5 | 3 | 30 | 30 | 0 |
| phase43-b3-w1-m2-q3 | 1 | 1 | 3 | 3 | 0 |
| phase43-b3-w1-m2-q3 | 3 | 2 | 12 | 11 | 1 |
| phase43-b3-w1-m2-q3 | 5 | 3 | 21 | 19 | 2 |
| phase43-b3-w2-m2-q3 | 1 | 1 | 3 | 4 | -1 |
| phase43-b3-w2-m2-q3 | 3 | 2 | 14 | 14 | 0 |
| phase43-b3-w2-m2-q3 | 5 | 3 | 25 | 24 | 1 |
| phase43-b3-w3-m2-q3 | 1 | 1 | 3 | 5 | -2 |
| phase43-b3-w3-m2-q3 | 3 | 2 | 16 | 17 | -1 |
| phase43-b3-w3-m2-q3 | 5 | 3 | 29 | 29 | 0 |

## Controlled comparison groups

Each reference is the shared W=2 baseline for the applicable profile and fixed
parameters. A signed delta is member minus reference. Where the population changes,
the numeric delta is descriptive and is marked not directly comparable.

### B1 W sensitivity

Reference: `phase43-b1-w2-r2`; varied factor: W.

| Run | Parameters | Metric | Observed value (with denominator/exposure) | Δ vs reference | Interpretation |
|---|---|---|---|---:|---|
| phase43-b1-w1 | {"W":1} | SDR | 0/3 = 0 | {"value":0.0} | UNCHANGED |
| phase43-b1-w1 | {"W":1} | OM | 3/3 = 1 | {"value":0.0} | UNCHANGED |
| phase43-b1-w1 | {"W":1} | FI | N/A (B1 has no diagnosis or isolation capability.) | N/A | NOT_APPLICABLE |
| phase43-b1-w1 | {"W":1} | DL | 0/3 detected; cycle mean=—, transaction mean=—; means cover detected events only | {"mean_cycle_latency":null,"mean_transaction_latency":null} | UNCHANGED |
| phase43-b1-w1 | {"W":1} | IL | N/A (B1 has no isolation capability.) | N/A | NOT_APPLICABLE |
| phase43-b1-w1 | {"W":1} | SP | N/A (B1 has no standby or promotion capability.) | N/A | NOT_APPLICABLE |
| phase43-b1-w1 | {"W":1} | DD | N/A (B1 has no degraded operating mode.) | N/A | NOT_APPLICABLE |
| phase43-b1-w1 | {"W":1} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | UNCHANGED |
| phase43-b1-w1 | {"W":1} | RC | production=6/6 (1); handshake=6/6 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | UNCHANGED |
| phase43-b1-w1 | {"W":1} | MS | service=6/6 (1); quality N/D/I/R=6/0/0/0; correct=6/6 | {"correct_result_availability":0.0,"degraded_quality_ratio":0.0,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.0,"reserved_quality_ratio":0.0} | UNCHANGED |
| phase43-b1-w2-r2 | {"W":2} | SDR | 0/3 = 0 | {"value":0.0} | REFERENCE |
| phase43-b1-w2-r2 | {"W":2} | OM | 3/3 = 1 | {"value":0.0} | REFERENCE |
| phase43-b1-w2-r2 | {"W":2} | FI | N/A (B1 has no diagnosis or isolation capability.) | N/A | NOT_APPLICABLE |
| phase43-b1-w2-r2 | {"W":2} | DL | 0/3 detected; cycle mean=—, transaction mean=—; means cover detected events only | {"mean_cycle_latency":null,"mean_transaction_latency":null} | REFERENCE |
| phase43-b1-w2-r2 | {"W":2} | IL | N/A (B1 has no isolation capability.) | N/A | NOT_APPLICABLE |
| phase43-b1-w2-r2 | {"W":2} | SP | N/A (B1 has no standby or promotion capability.) | N/A | NOT_APPLICABLE |
| phase43-b1-w2-r2 | {"W":2} | DD | N/A (B1 has no degraded operating mode.) | N/A | NOT_APPLICABLE |
| phase43-b1-w2-r2 | {"W":2} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | REFERENCE |
| phase43-b1-w2-r2 | {"W":2} | RC | production=6/6 (1); handshake=6/6 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | REFERENCE |
| phase43-b1-w2-r2 | {"W":2} | MS | service=6/6 (1); quality N/D/I/R=6/0/0/0; correct=6/6 | {"correct_result_availability":0.0,"degraded_quality_ratio":0.0,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.0,"reserved_quality_ratio":0.0} | REFERENCE |
| phase43-b1-w3 | {"W":3} | SDR | 0/3 = 0 | {"value":0.0} | UNCHANGED |
| phase43-b1-w3 | {"W":3} | OM | 3/3 = 1 | {"value":0.0} | UNCHANGED |
| phase43-b1-w3 | {"W":3} | FI | N/A (B1 has no diagnosis or isolation capability.) | N/A | NOT_APPLICABLE |
| phase43-b1-w3 | {"W":3} | DL | 0/3 detected; cycle mean=—, transaction mean=—; means cover detected events only | {"mean_cycle_latency":null,"mean_transaction_latency":null} | UNCHANGED |
| phase43-b1-w3 | {"W":3} | IL | N/A (B1 has no isolation capability.) | N/A | NOT_APPLICABLE |
| phase43-b1-w3 | {"W":3} | SP | N/A (B1 has no standby or promotion capability.) | N/A | NOT_APPLICABLE |
| phase43-b1-w3 | {"W":3} | DD | N/A (B1 has no degraded operating mode.) | N/A | NOT_APPLICABLE |
| phase43-b1-w3 | {"W":3} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | UNCHANGED |
| phase43-b1-w3 | {"W":3} | RC | production=6/6 (1); handshake=6/6 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | UNCHANGED |
| phase43-b1-w3 | {"W":3} | MS | service=6/6 (1); quality N/D/I/R=6/0/0/0; correct=6/6 | {"correct_result_availability":0.0,"degraded_quality_ratio":0.0,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.0,"reserved_quality_ratio":0.0} | UNCHANGED |

### B2 W sensitivity (M=2)

Reference: `phase43-b2-w2-m2`; varied factor: W.

| Run | Parameters | Metric | Observed value (with denominator/exposure) | Δ vs reference | Interpretation |
|---|---|---|---|---:|---|
| phase43-b2-w1-m2 | {"M":2,"W":1} | SDR | 6/6 = 1 | {"value":0.166666667} | OBSERVED_IMPROVEMENT |
| phase43-b2-w1-m2 | {"M":2,"W":1} | OM | 9/9 = 1 | {"value":0.0} | UNCHANGED |
| phase43-b2-w1-m2 | {"M":2,"W":1} | FI | 0 false isolations across 33 eligible transactions | {"false_isolation_count":0} | UNCHANGED |
| phase43-b2-w1-m2 | {"M":2,"W":1} | DL | 6/6 detected; cycle mean=1, transaction mean=1; means cover detected events only | {"mean_cycle_latency":-1.0,"mean_transaction_latency":0.0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b2-w1-m2 | {"M":2,"W":1} | IL | 3/6 isolated; cycle mean=4, transaction mean=2; eligible non-isolated events remain in denominator | {"mean_cycle_latency":-2.0,"mean_transaction_latency":0.0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b2-w1-m2 | {"M":2,"W":1} | SP | N/A (B2 has no standby or promotion capability.) | N/A | NOT_APPLICABLE |
| phase43-b2-w1-m2 | {"M":2,"W":1} | DD | cycles DD/SQ=68/0; transactions DD/SQ=21/0; final=DEGRADED_DUPLEX, right-censored=true | {"combined_mode_cycles":-21,"combined_mode_transactions":0,"degraded_duplex_cycles":-21,"degraded_duplex_transactions":0,"spare_qualifying_cycles":0,"spare_qualifying_transactions":0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b2-w1-m2 | {"M":2,"W":1} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | UNCHANGED |
| phase43-b2-w1-m2 | {"M":2,"W":1} | RC | production=33/33 (1); handshake=33/33 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | UNCHANGED |
| phase43-b2-w1-m2 | {"M":2,"W":1} | MS | service=33/33 (1); quality N/D/I/R=9/24/0/0; correct=33/33 | {"correct_result_availability":0.0,"degraded_quality_ratio":0.0,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.0,"reserved_quality_ratio":0.0} | UNCHANGED |
| phase43-b2-w2-m2 | {"M":2,"W":2} | SDR | 5/6 = 0.833333 | {"value":0.0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | OM | 9/9 = 1 | {"value":0.0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | FI | 0 false isolations across 33 eligible transactions | {"false_isolation_count":0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | DL | 5/6 detected; cycle mean=2, transaction mean=1; means cover detected events only | {"mean_cycle_latency":0.0,"mean_transaction_latency":0.0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | IL | 3/5 isolated; cycle mean=6, transaction mean=2; eligible non-isolated events remain in denominator | {"mean_cycle_latency":0.0,"mean_transaction_latency":0.0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | SP | N/A (B2 has no standby or promotion capability.) | N/A | NOT_APPLICABLE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | DD | cycles DD/SQ=89/0; transactions DD/SQ=21/0; final=DEGRADED_DUPLEX, right-censored=true | {"combined_mode_cycles":0,"combined_mode_transactions":0,"degraded_duplex_cycles":0,"degraded_duplex_transactions":0,"spare_qualifying_cycles":0,"spare_qualifying_transactions":0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | RC | production=33/33 (1); handshake=33/33 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | MS | service=33/33 (1); quality N/D/I/R=9/24/0/0; correct=33/33 | {"correct_result_availability":0.0,"degraded_quality_ratio":0.0,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.0,"reserved_quality_ratio":0.0} | REFERENCE |
| phase43-b2-w3-m2 | {"M":2,"W":3} | SDR | 4/6 = 0.666667 | {"value":-0.166666667} | OBSERVED_REGRESSION |
| phase43-b2-w3-m2 | {"M":2,"W":3} | OM | 9/9 = 1 | {"value":0.0} | UNCHANGED |
| phase43-b2-w3-m2 | {"M":2,"W":3} | FI | 0 false isolations across 33 eligible transactions | {"false_isolation_count":0} | UNCHANGED |
| phase43-b2-w3-m2 | {"M":2,"W":3} | DL | 4/6 detected; cycle mean=3, transaction mean=1; means cover detected events only | {"mean_cycle_latency":1.0,"mean_transaction_latency":0.0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b2-w3-m2 | {"M":2,"W":3} | IL | 3/4 isolated; cycle mean=8, transaction mean=2; eligible non-isolated events remain in denominator | {"mean_cycle_latency":2.0,"mean_transaction_latency":0.0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b2-w3-m2 | {"M":2,"W":3} | SP | N/A (B2 has no standby or promotion capability.) | N/A | NOT_APPLICABLE |
| phase43-b2-w3-m2 | {"M":2,"W":3} | DD | cycles DD/SQ=110/0; transactions DD/SQ=21/0; final=DEGRADED_DUPLEX, right-censored=true | {"combined_mode_cycles":21,"combined_mode_transactions":0,"degraded_duplex_cycles":21,"degraded_duplex_transactions":0,"spare_qualifying_cycles":0,"spare_qualifying_transactions":0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b2-w3-m2 | {"M":2,"W":3} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | UNCHANGED |
| phase43-b2-w3-m2 | {"M":2,"W":3} | RC | production=33/33 (1); handshake=33/33 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | UNCHANGED |
| phase43-b2-w3-m2 | {"M":2,"W":3} | MS | service=33/33 (1); quality N/D/I/R=9/24/0/0; correct=33/33 | {"correct_result_availability":0.0,"degraded_quality_ratio":0.0,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.0,"reserved_quality_ratio":0.0} | UNCHANGED |

### B2 M sensitivity (W=2)

Reference: `phase43-b2-w2-m2`; varied factor: M.

| Run | Parameters | Metric | Observed value (with denominator/exposure) | Δ vs reference | Interpretation |
|---|---|---|---|---:|---|
| phase43-b2-w2-m1-r2 | {"M":1,"W":2} | SDR | 5/6 = 0.833333 | {"value":0.0} | UNCHANGED |
| phase43-b2-w2-m1-r2 | {"M":1,"W":2} | OM | 6/6 = 1 | {"value":0.0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b2-w2-m1-r2 | {"M":1,"W":2} | FI | 0 false isolations across 33 eligible transactions | {"false_isolation_count":0} | UNCHANGED |
| phase43-b2-w2-m1-r2 | {"M":1,"W":2} | DL | 5/6 detected; cycle mean=2, transaction mean=1; means cover detected events only | {"mean_cycle_latency":0.0,"mean_transaction_latency":0.0} | UNCHANGED |
| phase43-b2-w2-m1-r2 | {"M":1,"W":2} | IL | 5/5 isolated; cycle mean=2, transaction mean=1; eligible non-isolated events remain in denominator | {"mean_cycle_latency":-4.0,"mean_transaction_latency":-1.0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b2-w2-m1-r2 | {"M":1,"W":2} | SP | N/A (B2 has no standby or promotion capability.) | N/A | NOT_APPLICABLE |
| phase43-b2-w2-m1-r2 | {"M":1,"W":2} | DD | cycles DD/SQ=113/0; transactions DD/SQ=26/0; final=DEGRADED_DUPLEX, right-censored=true | {"combined_mode_cycles":24,"combined_mode_transactions":5,"degraded_duplex_cycles":24,"degraded_duplex_transactions":5,"spare_qualifying_cycles":0,"spare_qualifying_transactions":0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b2-w2-m1-r2 | {"M":1,"W":2} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | UNCHANGED |
| phase43-b2-w2-m1-r2 | {"M":1,"W":2} | RC | production=33/33 (1); handshake=33/33 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | UNCHANGED |
| phase43-b2-w2-m1-r2 | {"M":1,"W":2} | MS | service=33/33 (1); quality N/D/I/R=2/31/0/0; correct=33/33 | {"correct_result_availability":0.0,"degraded_quality_ratio":0.212121212,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":-0.212121212,"reserved_quality_ratio":0.0} | UNCHANGED |
| phase43-b2-w2-m2 | {"M":2,"W":2} | SDR | 5/6 = 0.833333 | {"value":0.0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | OM | 9/9 = 1 | {"value":0.0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | FI | 0 false isolations across 33 eligible transactions | {"false_isolation_count":0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | DL | 5/6 detected; cycle mean=2, transaction mean=1; means cover detected events only | {"mean_cycle_latency":0.0,"mean_transaction_latency":0.0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | IL | 3/5 isolated; cycle mean=6, transaction mean=2; eligible non-isolated events remain in denominator | {"mean_cycle_latency":0.0,"mean_transaction_latency":0.0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | SP | N/A (B2 has no standby or promotion capability.) | N/A | NOT_APPLICABLE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | DD | cycles DD/SQ=89/0; transactions DD/SQ=21/0; final=DEGRADED_DUPLEX, right-censored=true | {"combined_mode_cycles":0,"combined_mode_transactions":0,"degraded_duplex_cycles":0,"degraded_duplex_transactions":0,"spare_qualifying_cycles":0,"spare_qualifying_transactions":0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | RC | production=33/33 (1); handshake=33/33 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | REFERENCE |
| phase43-b2-w2-m2 | {"M":2,"W":2} | MS | service=33/33 (1); quality N/D/I/R=9/24/0/0; correct=33/33 | {"correct_result_availability":0.0,"degraded_quality_ratio":0.0,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.0,"reserved_quality_ratio":0.0} | REFERENCE |
| phase43-b2-w2-m3 | {"M":3,"W":2} | SDR | 5/6 = 0.833333 | {"value":0.0} | UNCHANGED |
| phase43-b2-w2-m3 | {"M":3,"W":2} | OM | 12/12 = 1 | {"value":0.0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b2-w2-m3 | {"M":3,"W":2} | FI | 0 false isolations across 33 eligible transactions | {"false_isolation_count":0} | UNCHANGED |
| phase43-b2-w2-m3 | {"M":3,"W":2} | DL | 5/6 detected; cycle mean=2, transaction mean=1; means cover detected events only | {"mean_cycle_latency":0.0,"mean_transaction_latency":0.0} | UNCHANGED |
| phase43-b2-w2-m3 | {"M":3,"W":2} | IL | 3/5 isolated; cycle mean=10, transaction mean=3; eligible non-isolated events remain in denominator | {"mean_cycle_latency":4.0,"mean_transaction_latency":1.0} | OBSERVED_REGRESSION |
| phase43-b2-w2-m3 | {"M":3,"W":2} | SP | N/A (B2 has no standby or promotion capability.) | N/A | NOT_APPLICABLE |
| phase43-b2-w2-m3 | {"M":3,"W":2} | DD | cycles DD/SQ=77/0; transactions DD/SQ=18/0; final=DEGRADED_DUPLEX, right-censored=true | {"combined_mode_cycles":-12,"combined_mode_transactions":-3,"degraded_duplex_cycles":-12,"degraded_duplex_transactions":-3,"spare_qualifying_cycles":0,"spare_qualifying_transactions":0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b2-w2-m3 | {"M":3,"W":2} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | UNCHANGED |
| phase43-b2-w2-m3 | {"M":3,"W":2} | RC | production=33/33 (1); handshake=33/33 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | UNCHANGED |
| phase43-b2-w2-m3 | {"M":3,"W":2} | MS | service=33/33 (1); quality N/D/I/R=12/21/0/0; correct=33/33 | {"correct_result_availability":0.0,"degraded_quality_ratio":-0.090909091,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.090909091,"reserved_quality_ratio":0.0} | UNCHANGED |
| phase43-b2-w2-m4 | {"M":4,"W":2} | SDR | 5/6 = 0.833333 | {"value":0.0} | UNCHANGED |
| phase43-b2-w2-m4 | {"M":4,"W":2} | OM | 15/15 = 1 | {"value":0.0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b2-w2-m4 | {"M":4,"W":2} | FI | 0 false isolations across 33 eligible transactions | {"false_isolation_count":0} | UNCHANGED |
| phase43-b2-w2-m4 | {"M":4,"W":2} | DL | 5/6 detected; cycle mean=2, transaction mean=1; means cover detected events only | {"mean_cycle_latency":0.0,"mean_transaction_latency":0.0} | UNCHANGED |
| phase43-b2-w2-m4 | {"M":4,"W":2} | IL | 3/5 isolated; cycle mean=14, transaction mean=4; eligible non-isolated events remain in denominator | {"mean_cycle_latency":8.0,"mean_transaction_latency":2.0} | OBSERVED_REGRESSION |
| phase43-b2-w2-m4 | {"M":4,"W":2} | SP | N/A (B2 has no standby or promotion capability.) | N/A | NOT_APPLICABLE |
| phase43-b2-w2-m4 | {"M":4,"W":2} | DD | cycles DD/SQ=65/0; transactions DD/SQ=15/0; final=DEGRADED_DUPLEX, right-censored=true | {"combined_mode_cycles":-24,"combined_mode_transactions":-6,"degraded_duplex_cycles":-24,"degraded_duplex_transactions":-6,"spare_qualifying_cycles":0,"spare_qualifying_transactions":0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b2-w2-m4 | {"M":4,"W":2} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | UNCHANGED |
| phase43-b2-w2-m4 | {"M":4,"W":2} | RC | production=33/33 (1); handshake=33/33 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | UNCHANGED |
| phase43-b2-w2-m4 | {"M":4,"W":2} | MS | service=33/33 (1); quality N/D/I/R=15/18/0/0; correct=33/33 | {"correct_result_availability":0.0,"degraded_quality_ratio":-0.181818182,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.181818182,"reserved_quality_ratio":0.0} | UNCHANGED |

### B3 W sensitivity (M=2, Q=3)

Reference: `phase43-b3-w2-m2-q3`; varied factor: W.

| Run | Parameters | Metric | Observed value (with denominator/exposure) | Δ vs reference | Interpretation |
|---|---|---|---|---:|---|
| phase43-b3-w1-m2-q3 | {"M":2,"Q":3,"W":1} | SDR | 3/3 = 1 | {"value":0.333333333} | OBSERVED_IMPROVEMENT |
| phase43-b3-w1-m2-q3 | {"M":2,"Q":3,"W":1} | OM | 3/3 = 1 | {"value":0.0} | UNCHANGED |
| phase43-b3-w1-m2-q3 | {"M":2,"Q":3,"W":1} | FI | 0 false isolations across 6 eligible transactions | {"false_isolation_count":0} | UNCHANGED |
| phase43-b3-w1-m2-q3 | {"M":2,"Q":3,"W":1} | DL | 3/3 detected; cycle mean=1, transaction mean=1; means cover detected events only | {"mean_cycle_latency":-1.0,"mean_transaction_latency":0.0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w1-m2-q3 | {"M":2,"Q":3,"W":1} | IL | 0/3 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | {"mean_cycle_latency":null,"mean_transaction_latency":null} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w1-m2-q3 | {"M":2,"Q":3,"W":1} | SP | 2/5 promoted; attempts=40, successful closes=11; per-opportunity latencies are reported separately | {"opportunity_count":0,"promotion_count":0,"qualification_attempt_count":0,"successful_qualifying_transaction_count":0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w1-m2-q3 | {"M":2,"Q":3,"W":1} | DD | cycles DD/SQ=15/114; transactions DD/SQ=5/35; final=TRIPLEX_NOMINAL, right-censored=false | {"combined_mode_cycles":-40,"combined_mode_transactions":0,"degraded_duplex_cycles":-5,"degraded_duplex_transactions":0,"spare_qualifying_cycles":-35,"spare_qualifying_transactions":0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w1-m2-q3 | {"M":2,"Q":3,"W":1} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | UNCHANGED |
| phase43-b3-w1-m2-q3 | {"M":2,"Q":3,"W":1} | RC | production=62/62 (1); handshake=62/62 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | UNCHANGED |
| phase43-b3-w1-m2-q3 | {"M":2,"Q":3,"W":1} | MS | service=62/62 (1); quality N/D/I/R=17/45/0/0; correct=62/62 | {"correct_result_availability":0.0,"degraded_quality_ratio":0.0,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.0,"reserved_quality_ratio":0.0} | UNCHANGED |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | SDR | 2/3 = 0.666667 | {"value":0.0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | OM | 3/3 = 1 | {"value":0.0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | FI | 0 false isolations across 6 eligible transactions | {"false_isolation_count":0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | DL | 2/3 detected; cycle mean=2, transaction mean=1; means cover detected events only | {"mean_cycle_latency":0.0,"mean_transaction_latency":0.0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | IL | 0/2 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | {"mean_cycle_latency":null,"mean_transaction_latency":null} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | SP | 2/5 promoted; attempts=40, successful closes=11; per-opportunity latencies are reported separately | {"opportunity_count":0,"promotion_count":0,"qualification_attempt_count":0,"successful_qualifying_transaction_count":0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | DD | cycles DD/SQ=20/149; transactions DD/SQ=5/35; final=TRIPLEX_NOMINAL, right-censored=false | {"combined_mode_cycles":0,"combined_mode_transactions":0,"degraded_duplex_cycles":0,"degraded_duplex_transactions":0,"spare_qualifying_cycles":0,"spare_qualifying_transactions":0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | RC | production=62/62 (1); handshake=62/62 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | MS | service=62/62 (1); quality N/D/I/R=17/45/0/0; correct=62/62 | {"correct_result_availability":0.0,"degraded_quality_ratio":0.0,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.0,"reserved_quality_ratio":0.0} | REFERENCE |
| phase43-b3-w3-m2-q3 | {"M":2,"Q":3,"W":3} | SDR | 1/3 = 0.333333 | {"value":-0.333333333} | OBSERVED_REGRESSION |
| phase43-b3-w3-m2-q3 | {"M":2,"Q":3,"W":3} | OM | 3/3 = 1 | {"value":0.0} | UNCHANGED |
| phase43-b3-w3-m2-q3 | {"M":2,"Q":3,"W":3} | FI | 0 false isolations across 6 eligible transactions | {"false_isolation_count":0} | UNCHANGED |
| phase43-b3-w3-m2-q3 | {"M":2,"Q":3,"W":3} | DL | 1/3 detected; cycle mean=3, transaction mean=1; means cover detected events only | {"mean_cycle_latency":1.0,"mean_transaction_latency":0.0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w3-m2-q3 | {"M":2,"Q":3,"W":3} | IL | 0/1 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | {"mean_cycle_latency":null,"mean_transaction_latency":null} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w3-m2-q3 | {"M":2,"Q":3,"W":3} | SP | 2/5 promoted; attempts=40, successful closes=11; per-opportunity latencies are reported separately | {"opportunity_count":0,"promotion_count":0,"qualification_attempt_count":0,"successful_qualifying_transaction_count":0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w3-m2-q3 | {"M":2,"Q":3,"W":3} | DD | cycles DD/SQ=25/184; transactions DD/SQ=5/35; final=TRIPLEX_NOMINAL, right-censored=false | {"combined_mode_cycles":40,"combined_mode_transactions":0,"degraded_duplex_cycles":5,"degraded_duplex_transactions":0,"spare_qualifying_cycles":35,"spare_qualifying_transactions":0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w3-m2-q3 | {"M":2,"Q":3,"W":3} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | UNCHANGED |
| phase43-b3-w3-m2-q3 | {"M":2,"Q":3,"W":3} | RC | production=62/62 (1); handshake=62/62 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | UNCHANGED |
| phase43-b3-w3-m2-q3 | {"M":2,"Q":3,"W":3} | MS | service=62/62 (1); quality N/D/I/R=17/45/0/0; correct=62/62 | {"correct_result_availability":0.0,"degraded_quality_ratio":0.0,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.0,"reserved_quality_ratio":0.0} | UNCHANGED |

### B3 M sensitivity (W=2, Q=3)

Reference: `phase43-b3-w2-m2-q3`; varied factor: M.

| Run | Parameters | Metric | Observed value (with denominator/exposure) | Δ vs reference | Interpretation |
|---|---|---|---|---:|---|
| phase43-b3-w2-m1-q3 | {"M":1,"Q":3,"W":2} | SDR | 2/3 = 0.666667 | {"value":0.0} | UNCHANGED |
| phase43-b3-w2-m1-q3 | {"M":1,"Q":3,"W":2} | OM | 3/3 = 1 | {"value":0.0} | UNCHANGED |
| phase43-b3-w2-m1-q3 | {"M":1,"Q":3,"W":2} | FI | 0 false isolations across 6 eligible transactions | {"false_isolation_count":0} | UNCHANGED |
| phase43-b3-w2-m1-q3 | {"M":1,"Q":3,"W":2} | DL | 2/3 detected; cycle mean=2, transaction mean=1; means cover detected events only | {"mean_cycle_latency":0.0,"mean_transaction_latency":0.0} | UNCHANGED |
| phase43-b3-w2-m1-q3 | {"M":1,"Q":3,"W":2} | IL | 2/2 isolated; cycle mean=2, transaction mean=1; eligible non-isolated events remain in denominator | {"mean_cycle_latency":null,"mean_transaction_latency":null} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m1-q3 | {"M":1,"Q":3,"W":2} | SP | 2/7 promoted; attempts=47, successful closes=13; per-opportunity latencies are reported separately | {"opportunity_count":2,"promotion_count":0,"qualification_attempt_count":7,"successful_qualifying_transaction_count":2} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m1-q3 | {"M":1,"Q":3,"W":2} | DD | cycles DD/SQ=28/173; transactions DD/SQ=7/40; final=TRIPLEX_NOMINAL, right-censored=false | {"combined_mode_cycles":32,"combined_mode_transactions":7,"degraded_duplex_cycles":8,"degraded_duplex_transactions":2,"spare_qualifying_cycles":24,"spare_qualifying_transactions":5} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m1-q3 | {"M":1,"Q":3,"W":2} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | UNCHANGED |
| phase43-b3-w2-m1-q3 | {"M":1,"Q":3,"W":2} | RC | production=62/62 (1); handshake=62/62 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | UNCHANGED |
| phase43-b3-w2-m1-q3 | {"M":1,"Q":3,"W":2} | MS | service=62/62 (1); quality N/D/I/R=8/54/0/0; correct=62/62 | {"correct_result_availability":0.0,"degraded_quality_ratio":0.14516129,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":-0.14516129,"reserved_quality_ratio":0.0} | UNCHANGED |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | SDR | 2/3 = 0.666667 | {"value":0.0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | OM | 3/3 = 1 | {"value":0.0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | FI | 0 false isolations across 6 eligible transactions | {"false_isolation_count":0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | DL | 2/3 detected; cycle mean=2, transaction mean=1; means cover detected events only | {"mean_cycle_latency":0.0,"mean_transaction_latency":0.0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | IL | 0/2 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | {"mean_cycle_latency":null,"mean_transaction_latency":null} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | SP | 2/5 promoted; attempts=40, successful closes=11; per-opportunity latencies are reported separately | {"opportunity_count":0,"promotion_count":0,"qualification_attempt_count":0,"successful_qualifying_transaction_count":0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | DD | cycles DD/SQ=20/149; transactions DD/SQ=5/35; final=TRIPLEX_NOMINAL, right-censored=false | {"combined_mode_cycles":0,"combined_mode_transactions":0,"degraded_duplex_cycles":0,"degraded_duplex_transactions":0,"spare_qualifying_cycles":0,"spare_qualifying_transactions":0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | RC | production=62/62 (1); handshake=62/62 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | MS | service=62/62 (1); quality N/D/I/R=17/45/0/0; correct=62/62 | {"correct_result_availability":0.0,"degraded_quality_ratio":0.0,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.0,"reserved_quality_ratio":0.0} | REFERENCE |
| phase43-b3-w2-m3-q3 | {"M":3,"Q":3,"W":2} | SDR | 2/3 = 0.666667 | {"value":0.0} | UNCHANGED |
| phase43-b3-w2-m3-q3 | {"M":3,"Q":3,"W":2} | OM | 3/3 = 1 | {"value":0.0} | UNCHANGED |
| phase43-b3-w2-m3-q3 | {"M":3,"Q":3,"W":2} | FI | 0 false isolations across 6 eligible transactions | {"false_isolation_count":0} | UNCHANGED |
| phase43-b3-w2-m3-q3 | {"M":3,"Q":3,"W":2} | DL | 2/3 detected; cycle mean=2, transaction mean=1; means cover detected events only | {"mean_cycle_latency":0.0,"mean_transaction_latency":0.0} | UNCHANGED |
| phase43-b3-w2-m3-q3 | {"M":3,"Q":3,"W":2} | IL | 0/2 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | {"mean_cycle_latency":null,"mean_transaction_latency":null} | UNCHANGED |
| phase43-b3-w2-m3-q3 | {"M":3,"Q":3,"W":2} | SP | 2/5 promoted; attempts=35, successful closes=11; per-opportunity latencies are reported separately | {"opportunity_count":0,"promotion_count":0,"qualification_attempt_count":-5,"successful_qualifying_transaction_count":0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m3-q3 | {"M":3,"Q":3,"W":2} | DD | cycles DD/SQ=20/129; transactions DD/SQ=5/30; final=TRIPLEX_NOMINAL, right-censored=false | {"combined_mode_cycles":-20,"combined_mode_transactions":-5,"degraded_duplex_cycles":0,"degraded_duplex_transactions":0,"spare_qualifying_cycles":-20,"spare_qualifying_transactions":-5} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m3-q3 | {"M":3,"Q":3,"W":2} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | UNCHANGED |
| phase43-b3-w2-m3-q3 | {"M":3,"Q":3,"W":2} | RC | production=62/62 (1); handshake=62/62 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | UNCHANGED |
| phase43-b3-w2-m3-q3 | {"M":3,"Q":3,"W":2} | MS | service=62/62 (1); quality N/D/I/R=22/40/0/0; correct=62/62 | {"correct_result_availability":0.0,"degraded_quality_ratio":-0.080645161,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.080645161,"reserved_quality_ratio":0.0} | UNCHANGED |
| phase43-b3-w2-m4-q3 | {"M":4,"Q":3,"W":2} | SDR | 2/3 = 0.666667 | {"value":0.0} | UNCHANGED |
| phase43-b3-w2-m4-q3 | {"M":4,"Q":3,"W":2} | OM | 3/3 = 1 | {"value":0.0} | UNCHANGED |
| phase43-b3-w2-m4-q3 | {"M":4,"Q":3,"W":2} | FI | 0 false isolations across 6 eligible transactions | {"false_isolation_count":0} | UNCHANGED |
| phase43-b3-w2-m4-q3 | {"M":4,"Q":3,"W":2} | DL | 2/3 detected; cycle mean=2, transaction mean=1; means cover detected events only | {"mean_cycle_latency":0.0,"mean_transaction_latency":0.0} | UNCHANGED |
| phase43-b3-w2-m4-q3 | {"M":4,"Q":3,"W":2} | IL | 0/2 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | {"mean_cycle_latency":null,"mean_transaction_latency":null} | UNCHANGED |
| phase43-b3-w2-m4-q3 | {"M":4,"Q":3,"W":2} | SP | 2/5 promoted; attempts=30, successful closes=11; per-opportunity latencies are reported separately | {"opportunity_count":0,"promotion_count":0,"qualification_attempt_count":-10,"successful_qualifying_transaction_count":0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m4-q3 | {"M":4,"Q":3,"W":2} | DD | cycles DD/SQ=20/109; transactions DD/SQ=5/25; final=TRIPLEX_NOMINAL, right-censored=false | {"combined_mode_cycles":-40,"combined_mode_transactions":-10,"degraded_duplex_cycles":0,"degraded_duplex_transactions":0,"spare_qualifying_cycles":-40,"spare_qualifying_transactions":-10} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m4-q3 | {"M":4,"Q":3,"W":2} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | UNCHANGED |
| phase43-b3-w2-m4-q3 | {"M":4,"Q":3,"W":2} | RC | production=62/62 (1); handshake=62/62 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | UNCHANGED |
| phase43-b3-w2-m4-q3 | {"M":4,"Q":3,"W":2} | MS | service=62/62 (1); quality N/D/I/R=27/35/0/0; correct=62/62 | {"correct_result_availability":0.0,"degraded_quality_ratio":-0.161290323,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.161290323,"reserved_quality_ratio":0.0} | UNCHANGED |

### B3 Q sensitivity (W=2, M=2)

Reference: `phase43-b3-w2-m2-q3`; varied factor: Q.

| Run | Parameters | Metric | Observed value (with denominator/exposure) | Δ vs reference | Interpretation |
|---|---|---|---|---:|---|
| phase43-b3-w2-m2-q1 | {"M":2,"Q":1,"W":2} | SDR | 2/3 = 0.666667 | {"value":0.0} | UNCHANGED |
| phase43-b3-w2-m2-q1 | {"M":2,"Q":1,"W":2} | OM | 3/3 = 1 | {"value":0.0} | UNCHANGED |
| phase43-b3-w2-m2-q1 | {"M":2,"Q":1,"W":2} | FI | 0 false isolations across 6 eligible transactions | {"false_isolation_count":0} | UNCHANGED |
| phase43-b3-w2-m2-q1 | {"M":2,"Q":1,"W":2} | DL | 2/3 detected; cycle mean=2, transaction mean=1; means cover detected events only | {"mean_cycle_latency":0.0,"mean_transaction_latency":0.0} | UNCHANGED |
| phase43-b3-w2-m2-q1 | {"M":2,"Q":1,"W":2} | IL | 0/2 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | {"mean_cycle_latency":null,"mean_transaction_latency":null} | UNCHANGED |
| phase43-b3-w2-m2-q1 | {"M":2,"Q":1,"W":2} | SP | 1/1 promoted; attempts=5, successful closes=1; per-opportunity latencies are reported separately | {"opportunity_count":-4,"promotion_count":-1,"qualification_attempt_count":-35,"successful_qualifying_transaction_count":-10} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m2-q1 | {"M":2,"Q":1,"W":2} | DD | cycles DD/SQ=4/16; transactions DD/SQ=1/4; final=TRIPLEX_NOMINAL, right-censored=false | {"combined_mode_cycles":-149,"combined_mode_transactions":-35,"degraded_duplex_cycles":-16,"degraded_duplex_transactions":-4,"spare_qualifying_cycles":-133,"spare_qualifying_transactions":-31} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m2-q1 | {"M":2,"Q":1,"W":2} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m2-q1 | {"M":2,"Q":1,"W":2} | RC | production=18/18 (1); handshake=18/18 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m2-q1 | {"M":2,"Q":1,"W":2} | MS | service=18/18 (1); quality N/D/I/R=12/6/0/0; correct=18/18 | {"correct_result_availability":0.0,"degraded_quality_ratio":-0.392473118,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.392473118,"reserved_quality_ratio":0.0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | SDR | 2/3 = 0.666667 | {"value":0.0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | OM | 3/3 = 1 | {"value":0.0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | FI | 0 false isolations across 6 eligible transactions | {"false_isolation_count":0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | DL | 2/3 detected; cycle mean=2, transaction mean=1; means cover detected events only | {"mean_cycle_latency":0.0,"mean_transaction_latency":0.0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | IL | 0/2 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | {"mean_cycle_latency":null,"mean_transaction_latency":null} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | SP | 2/5 promoted; attempts=40, successful closes=11; per-opportunity latencies are reported separately | {"opportunity_count":0,"promotion_count":0,"qualification_attempt_count":0,"successful_qualifying_transaction_count":0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | DD | cycles DD/SQ=20/149; transactions DD/SQ=5/35; final=TRIPLEX_NOMINAL, right-censored=false | {"combined_mode_cycles":0,"combined_mode_transactions":0,"degraded_duplex_cycles":0,"degraded_duplex_transactions":0,"spare_qualifying_cycles":0,"spare_qualifying_transactions":0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | RC | production=62/62 (1); handshake=62/62 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | REFERENCE |
| phase43-b3-w2-m2-q3 | {"M":2,"Q":3,"W":2} | MS | service=62/62 (1); quality N/D/I/R=17/45/0/0; correct=62/62 | {"correct_result_availability":0.0,"degraded_quality_ratio":0.0,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":0.0,"reserved_quality_ratio":0.0} | REFERENCE |
| phase43-b3-w2-m2-q5 | {"M":2,"Q":5,"W":2} | SDR | 2/3 = 0.666667 | {"value":0.0} | UNCHANGED |
| phase43-b3-w2-m2-q5 | {"M":2,"Q":5,"W":2} | OM | 3/3 = 1 | {"value":0.0} | UNCHANGED |
| phase43-b3-w2-m2-q5 | {"M":2,"Q":5,"W":2} | FI | 0 false isolations across 6 eligible transactions | {"false_isolation_count":0} | UNCHANGED |
| phase43-b3-w2-m2-q5 | {"M":2,"Q":5,"W":2} | DL | 2/3 detected; cycle mean=2, transaction mean=1; means cover detected events only | {"mean_cycle_latency":0.0,"mean_transaction_latency":0.0} | UNCHANGED |
| phase43-b3-w2-m2-q5 | {"M":2,"Q":5,"W":2} | IL | 0/2 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | {"mean_cycle_latency":null,"mean_transaction_latency":null} | UNCHANGED |
| phase43-b3-w2-m2-q5 | {"M":2,"Q":5,"W":2} | SP | 2/5 promoted; attempts=46, successful closes=17; per-opportunity latencies are reported separately | {"opportunity_count":0,"promotion_count":0,"qualification_attempt_count":6,"successful_qualifying_transaction_count":6} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m2-q5 | {"M":2,"Q":5,"W":2} | DD | cycles DD/SQ=20/173; transactions DD/SQ=5/41; final=TRIPLEX_NOMINAL, right-censored=false | {"combined_mode_cycles":24,"combined_mode_transactions":6,"degraded_duplex_cycles":0,"degraded_duplex_transactions":0,"spare_qualifying_cycles":24,"spare_qualifying_transactions":6} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m2-q5 | {"M":2,"Q":5,"W":2} | UV | 0 unsafe; sequence=0, data=0 | {"data_mismatch_count":0,"sequence_mismatch_count":0,"unsafe_valid_output_count":0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m2-q5 | {"M":2,"Q":5,"W":2} | RC | production=64/64 (1); handshake=64/64 (1) | {"handshake_consumption_ratio":0.0,"production_ratio":0.0} | NOT_DIRECTLY_COMPARABLE |
| phase43-b3-w2-m2-q5 | {"M":2,"Q":5,"W":2} | MS | service=64/64 (1); quality N/D/I/R=13/51/0/0; correct=64/64 | {"correct_result_availability":0.0,"degraded_quality_ratio":0.071068548,"invalid_quality_ratio":0.0,"model_service_ratio":0.0,"nominal_quality_ratio":-0.071068548,"reserved_quality_ratio":0.0} | NOT_DIRECTLY_COMPARABLE |

### Controlled-group reading notes

- **B1 W:** detection remains the B1 expected no-diagnosis behavior; output masking
  is reported against the same three fault-affected transactions. B1 isolation, FI,
  promotion, and degraded-mode metrics remain N/A. SDR is 0/3 at W=1,2,3 and OM is
  3/3 throughout. The recorded delayed-validity offsets move from [0,1,2] cycles at
  W1, to [-1,0,1] at W2, to [-2,-1,0] at W3; none produces B1 diagnosis.
- **B2 W:** the eligible event sets and masking opportunities are shown per run;
  in particular, IL's denominator changes with W and includes eligible events that
  were not isolated. With M=2, detection is 6/6, 5/6, 4/6 at W=1,2,3. IL is 3/6,
  3/5, 3/4 isolated respectively; its mean cycle latency is 4, 6, 8, while accepted-
  transaction latency remains 2. OM is 9/9 and FI is zero across 33 transactions.
  The 5/6 SDR is traced to phase43-b2-w2-m2: FE000002(tx3/A) and FE000003(tx5/A)
  are detected, while FE000001(tx1/A) is undetected. This is a separate B2 metric.
- **B2 M:** masking denominators grow with the persistent-fault schedule as M changes.
  An unchanged masking rate does not mean unchanged exposure; the CSV records the exact
  transaction IDs: 6/6, 9/9, 12/12, 15/15 for M=1..4. Detection stays 5/6 and FI
  stays zero over 33 transactions. IL changes from 5/5 isolated (M1) to 3/5 (M2–M4);
  the M2–M4 corruption isolation means rise from 6 to 10 to 14 cycles and from 2 to
  3 to 4 accepted transactions. B2 remains right-censored in DEGRADED_DUPLEX.
- **B3 W:** the IL eligible population changes with W; W-delay isolation cases are
  separated from M/D-suppression episodes. At M2/Q3, SDR is 3/3, 2/3, 1/3 for W1–W3
  and IL denominators are 3, 2, 1 with no observed isolation. Detection cycle means
  are 1, 2, 3; accepted-transaction latency remains 1. OM remains 3/3. The same five
  promotion pairs recur and 2/5 promote; corresponding primary-Q/partial cycle latencies
  change with W while accepted-transaction latencies remain 7/9.
- **B3 M:** M changes isolation opportunities and when the active target is removed;
  W-induced events and Q qualification are retained as separate mechanisms. At W2/Q3,
  SDR remains 2/3. IL isolates the two W-delay events at M1 (2/2) but none at M2–M4
  (0/2); the M/D-suppression episodes are excluded from single-fault IL. Promotion
  opportunity counts are 7,5,5,5 for M1–M4, with 2 promotions each; attempt totals
  are 47,40,35,30. These include reset-censored overlay windows and are not a common
  per-opportunity promotion rate.
- **B3 Q:** Q1 observes only 18 transactions, versus 62 for Q3 and 64 for Q5. Q1 has
  only its primary-Q opportunity and no partial-streak-restart scenario. Its absent
  restart case is structurally N/A, not a zero or failure. Primary-Q promotes at the
  first/third/fifth successful qualifying close for Q1/Q3/Q5 (transactions 13/45/47);
  cycle/accepted-transaction latencies are 20/5, 28/7, 36/9. Q3/Q5 partial restart
  is a separate opportunity, promoting at tx59/63 after failures at tx56/58.

## Full metric readout

The population field lists exact event identities or transaction indices where the
manifest defines them. ALL_ACCEPTED expands to the actual accepted indices. Detection
and isolation latency summaries are over detected/isolated events only; their eligible
event denominators remain separately visible.

| Run | Metric | Status | Observed value | Eligible population / denominator |
|---|---|---|---|---|
| phase43-b1-w1 | SDR | CALCULATED | 0/3 = 0 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b1-w1 | OM | CALCULATED | 3/3 = 1 | [1,3,5] |
| phase43-b1-w1 | FI | NOT_APPLICABLE | N/A (B1 has no diagnosis or isolation capability.) | [] |
| phase43-b1-w1 | DL | CALCULATED | 0/3 detected; cycle mean=—, transaction mean=—; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b1-w1 | IL | NOT_APPLICABLE | N/A (B1 has no isolation capability.) | [] |
| phase43-b1-w1 | SP | NOT_APPLICABLE | N/A (B1 has no standby or promotion capability.) | [] |
| phase43-b1-w1 | DD | NOT_APPLICABLE | N/A (B1 has no degraded operating mode.) | accepted=6; reset_aborted=[] |
| phase43-b1-w1 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=6; effective=6; reset_aborted=[] |
| phase43-b1-w1 | RC | CALCULATED | production=6/6 (1); handshake=6/6 (1) | ALL_ACCEPTED=6; effective=6; reset_aborted=[] |
| phase43-b1-w1 | MS | CALCULATED | service=6/6 (1); quality N/D/I/R=6/0/0/0; correct=6/6 | ALL_ACCEPTED=6; effective=6; reset_aborted=[] |
| phase43-b1-w2-r2 | SDR | CALCULATED | 0/3 = 0 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b1-w2-r2 | OM | CALCULATED | 3/3 = 1 | [1,3,5] |
| phase43-b1-w2-r2 | FI | NOT_APPLICABLE | N/A (B1 has no diagnosis or isolation capability.) | [] |
| phase43-b1-w2-r2 | DL | CALCULATED | 0/3 detected; cycle mean=—, transaction mean=—; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b1-w2-r2 | IL | NOT_APPLICABLE | N/A (B1 has no isolation capability.) | [] |
| phase43-b1-w2-r2 | SP | NOT_APPLICABLE | N/A (B1 has no standby or promotion capability.) | [] |
| phase43-b1-w2-r2 | DD | NOT_APPLICABLE | N/A (B1 has no degraded operating mode.) | accepted=6; reset_aborted=[] |
| phase43-b1-w2-r2 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=6; effective=6; reset_aborted=[] |
| phase43-b1-w2-r2 | RC | CALCULATED | production=6/6 (1); handshake=6/6 (1) | ALL_ACCEPTED=6; effective=6; reset_aborted=[] |
| phase43-b1-w2-r2 | MS | CALCULATED | service=6/6 (1); quality N/D/I/R=6/0/0/0; correct=6/6 | ALL_ACCEPTED=6; effective=6; reset_aborted=[] |
| phase43-b1-w3 | SDR | CALCULATED | 0/3 = 0 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b1-w3 | OM | CALCULATED | 3/3 = 1 | [1,3,5] |
| phase43-b1-w3 | FI | NOT_APPLICABLE | N/A (B1 has no diagnosis or isolation capability.) | [] |
| phase43-b1-w3 | DL | CALCULATED | 0/3 detected; cycle mean=—, transaction mean=—; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b1-w3 | IL | NOT_APPLICABLE | N/A (B1 has no isolation capability.) | [] |
| phase43-b1-w3 | SP | NOT_APPLICABLE | N/A (B1 has no standby or promotion capability.) | [] |
| phase43-b1-w3 | DD | NOT_APPLICABLE | N/A (B1 has no degraded operating mode.) | accepted=6; reset_aborted=[] |
| phase43-b1-w3 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=6; effective=6; reset_aborted=[] |
| phase43-b1-w3 | RC | CALCULATED | production=6/6 (1); handshake=6/6 (1) | ALL_ACCEPTED=6; effective=6; reset_aborted=[] |
| phase43-b1-w3 | MS | CALCULATED | service=6/6 (1); quality N/D/I/R=6/0/0/0; correct=6/6 | ALL_ACCEPTED=6; effective=6; reset_aborted=[] |
| phase43-b2-w1-m2 | SDR | CALCULATED | 6/6 = 1 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w1-m2 | OM | CALCULATED | 9/9 = 1 | [1,3,5,7,8,16,17,25,26] |
| phase43-b2-w1-m2 | FI | CALCULATED | 0 false isolations across 33 eligible transactions | [1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33] |
| phase43-b2-w1-m2 | DL | CALCULATED | 6/6 detected; cycle mean=1, transaction mean=1; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w1-m2 | IL | CALCULATED | 3/6 isolated; cycle mean=4, transaction mean=2; eligible non-isolated events remain in denominator | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w1-m2 | SP | NOT_APPLICABLE | N/A (B2 has no standby or promotion capability.) | [] |
| phase43-b2-w1-m2 | DD | CALCULATED | cycles DD/SQ=68/0; transactions DD/SQ=21/0; final=DEGRADED_DUPLEX, right-censored=true | accepted=33; reset_aborted=[] |
| phase43-b2-w1-m2 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w1-m2 | RC | CALCULATED | production=33/33 (1); handshake=33/33 (1) | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w1-m2 | MS | CALCULATED | service=33/33 (1); quality N/D/I/R=9/24/0/0; correct=33/33 | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w2-m2 | SDR | CALCULATED | 5/6 = 0.833333 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w2-m2 | OM | CALCULATED | 9/9 = 1 | [1,3,5,7,8,16,17,25,26] |
| phase43-b2-w2-m2 | FI | CALCULATED | 0 false isolations across 33 eligible transactions | [1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33] |
| phase43-b2-w2-m2 | DL | CALCULATED | 5/6 detected; cycle mean=2, transaction mean=1; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w2-m2 | IL | CALCULATED | 3/5 isolated; cycle mean=6, transaction mean=2; eligible non-isolated events remain in denominator | [{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w2-m2 | SP | NOT_APPLICABLE | N/A (B2 has no standby or promotion capability.) | [] |
| phase43-b2-w2-m2 | DD | CALCULATED | cycles DD/SQ=89/0; transactions DD/SQ=21/0; final=DEGRADED_DUPLEX, right-censored=true | accepted=33; reset_aborted=[] |
| phase43-b2-w2-m2 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w2-m2 | RC | CALCULATED | production=33/33 (1); handshake=33/33 (1) | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w2-m2 | MS | CALCULATED | service=33/33 (1); quality N/D/I/R=9/24/0/0; correct=33/33 | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w3-m2 | SDR | CALCULATED | 4/6 = 0.666667 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w3-m2 | OM | CALCULATED | 9/9 = 1 | [1,3,5,7,8,16,17,25,26] |
| phase43-b2-w3-m2 | FI | CALCULATED | 0 false isolations across 33 eligible transactions | [1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33] |
| phase43-b2-w3-m2 | DL | CALCULATED | 4/6 detected; cycle mean=3, transaction mean=1; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w3-m2 | IL | CALCULATED | 3/4 isolated; cycle mean=8, transaction mean=2; eligible non-isolated events remain in denominator | [{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w3-m2 | SP | NOT_APPLICABLE | N/A (B2 has no standby or promotion capability.) | [] |
| phase43-b2-w3-m2 | DD | CALCULATED | cycles DD/SQ=110/0; transactions DD/SQ=21/0; final=DEGRADED_DUPLEX, right-censored=true | accepted=33; reset_aborted=[] |
| phase43-b2-w3-m2 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w3-m2 | RC | CALCULATED | production=33/33 (1); handshake=33/33 (1) | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w3-m2 | MS | CALCULATED | service=33/33 (1); quality N/D/I/R=9/24/0/0; correct=33/33 | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w2-m1-r2 | SDR | CALCULATED | 5/6 = 0.833333 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w2-m1-r2 | OM | CALCULATED | 6/6 = 1 | [1,3,5,7,16,25] |
| phase43-b2-w2-m1-r2 | FI | CALCULATED | 0 false isolations across 33 eligible transactions | [1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33] |
| phase43-b2-w2-m1-r2 | DL | CALCULATED | 5/6 detected; cycle mean=2, transaction mean=1; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w2-m1-r2 | IL | CALCULATED | 5/5 isolated; cycle mean=2, transaction mean=1; eligible non-isolated events remain in denominator | [{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w2-m1-r2 | SP | NOT_APPLICABLE | N/A (B2 has no standby or promotion capability.) | [] |
| phase43-b2-w2-m1-r2 | DD | CALCULATED | cycles DD/SQ=113/0; transactions DD/SQ=26/0; final=DEGRADED_DUPLEX, right-censored=true | accepted=33; reset_aborted=[] |
| phase43-b2-w2-m1-r2 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w2-m1-r2 | RC | CALCULATED | production=33/33 (1); handshake=33/33 (1) | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w2-m1-r2 | MS | CALCULATED | service=33/33 (1); quality N/D/I/R=2/31/0/0; correct=33/33 | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w2-m3 | SDR | CALCULATED | 5/6 = 0.833333 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w2-m3 | OM | CALCULATED | 12/12 = 1 | [1,3,5,7,8,9,16,17,18,25,26,27] |
| phase43-b2-w2-m3 | FI | CALCULATED | 0 false isolations across 33 eligible transactions | [1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33] |
| phase43-b2-w2-m3 | DL | CALCULATED | 5/6 detected; cycle mean=2, transaction mean=1; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w2-m3 | IL | CALCULATED | 3/5 isolated; cycle mean=10, transaction mean=3; eligible non-isolated events remain in denominator | [{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w2-m3 | SP | NOT_APPLICABLE | N/A (B2 has no standby or promotion capability.) | [] |
| phase43-b2-w2-m3 | DD | CALCULATED | cycles DD/SQ=77/0; transactions DD/SQ=18/0; final=DEGRADED_DUPLEX, right-censored=true | accepted=33; reset_aborted=[] |
| phase43-b2-w2-m3 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w2-m3 | RC | CALCULATED | production=33/33 (1); handshake=33/33 (1) | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w2-m3 | MS | CALCULATED | service=33/33 (1); quality N/D/I/R=12/21/0/0; correct=33/33 | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w2-m4 | SDR | CALCULATED | 5/6 = 0.833333 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w2-m4 | OM | CALCULATED | 15/15 = 1 | [1,3,5,7,8,9,10,16,17,18,19,25,26,27,28] |
| phase43-b2-w2-m4 | FI | CALCULATED | 0 false isolations across 33 eligible transactions | [1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33] |
| phase43-b2-w2-m4 | DL | CALCULATED | 5/6 detected; cycle mean=2, transaction mean=1; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w2-m4 | IL | CALCULATED | 3/5 isolated; cycle mean=14, transaction mean=4; eligible non-isolated events remain in denominator | [{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":7,"fault_type":"DATA_CORRUPTION","target_replica":"A"},{"activation_transaction":16,"fault_type":"DATA_CORRUPTION","target_replica":"B"},{"activation_transaction":25,"fault_type":"DATA_CORRUPTION","target_replica":"C"}] |
| phase43-b2-w2-m4 | SP | NOT_APPLICABLE | N/A (B2 has no standby or promotion capability.) | [] |
| phase43-b2-w2-m4 | DD | CALCULATED | cycles DD/SQ=65/0; transactions DD/SQ=15/0; final=DEGRADED_DUPLEX, right-censored=true | accepted=33; reset_aborted=[] |
| phase43-b2-w2-m4 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w2-m4 | RC | CALCULATED | production=33/33 (1); handshake=33/33 (1) | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b2-w2-m4 | MS | CALCULATED | service=33/33 (1); quality N/D/I/R=15/18/0/0; correct=33/33 | ALL_ACCEPTED=33; effective=33; reset_aborted=[] |
| phase43-b3-w1-m2-q3 | SDR | CALCULATED | 3/3 = 1 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w1-m2-q3 | OM | CALCULATED | 3/3 = 1 | [1,3,5] |
| phase43-b3-w1-m2-q3 | FI | CALCULATED | 0 false isolations across 6 eligible transactions | [1,2,3,4,5,6] |
| phase43-b3-w1-m2-q3 | DL | CALCULATED | 3/3 detected; cycle mean=1, transaction mean=1; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w1-m2-q3 | IL | CALCULATED | 0/3 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w1-m2-q3 | SP | CALCULATED | 2/5 promoted; attempts=40, successful closes=11; per-opportunity latencies are reported separately | [{"isolation_transaction":8,"target_replica":"A"},{"isolation_transaction":18,"target_replica":"B"},{"isolation_transaction":28,"target_replica":"C"},{"isolation_transaction":38,"target_replica":"A"},{"isolation_transaction":50,"target_replica":"A"}] |
| phase43-b3-w1-m2-q3 | DD | CALCULATED | cycles DD/SQ=15/114; transactions DD/SQ=5/35; final=TRIPLEX_NOMINAL, right-censored=false | accepted=62; reset_aborted=[] |
| phase43-b3-w1-m2-q3 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w1-m2-q3 | RC | CALCULATED | production=62/62 (1); handshake=62/62 (1) | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w1-m2-q3 | MS | CALCULATED | service=62/62 (1); quality N/D/I/R=17/45/0/0; correct=62/62 | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w2-m2-q3 | SDR | CALCULATED | 2/3 = 0.666667 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m2-q3 | OM | CALCULATED | 3/3 = 1 | [1,3,5] |
| phase43-b3-w2-m2-q3 | FI | CALCULATED | 0 false isolations across 6 eligible transactions | [1,2,3,4,5,6] |
| phase43-b3-w2-m2-q3 | DL | CALCULATED | 2/3 detected; cycle mean=2, transaction mean=1; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m2-q3 | IL | CALCULATED | 0/2 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | [{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m2-q3 | SP | CALCULATED | 2/5 promoted; attempts=40, successful closes=11; per-opportunity latencies are reported separately | [{"isolation_transaction":8,"target_replica":"A"},{"isolation_transaction":18,"target_replica":"B"},{"isolation_transaction":28,"target_replica":"C"},{"isolation_transaction":38,"target_replica":"A"},{"isolation_transaction":50,"target_replica":"A"}] |
| phase43-b3-w2-m2-q3 | DD | CALCULATED | cycles DD/SQ=20/149; transactions DD/SQ=5/35; final=TRIPLEX_NOMINAL, right-censored=false | accepted=62; reset_aborted=[] |
| phase43-b3-w2-m2-q3 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w2-m2-q3 | RC | CALCULATED | production=62/62 (1); handshake=62/62 (1) | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w2-m2-q3 | MS | CALCULATED | service=62/62 (1); quality N/D/I/R=17/45/0/0; correct=62/62 | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w3-m2-q3 | SDR | CALCULATED | 1/3 = 0.333333 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w3-m2-q3 | OM | CALCULATED | 3/3 = 1 | [1,3,5] |
| phase43-b3-w3-m2-q3 | FI | CALCULATED | 0 false isolations across 6 eligible transactions | [1,2,3,4,5,6] |
| phase43-b3-w3-m2-q3 | DL | CALCULATED | 1/3 detected; cycle mean=3, transaction mean=1; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w3-m2-q3 | IL | CALCULATED | 0/1 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | [{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w3-m2-q3 | SP | CALCULATED | 2/5 promoted; attempts=40, successful closes=11; per-opportunity latencies are reported separately | [{"isolation_transaction":8,"target_replica":"A"},{"isolation_transaction":18,"target_replica":"B"},{"isolation_transaction":28,"target_replica":"C"},{"isolation_transaction":38,"target_replica":"A"},{"isolation_transaction":50,"target_replica":"A"}] |
| phase43-b3-w3-m2-q3 | DD | CALCULATED | cycles DD/SQ=25/184; transactions DD/SQ=5/35; final=TRIPLEX_NOMINAL, right-censored=false | accepted=62; reset_aborted=[] |
| phase43-b3-w3-m2-q3 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w3-m2-q3 | RC | CALCULATED | production=62/62 (1); handshake=62/62 (1) | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w3-m2-q3 | MS | CALCULATED | service=62/62 (1); quality N/D/I/R=17/45/0/0; correct=62/62 | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w2-m1-q3 | SDR | CALCULATED | 2/3 = 0.666667 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m1-q3 | OM | CALCULATED | 3/3 = 1 | [1,3,5] |
| phase43-b3-w2-m1-q3 | FI | CALCULATED | 0 false isolations across 6 eligible transactions | [1,2,3,4,5,6] |
| phase43-b3-w2-m1-q3 | DL | CALCULATED | 2/3 detected; cycle mean=2, transaction mean=1; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m1-q3 | IL | CALCULATED | 2/2 isolated; cycle mean=2, transaction mean=1; eligible non-isolated events remain in denominator | [{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m1-q3 | SP | CALCULATED | 2/7 promoted; attempts=47, successful closes=13; per-opportunity latencies are reported separately | [{"isolation_transaction":3,"target_replica":"A"},{"isolation_transaction":5,"target_replica":"A"},{"isolation_transaction":7,"target_replica":"A"},{"isolation_transaction":17,"target_replica":"B"},{"isolation_transaction":27,"target_replica":"C"},{"isolation_transaction":37,"target_replica":"A"},{"isolation_transaction":49,"target_replica":"A"}] |
| phase43-b3-w2-m1-q3 | DD | CALCULATED | cycles DD/SQ=28/173; transactions DD/SQ=7/40; final=TRIPLEX_NOMINAL, right-censored=false | accepted=62; reset_aborted=[] |
| phase43-b3-w2-m1-q3 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w2-m1-q3 | RC | CALCULATED | production=62/62 (1); handshake=62/62 (1) | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w2-m1-q3 | MS | CALCULATED | service=62/62 (1); quality N/D/I/R=8/54/0/0; correct=62/62 | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w2-m3-q3 | SDR | CALCULATED | 2/3 = 0.666667 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m3-q3 | OM | CALCULATED | 3/3 = 1 | [1,3,5] |
| phase43-b3-w2-m3-q3 | FI | CALCULATED | 0 false isolations across 6 eligible transactions | [1,2,3,4,5,6] |
| phase43-b3-w2-m3-q3 | DL | CALCULATED | 2/3 detected; cycle mean=2, transaction mean=1; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m3-q3 | IL | CALCULATED | 0/2 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | [{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m3-q3 | SP | CALCULATED | 2/5 promoted; attempts=35, successful closes=11; per-opportunity latencies are reported separately | [{"isolation_transaction":9,"target_replica":"A"},{"isolation_transaction":19,"target_replica":"B"},{"isolation_transaction":29,"target_replica":"C"},{"isolation_transaction":39,"target_replica":"A"},{"isolation_transaction":51,"target_replica":"A"}] |
| phase43-b3-w2-m3-q3 | DD | CALCULATED | cycles DD/SQ=20/129; transactions DD/SQ=5/30; final=TRIPLEX_NOMINAL, right-censored=false | accepted=62; reset_aborted=[] |
| phase43-b3-w2-m3-q3 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w2-m3-q3 | RC | CALCULATED | production=62/62 (1); handshake=62/62 (1) | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w2-m3-q3 | MS | CALCULATED | service=62/62 (1); quality N/D/I/R=22/40/0/0; correct=62/62 | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w2-m4-q3 | SDR | CALCULATED | 2/3 = 0.666667 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m4-q3 | OM | CALCULATED | 3/3 = 1 | [1,3,5] |
| phase43-b3-w2-m4-q3 | FI | CALCULATED | 0 false isolations across 6 eligible transactions | [1,2,3,4,5,6] |
| phase43-b3-w2-m4-q3 | DL | CALCULATED | 2/3 detected; cycle mean=2, transaction mean=1; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m4-q3 | IL | CALCULATED | 0/2 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | [{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m4-q3 | SP | CALCULATED | 2/5 promoted; attempts=30, successful closes=11; per-opportunity latencies are reported separately | [{"isolation_transaction":10,"target_replica":"A"},{"isolation_transaction":20,"target_replica":"B"},{"isolation_transaction":30,"target_replica":"C"},{"isolation_transaction":40,"target_replica":"A"},{"isolation_transaction":52,"target_replica":"A"}] |
| phase43-b3-w2-m4-q3 | DD | CALCULATED | cycles DD/SQ=20/109; transactions DD/SQ=5/25; final=TRIPLEX_NOMINAL, right-censored=false | accepted=62; reset_aborted=[] |
| phase43-b3-w2-m4-q3 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w2-m4-q3 | RC | CALCULATED | production=62/62 (1); handshake=62/62 (1) | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w2-m4-q3 | MS | CALCULATED | service=62/62 (1); quality N/D/I/R=27/35/0/0; correct=62/62 | ALL_ACCEPTED=62; effective=62; reset_aborted=[] |
| phase43-b3-w2-m2-q1 | SDR | CALCULATED | 2/3 = 0.666667 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m2-q1 | OM | CALCULATED | 3/3 = 1 | [1,3,5] |
| phase43-b3-w2-m2-q1 | FI | CALCULATED | 0 false isolations across 6 eligible transactions | [1,2,3,4,5,6] |
| phase43-b3-w2-m2-q1 | DL | CALCULATED | 2/3 detected; cycle mean=2, transaction mean=1; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m2-q1 | IL | CALCULATED | 0/2 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | [{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m2-q1 | SP | CALCULATED | 1/1 promoted; attempts=5, successful closes=1; per-opportunity latencies are reported separately | [{"isolation_transaction":8,"target_replica":"A"}] |
| phase43-b3-w2-m2-q1 | DD | CALCULATED | cycles DD/SQ=4/16; transactions DD/SQ=1/4; final=TRIPLEX_NOMINAL, right-censored=false | accepted=18; reset_aborted=[] |
| phase43-b3-w2-m2-q1 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=18; effective=18; reset_aborted=[] |
| phase43-b3-w2-m2-q1 | RC | CALCULATED | production=18/18 (1); handshake=18/18 (1) | ALL_ACCEPTED=18; effective=18; reset_aborted=[] |
| phase43-b3-w2-m2-q1 | MS | CALCULATED | service=18/18 (1); quality N/D/I/R=12/6/0/0; correct=18/18 | ALL_ACCEPTED=18; effective=18; reset_aborted=[] |
| phase43-b3-w2-m2-q5 | SDR | CALCULATED | 2/3 = 0.666667 | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m2-q5 | OM | CALCULATED | 3/3 = 1 | [1,3,5] |
| phase43-b3-w2-m2-q5 | FI | CALCULATED | 0 false isolations across 6 eligible transactions | [1,2,3,4,5,6] |
| phase43-b3-w2-m2-q5 | DL | CALCULATED | 2/3 detected; cycle mean=2, transaction mean=1; means cover detected events only | [{"activation_transaction":1,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m2-q5 | IL | CALCULATED | 0/2 isolated; cycle mean=—, transaction mean=—; eligible non-isolated events remain in denominator | [{"activation_transaction":3,"fault_type":"DELAYED_VALIDITY","target_replica":"A"},{"activation_transaction":5,"fault_type":"DELAYED_VALIDITY","target_replica":"A"}] |
| phase43-b3-w2-m2-q5 | SP | CALCULATED | 2/5 promoted; attempts=46, successful closes=17; per-opportunity latencies are reported separately | [{"isolation_transaction":8,"target_replica":"A"},{"isolation_transaction":18,"target_replica":"B"},{"isolation_transaction":28,"target_replica":"C"},{"isolation_transaction":38,"target_replica":"A"},{"isolation_transaction":50,"target_replica":"A"}] |
| phase43-b3-w2-m2-q5 | DD | CALCULATED | cycles DD/SQ=20/173; transactions DD/SQ=5/41; final=TRIPLEX_NOMINAL, right-censored=false | accepted=64; reset_aborted=[] |
| phase43-b3-w2-m2-q5 | UV | CALCULATED | 0 unsafe; sequence=0, data=0 | ALL_ACCEPTED=64; effective=64; reset_aborted=[] |
| phase43-b3-w2-m2-q5 | RC | CALCULATED | production=64/64 (1); handshake=64/64 (1) | ALL_ACCEPTED=64; effective=64; reset_aborted=[] |
| phase43-b3-w2-m2-q5 | MS | CALCULATED | service=64/64 (1); quality N/D/I/R=13/51/0/0; correct=64/64 | ALL_ACCEPTED=64; effective=64; reset_aborted=[] |

## B3 promotion opportunities by fault context

Each row preserves the isolation pair, linked fault activation, promotion event,
qualification-attempt and successful-close identities, and reset/run-end censoring.
No average across the 38 opportunities is used.

| Run (W/M/Q) | Context | Target | Isolation tx | Promotion tx | Cycle latency | Accepted-tx latency | Attempts | Successful closes | Outcome/censor |
|---|---|---:|---:|---:|---:|---:|---|---|---|
| phase43-b3-w1-m2-q3 (1/2/3) | M-sensitivity / D-suppression overlay | A | 8 | — | — | — | [9,10,11,12,13,14,15,16] | [16] | RIGHT-CENSORED: RESET |
| phase43-b3-w1-m2-q3 (1/2/3) | M-sensitivity / D-suppression overlay | B | 18 | — | — | — | [19,20,21,22,23,24,25,26] | [26] | RIGHT-CENSORED: RESET |
| phase43-b3-w1-m2-q3 (1/2/3) | M-sensitivity / D-suppression overlay | C | 28 | — | — | — | [29,30,31,32,33,34,35,36] | [36] | RIGHT-CENSORED: RESET |
| phase43-b3-w1-m2-q3 (1/2/3) | Primary-Q qualification | A | 38 | 45 | 21 | 7 | [39,40,41,42,43,44,45] | [43,44,45] | PROMOTED |
| phase43-b3-w1-m2-q3 (1/2/3) | Partial-streak restart | A | 50 | 59 | 27 | 9 | [51,52,53,54,55,56,57,58,59] | [54,55,57,58,59] | PROMOTED |
| phase43-b3-w2-m2-q3 (2/2/3) | M-sensitivity / D-suppression overlay | A | 8 | — | — | — | [9,10,11,12,13,14,15,16] | [16] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m2-q3 (2/2/3) | M-sensitivity / D-suppression overlay | B | 18 | — | — | — | [19,20,21,22,23,24,25,26] | [26] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m2-q3 (2/2/3) | M-sensitivity / D-suppression overlay | C | 28 | — | — | — | [29,30,31,32,33,34,35,36] | [36] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m2-q3 (2/2/3) | Primary-Q qualification | A | 38 | 45 | 28 | 7 | [39,40,41,42,43,44,45] | [43,44,45] | PROMOTED |
| phase43-b3-w2-m2-q3 (2/2/3) | Partial-streak restart | A | 50 | 59 | 36 | 9 | [51,52,53,54,55,56,57,58,59] | [54,55,57,58,59] | PROMOTED |
| phase43-b3-w3-m2-q3 (3/2/3) | M-sensitivity / D-suppression overlay | A | 8 | — | — | — | [9,10,11,12,13,14,15,16] | [16] | RIGHT-CENSORED: RESET |
| phase43-b3-w3-m2-q3 (3/2/3) | M-sensitivity / D-suppression overlay | B | 18 | — | — | — | [19,20,21,22,23,24,25,26] | [26] | RIGHT-CENSORED: RESET |
| phase43-b3-w3-m2-q3 (3/2/3) | M-sensitivity / D-suppression overlay | C | 28 | — | — | — | [29,30,31,32,33,34,35,36] | [36] | RIGHT-CENSORED: RESET |
| phase43-b3-w3-m2-q3 (3/2/3) | Primary-Q qualification | A | 38 | 45 | 35 | 7 | [39,40,41,42,43,44,45] | [43,44,45] | PROMOTED |
| phase43-b3-w3-m2-q3 (3/2/3) | Partial-streak restart | A | 50 | 59 | 45 | 9 | [51,52,53,54,55,56,57,58,59] | [54,55,57,58,59] | PROMOTED |
| phase43-b3-w2-m1-q3 (2/1/3) | W-delay-induced isolation | A | 3 | — | — | — | [4] | [4] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m1-q3 (2/1/3) | W-delay-induced isolation | A | 5 | — | — | — | [6] | [6] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m1-q3 (2/1/3) | M-sensitivity / D-suppression overlay | A | 7 | — | — | — | [8,9,10,11,12,13,14,15,16] | [16] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m1-q3 (2/1/3) | M-sensitivity / D-suppression overlay | B | 17 | — | — | — | [18,19,20,21,22,23,24,25,26] | [26] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m1-q3 (2/1/3) | M-sensitivity / D-suppression overlay | C | 27 | — | — | — | [28,29,30,31,32,33,34,35,36] | [36] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m1-q3 (2/1/3) | Primary-Q qualification | A | 37 | 45 | 32 | 8 | [38,39,40,41,42,43,44,45] | [43,44,45] | PROMOTED |
| phase43-b3-w2-m1-q3 (2/1/3) | Partial-streak restart | A | 49 | 59 | 40 | 10 | [50,51,52,53,54,55,56,57,58,59] | [54,55,57,58,59] | PROMOTED |
| phase43-b3-w2-m3-q3 (2/3/3) | M-sensitivity / D-suppression overlay | A | 9 | — | — | — | [10,11,12,13,14,15,16] | [16] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m3-q3 (2/3/3) | M-sensitivity / D-suppression overlay | B | 19 | — | — | — | [20,21,22,23,24,25,26] | [26] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m3-q3 (2/3/3) | M-sensitivity / D-suppression overlay | C | 29 | — | — | — | [30,31,32,33,34,35,36] | [36] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m3-q3 (2/3/3) | Primary-Q qualification | A | 39 | 45 | 24 | 6 | [40,41,42,43,44,45] | [43,44,45] | PROMOTED |
| phase43-b3-w2-m3-q3 (2/3/3) | Partial-streak restart | A | 51 | 59 | 32 | 8 | [52,53,54,55,56,57,58,59] | [54,55,57,58,59] | PROMOTED |
| phase43-b3-w2-m4-q3 (2/4/3) | M-sensitivity / D-suppression overlay | A | 10 | — | — | — | [11,12,13,14,15,16] | [16] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m4-q3 (2/4/3) | M-sensitivity / D-suppression overlay | B | 20 | — | — | — | [21,22,23,24,25,26] | [26] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m4-q3 (2/4/3) | M-sensitivity / D-suppression overlay | C | 30 | — | — | — | [31,32,33,34,35,36] | [36] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m4-q3 (2/4/3) | Primary-Q qualification | A | 40 | 45 | 20 | 5 | [41,42,43,44,45] | [43,44,45] | PROMOTED |
| phase43-b3-w2-m4-q3 (2/4/3) | Partial-streak restart | A | 52 | 59 | 28 | 7 | [53,54,55,56,57,58,59] | [54,55,57,58,59] | PROMOTED |
| phase43-b3-w2-m2-q1 (2/2/1) | Primary-Q qualification | A | 8 | 13 | 20 | 5 | [9,10,11,12,13] | [13] | PROMOTED |
| phase43-b3-w2-m2-q5 (2/2/5) | M-sensitivity / D-suppression overlay | A | 8 | — | — | — | [9,10,11,12,13,14,15,16] | [16] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m2-q5 (2/2/5) | M-sensitivity / D-suppression overlay | B | 18 | — | — | — | [19,20,21,22,23,24,25,26] | [26] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m2-q5 (2/2/5) | M-sensitivity / D-suppression overlay | C | 28 | — | — | — | [29,30,31,32,33,34,35,36] | [36] | RIGHT-CENSORED: RESET |
| phase43-b3-w2-m2-q5 (2/2/5) | Primary-Q qualification | A | 38 | 47 | 36 | 9 | [39,40,41,42,43,44,45,46,47] | [43,44,45,46,47] | PROMOTED |
| phase43-b3-w2-m2-q5 (2/2/5) | Partial-streak restart | A | 50 | 63 | 52 | 13 | [51,52,53,54,55,56,57,58,59,60,61,62,63] | [54,55,56,57,59,60,61,62,63] | PROMOTED |

Context classification follows the event-linked activation and manifest exclusion
reason: delayed-validity activation → W-delay-induced; M-sensitivity reason with
D suppression → M/D overlay; primary-Q reason → primary-Q; partial-streak reason →
partial-streak restart. The CSV retains each overlapping D VALID_SUPPRESSION activation
and terminal event/cycle within the opportunity's attempt window, as well as reset or
run-end censoring. Q changes the consecutive successful qualification requirement; M
changes when an active replica is isolated and therefore which qualification window
starts. These mechanisms are not pooled.

## Degraded-mode analysis

B2 and B3 are analyzed separately. Cycle counts are the retained cycle-sampled mode
intervals; transaction counts use pre-close mode for completed transactions. Reset
sample cycles excluded and classified transaction records are retained in the degraded
mode CSV.

| Run | Profile | DD cycles | Spare-qualifying cycles | DD transactions | Spare-qualifying transactions | Final mode | Right-censored |
|---|---|---:|---:|---:|---:|---|---|
| phase43-b2-w1-m2 | B2 | 68 | 0 | 21 | 0 | DEGRADED_DUPLEX | true |
| phase43-b2-w2-m2 | B2 | 89 | 0 | 21 | 0 | DEGRADED_DUPLEX | true |
| phase43-b2-w3-m2 | B2 | 110 | 0 | 21 | 0 | DEGRADED_DUPLEX | true |
| phase43-b2-w2-m1-r2 | B2 | 113 | 0 | 26 | 0 | DEGRADED_DUPLEX | true |
| phase43-b2-w2-m3 | B2 | 77 | 0 | 18 | 0 | DEGRADED_DUPLEX | true |
| phase43-b2-w2-m4 | B2 | 65 | 0 | 15 | 0 | DEGRADED_DUPLEX | true |
| phase43-b3-w1-m2-q3 | B3 | 15 | 114 | 5 | 35 | TRIPLEX_NOMINAL | false |
| phase43-b3-w2-m2-q3 | B3 | 20 | 149 | 5 | 35 | TRIPLEX_NOMINAL | false |
| phase43-b3-w3-m2-q3 | B3 | 25 | 184 | 5 | 35 | TRIPLEX_NOMINAL | false |
| phase43-b3-w2-m1-q3 | B3 | 28 | 173 | 7 | 40 | TRIPLEX_NOMINAL | false |
| phase43-b3-w2-m3-q3 | B3 | 20 | 129 | 5 | 30 | TRIPLEX_NOMINAL | false |
| phase43-b3-w2-m4-q3 | B3 | 20 | 109 | 5 | 25 | TRIPLEX_NOMINAL | false |
| phase43-b3-w2-m2-q1 | B3 | 4 | 16 | 1 | 4 | TRIPLEX_NOMINAL | false |
| phase43-b3-w2-m2-q5 | B3 | 20 | 173 | 5 | 41 | TRIPLEX_NOMINAL | false |

Every B2 run ends in DEGRADED_DUPLEX and is marked right-censored at run end. B3 ends
nominal, but its earlier DD and SPARE_QUALIFYING durations remain present in the counts.
These are cumulative durations over unequal run windows, not normalized reliability
rates or interchangeable exposure denominators.

## Metric-specific interpretation and limitations

- SDR and DL retain all eligible events, including undetected events; latency values
  apply only to detected events. IL retains eligible non-isolated events in its
  denominator and reports no fabricated latency for them.
- OM is a rate over the manifest's predeclared fault-affected transactions. The B2-M
  denominators vary with M and must accompany each rate.
- FI is a count (not a rate) over its manifest transaction set and uses the exact
  target-by-transaction mapping. N/A in B1 is not zero.
- SP is opportunity/event specific. For unpromoted opportunities, reset censoring is
  distinguished from run-end censoring. Cycle and accepted-transaction latencies are
  never combined.
- DD is reported by mode in both cycles and completed transactions. A shorter raw
  duration is not automatically a better result without a specified fault exposure and
  design objective.
- UV is a count; RC reports distinct production and handshake ratios; MS reports valid
  service, quality-specific counts/ratios, and correct-result availability separately.
  In this campaign all 17 transaction CSVs have no reset-aborted requests.
- UV/MS full denominator identities are reconstructed from transactions.csv because
  their aggregated schemas retain the denominator and outcome identities, not a separate
  duplicate full-population list.
- These deterministic runs support no statistical significance or confidence claims.
  No universal optimum or parameter interaction is inferred.

## Provenance and generated-file hashes

- Manifest: `84c15b66a03115057fcd15514071ff0bf9cc28bf9bff9c4ba0d150fd9ffc9e59`
- Sensitivity matrix: `bf9a234da039b24197a5192a6667ef6fc0d5d74d1017e64f3822a135a011e36e`
- `analyze_phase43_sensitivity.py`: `ea554fbe0a985908344d4b161e6e3b005433d0dcc6418fe2ab83eae63ea6edf4`
- `phase43-aggregation-audit.md`: `eac324928b4ea96a0b4b4845f42e979922c95aee25de16b973606d583c6ef1fa`
- `phase43-controlled-contrasts.csv`: `cbb722bc7ac152dfa583f0a07114744951f6af047df8d0294a518644f4e1406a`
- `phase43-degraded-mode-analysis.csv`: `6981902395716a97a17f8f5dddc17159d6b5ae055e4286f63617b3a3fdbdf8a9`
- `phase43-event-level-analysis.csv`: `c1c6d3d04b081123af8c634b8e46ac0161fa03fcbc738694910f14778770a437`
- `phase43-promotion-opportunities.csv`: `f4aa2a32370eeb64755f248fe991c41145d111297ed3495a8bfae4a4a2c4661d`
- `phase43-run-summary.csv`: `7d75caadb1d26dc10f3aae110b2b3530413c936fa0b65f88e16ffa63f058736d`

The aggregation-audit record is reconstructed from the completed audit result; this
analysis does not claim that regenerating this record constitutes a new independent
semantic audit.
