# Phase 4.3 aggregation semantic-audit record

## Record status

**PASS — reconstructed from the completed post-aggregation audit result.**
This file records the completed audit outcome and is not a claim that generating
this record reran or newly performed an independent semantic audit.

- Approved baseline: `e0cf091bfc795f5d581b2e5b64737fe44185fc5e`
- Approved runs: 17
- Metric outputs: 170
- Status mismatches: 0
- Event-population mismatches: 0
- Transaction-population mismatches: 0
- Promotion mismatches: 0
- Numerator/denominator mismatches: 0
- Independent calculation mismatches: 0

## Recorded checks

- The eligibility manifest contains exactly the 17 approved run IDs and excludes
  the old failed `phase43-b1-w2` run.
- All ten metric statuses in each output match manifest eligibility; N/A remains
  distinct from calculated zero.
- SDR/DL eligible event populations match; IL populations match the manifest and
  retain eligible non-isolated events. B3 M/Q multi-fault exclusions remain excluded.
- OM, FI, target overrides, and ALL_ACCEPTED populations were checked by identity;
  the B2 and B3 specific denominators and exclusions were preserved.
- All 38 B3 opportunity pairs map to their manifest pair and one isolation transition;
  promotion event sequences and qualification records were checked per opportunity.
- B2 final DEGRADED_DUPLEX intervals are right-censored at run end. B3 retains earlier
  degraded intervals despite final nominal mode; reset exclusions were preserved.
- Run identity, CSV row counts and hashes, validation-report and manifest snapshots,
  source commit, and clean-worktree provenance matched.

## Current read-only preflight

- Manifest SHA-256: `84c15b66a03115057fcd15514071ff0bf9cc28bf9bff9c4ba0d150fd9ffc9e59`
- Sensitivity matrix SHA-256: `bf9a234da039b24197a5192a6667ef6fc0d5d74d1017e64f3822a135a011e36e`
- Every current aggregation remains COMPLETE and its metric statuses match the
  manifest. Per-run evidence and aggregation files were only read.
