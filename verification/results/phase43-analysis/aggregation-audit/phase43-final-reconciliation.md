# Phase 4.3 final reconciliation record

## Record status

**PASS - read-only reconciliation of the regenerated Phase 4.3 package.**

This record does not replace the completed aggregation audit and makes no independent
simulation, aggregation, or metric-calculation claim.

## B3 W sensitivity reconciliation

The controlled runs are `phase43-b3-w1-m2-q3`, `phase43-b3-w2-m2-q3`, and
`phase43-b3-w3-m2-q3`, with M=2 and Q=3.

| W | Run | SDR eligible/detected | SDR undetected identities | IL eligible identities | IL isolated/not-isolated | IL ratio |
|---|---|---|---|---|---|---|
| 1 | `phase43-b3-w1-m2-q3` | 3/3; FE000001(tx1/A/DV), FE000002(tx3/A/DV), FE000003(tx5/A/DV) | None | tx1/A, tx3/A, tx5/A | 0 isolated; 3 not isolated: tx1/A, tx3/A, tx5/A | 0/3 |
| 2 | `phase43-b3-w2-m2-q3` | 2/3; FE000002(tx3/A/DV), FE000003(tx5/A/DV) | FE000001(tx1/A/DV) | tx3/A, tx5/A | 0 isolated; 2 not isolated: tx3/A, tx5/A | 0/2 |
| 3 | `phase43-b3-w3-m2-q3` | 1/3; FE000003(tx5/A/DV) | FE000001(tx1/A/DV), FE000002(tx3/A/DV) | tx5/A | 0 isolated; 1 not isolated: tx5/A | 0/1 |

`DV` means `DELAYED_VALIDITY`. SDR uses
`scenario_detection_rate.numerator / scenario_detection_rate.denominator` and DL uses
the detected subset of the same three manifest fault events. IL uses
`isolation_latency.isolated_event_count / isolation_latency.eligible_event_count`.
The three D-suppressed `DATA_CORRUPTION` episodes and the two qualification episodes
remain outside these single-fault W/IL populations.

The authoritative report table and narrative now state SDR and IL separately:

- W1: SDR 3/3; IL 0/3
- W2: SDR 2/3; IL 0/2
- W3: SDR 1/3; IL 0/1

## B2 W sensitivity reconciliation

The controlled runs are `phase43-b2-w1-m2`, `phase43-b2-w2-m2`, and
`phase43-b2-w3-m2`, with M=2.

| W | Run | IL isolated identities | IL not-isolated identities | IL ratio |
|---|---|---|---|---|
| 1 | `phase43-b2-w1-m2` | FE000004(tx7/A/DC), FE000005(tx16/B/DC), FE000006(tx25/C/DC) | FE000001(tx1/A/DV), FE000002(tx3/A/DV), FE000003(tx5/A/DV) | 3/6 |
| 2 | `phase43-b2-w2-m2` | FE000004(tx7/A/DC), FE000005(tx16/B/DC), FE000006(tx25/C/DC) | FE000002(tx3/A/DV), FE000003(tx5/A/DV) | 3/5 |
| 3 | `phase43-b2-w3-m2` | FE000004(tx7/A/DC), FE000005(tx16/B/DC), FE000006(tx25/C/DC) | FE000003(tx5/A/DV) | 3/4 |

`DC` means `DATA_CORRUPTION`. These ratios come from B2
`isolation_latency.isolated_event_count / isolation_latency.eligible_event_count`
and must not be relabelled as B3 results.

The 5/6 figure is SDR, not isolation:

- Run: `phase43-b2-w2-m2`
- Metric: `scenario_detection_rate`
- Calculation: `numerator=5`, `denominator=6`, `value=5/6`
- Meaning: 5 of the six B2-W manifest eligible fault events are detected
- Detected identities: FE000002(tx3/A/DV), FE000003(tx5/A/DV), FE000004(tx7/A/DC),
  FE000005(tx16/B/DC), FE000006(tx25/C/DC)
- Undetected identity: FE000001(tx1/A/DV)

The 5/6 SDR also appears as the controlled reference in B2 M sensitivity runs such as
`phase43-b2-w2-m3` and `phase43-b2-w2-m4`, where the metric population is unchanged.
It is not evidence for a B3 isolation ratio.

## D-suppression reconciliation

The 38 promotion-opportunity rows retain their classifications:

- 38 total opportunities
- 36 with one or more parsed JSON interval objects
- 2 with actual empty interval lists
- 0 invalid or unverifiable intervals
- 36 populated intervals overlapping the defined qualification window
- 0 populated intervals not overlapping qualification
- 0 unsupported opportunity classifications

The two empty lists are both M1 W-delay isolation opportunities in
`phase43-b3-w2-m1-q3`:

- Target A, isolation transaction 3
- Target A, isolation transaction 5

The 36 populated lists match original activation and fault-restoration event records,
including event index, fault-event ID, target/transaction context, start cycle, and end
cycle. Partial-streak rows may contain two interval objects.

## Limitations and conclusion

The B3 and B2 populations are distinct. B3 IL is a changing delayed-validity population
with no observed isolation, while B2 IL combines delayed-validity and data-corruption
eligible events and isolates the three corruption events. No metric formula or
population was changed during reconciliation.

No overall B3 or B2 winner is inferred. The D-suppression classification is supported
by the source events and retained CSV evidence.
