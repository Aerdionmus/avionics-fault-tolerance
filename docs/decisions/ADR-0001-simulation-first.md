# ADR-0001: Simulation-first toolchain and initial architecture boundary

- **Status:** Proposed
- **Date:** 2026-12-19
- **Decision owners:** Project architecture/review and project maintainer

## Context

No FPGA development board is available. The original ModelSim project/code has been lost. The project must remain reproducible on the user's Ubuntu laptop and suitable for a public GitHub repository.

## Decisions

1. Use VHDL RTL as the implementation language.
2. Use GHDL as the required open-source analysis/elaboration/simulation tool.
3. Use GTKWave for offline inspection of GHDL-generated waveform files.
4. Use VS Code as the editor; an editor is not a simulator.
5. Use Git/GitHub for source, specifications, tests, and experiment evidence.
6. Use Python later for campaign orchestration and report aggregation; do not place operational fault-management logic in Python.
7. Target a conservative VHDL-2002-compatible subset initially. Use `ieee.std_logic_1164` and `ieee.numeric_std`; avoid proprietary packages and unsupported VHDL-2008-only constructs.
8. Inject faults at replica output interfaces in testbench code. Do not embed fault injection controls into synthesizable operational RTL.
9. No physical FPGA, timing, power, area, radiation, or certification claims.

## Consequences

- The project can be developed and tested without a physical board.
- Simulation results are limited to the RTL model and injected fault abstractions.
- Hardware-level effects such as configuration-memory upsets and partial reconfiguration are outside the initial scope.
- GHDL VHDL-2008 support is partial, which supports the conservative language-subset decision.
- ModelSim/Questa can be added as a secondary cross-simulator later, but is not required for the first implementation.

## Alternatives considered

- **ModelSim-only:** Rejected as the required baseline because the user does not currently have it installed and an open, reproducible command-line flow is preferable.
- **Python-only behavioural simulation:** Rejected because the project should demonstrate actual HDL/RTL design, not only a software model.
- **Immediate FPGA acquisition:** Rejected because hardware access is unavailable and is not necessary for the initial research question.
