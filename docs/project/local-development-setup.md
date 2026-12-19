# Local Development Setup (Ubuntu)

**Status:** Setup guide only. Installing tools does not start RTL implementation.

## 1. Required tools

- Git
- VS Code
- GHDL
- GTKWave
- Python 3 (used in a later experiment-orchestration phase)
- GNU Make (for the later project test interface)

ModelSim, Vivado, an FPGA board, Yosys, and hardware toolchains are not required for the initial simulation-only work.

## 2. Check the machine

```bash
lsb_release -ds
uname -m
code --version
```

Record the Ubuntu release and architecture in the repository's environment notes once the repository is created.

## 3. Install the baseline packages

```bash
sudo apt update
sudo apt install -y git make ghdl gtkwave python3 python3-venv python3-pip unzip
```

Use the Ubuntu repository package first; do not add third-party PPAs or install nightly builds at this stage. Record the actual versions available on the laptop.

Verify:

```bash
git --version
ghdl --version
python3 --version
make --version
command -v gtkwave
```

Start GTKWave from the application menu or run `gtkwave` once to confirm the GUI opens. No waveform needs to be generated yet.

## 4. VS Code extension

Install **VSCode Modern VHDL Support** for VHDL syntax highlighting and snippets:

```bash
code --install-extension rjyoung.vscode-modern-vhdl-support
```

The extension provides VHDL syntax highlighting through the 2008 standard; it is an editor aid, not a compiler or simulator. GHDL remains the authoritative local compile/simulation tool. A VHDL language server can be considered later, after its executable and project library mapping are configured.

## 5. Create the GitHub repository

Recommended values:

- **Repository name:** `avionics-fault-tolerance`
- **Description:** `Simulation-first VHDL prototype and reproducible fault-injection evaluation for avionics-inspired redundancy management.`
- **Visibility:** Public, if comfortable publishing the project and specifications.
- **Initialisation:** Create an empty repository; do not pre-add README, `.gitignore`, or licence because these are included or deliberately handled in the project files.
- **License:** Decide before the first public code release. MIT is a simple option for original project code; cite the research papers and do not copy their copyrighted text/code.

Do not add the IEEE paper PDF to the public repository unless its licence explicitly permits redistribution. Keep citations/DOIs in the bibliography instead.

## 6. Clone and add the specification baseline

After downloading `avionics-ft-specification-baseline.zip` from the project conversation:

```bash
mkdir -p ~/Projects
cd ~/Downloads
unzip avionics-ft-specification-baseline.zip

git clone https://github.com/YOUR_GITHUB_USERNAME/avionics-fault-tolerance.git \
  ~/Projects/avionics-fault-tolerance

cp -a ~/Downloads/avionics-ft-spec/. \
  ~/Projects/avionics-fault-tolerance/

cd ~/Projects/avionics-fault-tolerance
code .
```

Replace `YOUR_GITHUB_USERNAME` with the GitHub account that owns the repository. Authenticate through Git's normal HTTPS credential flow when prompted.

Review the files, then make the documentation-only baseline commit:

```bash
git status --short
git add README.md CONTRIBUTING.md .gitignore docs .vscode
git commit -m "docs: establish architecture and verification baseline"
git push -u origin main
```

If the repository was created with an initial commit by mistake, do not force-push. Reconcile the remote history first.

## 7. What not to do yet

- Do not create VHDL entities or testbenches yet.
- Do not install ModelSim/Questa merely because it appeared in the old presentation.
- Do not add AI, ARINC 653, HIL, partial reconfiguration, or hardware-specific code.
- Do not claim a build or verification pass; the repository at this stage contains specifications only.

The next technical action after architecture approval will be a toolchain smoke test with a deliberately tiny, disposable VHDL example. That example will verify GHDL and GTKWave independently before project RTL begins.
