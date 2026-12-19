# Local Development Setup (Ubuntu)

**Status:** Setup guide only. Installing tools does not start RTL implementation.

## 1. Required tools

- Git
- VS Code
- GHDL
- GTKWave
- Python 3 (later campaign-orchestration phase)
- GNU Make (later project test interface)

ModelSim, Vivado, an FPGA board, Yosys, and hardware toolchains are not required for the initial simulation-only work.

## 2. Check the machine

```bash
lsb_release -ds
uname -m
code --version
```

## 3. Install baseline packages

```bash
sudo apt update
sudo apt install -y git make ghdl gtkwave python3 python3-venv python3-pip unzip
```

Verify:

```bash
git --version
ghdl --version
python3 --version
make --version
command -v gtkwave
```

Launch GTKWave once from the application menu or by running `gtkwave` to confirm the GUI opens. A project waveform is not required for this toolchain check.

## 4. VS Code extension

Install **VSCode Modern VHDL Support**:

```bash
code --install-extension rjyoung.vscode-modern-vhdl-support
```

The extension is an editor aid, not a compiler or simulator. GHDL remains the authoritative local compile/simulation tool.

## 5. Apply the v0.2 specification package locally

Download `avionics-ft-specification-v0.2.zip` from the project conversation and extract it. The archive contains repository-relative paths for the revised documents and a revision report.

From the directory containing the extracted `avionics-ft-spec-v0.2` folder, inspect the files first. Then copy the revised files into your local repository checkout, preserving their relative paths. For example:

```bash
cp -a avionics-ft-spec-v0.2/. ~/Projects/avionics-fault-tolerance/
```

Review the resulting local diff before deciding whether to stage any changes. This guide does not instruct or perform GitHub push, pull, pull-request, or commit operations; those remain the repository owner's responsibility.

## 6. What not to do yet

- Do not create VHDL entities or testbenches until the v0.2 specifications are approved.
- Do not install ModelSim/Questa merely because it appeared in an earlier presentation.
- Do not add ARINC 653, HIL, partial reconfiguration, or hardware-specific code to the initial scope.
- Do not claim a build or verification pass; the repository currently contains specifications only.

After architecture approval, the next technical action is a small, disposable VHDL toolchain smoke test. It will verify GHDL analysis/elaboration/simulation and GTKWave waveform inspection independently before project RTL begins.
