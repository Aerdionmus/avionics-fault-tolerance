# Contribution and engineering workflow

1. Read the SAS, SRS, VVP, and relevant architecture decision before changing design behaviour.
2. Raise an issue or record an architecture decision before changing interfaces, state semantics, fault assumptions, or metrics.
3. Use a focused branch and small commits.
4. Keep synthesizable RTL separate from testbench-only fault injection and golden-model logic.
5. Link each behaviour change to requirement IDs and test IDs.
6. Run analysis, elaboration, unit tests, integration tests, and regression before requesting review.
7. Include simulator version, commands, logs, configuration, seed, and relevant waveform evidence in the report.
8. Do not commit generated waveform dumps or large build artifacts by default; retain selected, small evidence artefacts only when documented.
9. Never state that a feature is verified solely because Copilot generated code or because a waveform appears plausible. Assertions and expected-result checks are required.
10. Do not claim hardware implementation, aircraft suitability, or certification.
