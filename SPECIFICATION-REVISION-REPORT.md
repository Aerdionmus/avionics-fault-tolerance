# Specification Revision Report — v0.1 to v0.2

**Repository:** `Aerdionmus/avionics-fault-tolerance`<br>
**Prepared:** 2026-12-19<br>
**Scope:** Documentation-only revision. No GitHub operations were performed.

## Executive decision

v0.2 is the approved working implementation baseline as of 2026-12-20. It resolves the three principal architecture ambiguities identified in the v0.1 review:

1. invalid-result deadlock;
2. ambiguous cycle-level collection timing;
3. unclear standby qualification lifecycle.

The revised documents were reviewed together. The four outstanding architecture decisions were accepted on 2026-12-20, authorising RTL implementation.

## Changes made

### 1. Transaction completion separated from result validity

The ICD now uses:
- `response_valid`: completed response record is available;
- `response_ready`: consumer accepts response;
- `result_valid`: response carries a trustworthy result;
- `result_quality`: nominal, degraded, or invalid.

Every accepted request produces exactly one response, even when consensus fails. This removes the deadlock where `result_valid=0` prevented the only outstanding transaction from being retired.

### 2. Cycle-level timing made explicit

The revised ICD defines:
- request acceptance at t0;
- captured transaction register;
- replica records settling after t0;
- collection close at t0+W;
- response registration after the closing edge;
- response backpressure and retirement;
- late/stale response rejection.

The replicas are specified as combinational transforms of the captured transaction register in the baseline, avoiding an ambiguous same-edge registered-output sampling assumption.

### 3. Standby lifecycle clarified

D is shadow-monitored before isolation, without accumulating a promotion streak. After isolation, qualification starts at zero and requires Q consecutive matches with the surviving pair. Any failed qualification transaction resets the streak. Promotion commits at the Q-th transaction close edge. The Q-th response is degraded; the next transaction uses the promoted set.

### 4. System state separated from transaction outcome

`NO_CONSENSUS` and `UNAVAILABLE` are transaction outcomes, not sticky system modes. Persistent architecture modes and per-replica health states are separately defined.

### 5. Requirements and verification expanded

- Added FR-023 through FR-027 for response completion, response stability, stale response handling, pre-isolation shadow monitoring, and Q-th response semantics.
- Added software test identifiers TB-SW-001 through TB-SW-005.
- Corrected traceability verification levels.
- Added response completion ratio and explicit response-stability assertions.
- Removed sequence-wraparound support from v0.2 scope; test boundaries and stale tags instead.

## Review findings still requiring a human decision

1. **Replica implementation style:** v0.2 uses combinational transforms from a captured transaction register. Confirm this is acceptable for the intended RTL demonstration, or choose registered replica pipelines and revise the collection timing accordingly.
2. **Timeout semantics:** confirm that W=1 means collection closes at t0+1 and that nominal records are stable before that edge.
3. **Quality on the M-th outlier transaction:** v0.2 marks the isolation-triggering response degraded. Confirm this policy.
4. **Promotion semantics:** v0.2 marks the Q-th qualification response degraded and applies the promoted active set to the next transaction. Confirm.
5. **System mode encodings:** numeric encodings remain to be assigned in one VHDL package during implementation planning.
6. **Research novelty:** remains provisional. No novelty claim is approved.

## Validation performed on this package

- Requirement IDs in the revised SRS: 27 functional + 8 non-functional = 35.
- Traceability CSV contains 35 requirement rows.
- Test identifiers referenced by the CSV are defined in the VVP, or explicitly named as static/compile/review activities. NFR-005 now maps to TB-SW-005.
- README links refer to the expected repository-relative document paths.
- No RTL, CI workflow, or executable testbench was created because implementation remains gated on approval.

## Handling

The revised files were applied to the local working copy and reviewed. The v0.2 baseline was approved for implementation on 2026-12-20. GitHub operations remain under the repository owner's control.
