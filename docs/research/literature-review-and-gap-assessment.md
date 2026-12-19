# Literature Review and Research-Gap Assessment

**Document ID:** LIT-AVFT-001  
**Version:** 0.1 — initial targeted review  
**Review date:** 2026-12-19  
**Status:** Preliminary; not an exhaustive systematic review

## 1. Research question

What can be credibly contributed by a simulation-first, VHDL-based implementation and reproducible evaluation of configurable redundancy management for an avionics-inspired workload, given that TMR, TMR-plus-spare, fault injection, dynamic recovery, and TMR-based FDIR already exist?

## 2. Reference architecture: Nöldeke, Lukić and Durak (2024)

**Title:** FPGA-Based Fault Tolerance Framework for Avionics Systems.  
**Venue:** 43rd AIAA DATC/IEEE Digital Avionics Systems Conference (DASC 2024).  
**DOI:** https://doi.org/10.1109/DASC62030.2024.10749033

The paper proposes a configurable FPGA-based redundancy-management framework. Its process accepts avionics architecture and safety/reliability information, generates YAML configuration, and assembles a redundancy-management system from generic FPGA building blocks. It categorises building blocks as interface, processing, management, and utility. Patterns cover consensus, replication/dissimilarity, computational redundancy/reconfiguration, and interface redundancy/CRC.

**Implication:** Configuration-driven redundancy management and reusable FPGA building blocks are already explicit in the reference. We cannot claim these ideas as new. Our implementation is a limited, openly documented simulation model inspired by selected concepts, not a reproduction of the DLR framework.

## 3. Relevant literature

### 3.1 Oberschulte, Marten and Blume (2026)

**Title:** Quantitative Evaluation of Fault Detection Strategies in FPGAs for Space Applications.  
**Venue:** International Journal of Parallel Programming, 54, article 10 (published 16 May 2026).  
**DOI:** https://doi.org/10.1007/s10766-026-00827-5  
**Open access:** https://link.springer.com/article/10.1007/s10766-026-00827-5

The paper describes fault mitigation for a COTS-FPGA communication network in the BECCAL space experiment. It compares redundancy approaches and uses a redundant integrity checker. It evaluates fault injection into data and configuration registers in simulation and on hardware. The reported design uses DMR for the switch fabric and TMR protection for the integrity checker to avoid silent data corruption under its stated design assumptions.

**Implication:** A recent study already combines RTL-level redundancy, integrity checking, simulation fault injection, and physical FPGA injection. Our project must not claim that combining VHDL, TMR, and fault injection is novel. We instead need a sharply bounded simulation-only comparative question and a reproducible open experiment artifact.

### 3.2 Bozzano, Cimatti, Fall and Tonetta (2026)

**Title:** Formal Analysis of a Fault-Tolerant Extension of the ROSACE Flight Controller.  
**Venue:** EPTCS 457, FMAS 2026, pp. 54–71.  
**DOI:** https://doi.org/10.4204/EPTCS.457.5  
**Preprint:** https://arxiv.org/abs/2611.22394

This work extends the ROSACE avionics flight-controller benchmark with an FDIR component based on TMR. It models sensor noise and sensor failures, automatically injects faults, generates scenarios based on coverage criteria, and formally analyses safety/performance properties through a simulation-based workflow using COMPASTA/VIVAS and Simulink models.

**Implication:** TMR-based avionics FDIR, automated fault injection, and simulation/formal verification are already combined in a recent study. Our proposed distinction must not be “we add TMR and fault injection.” The different technical focus is an RTL/VHDL implementation with a four-replica triplex-plus-warm-standby lifecycle, guarded standby qualification, and a transparent comparison of static TMR and recovery-enabled policies. Whether this is sufficiently differentiated remains open.

### 3.3 Entrena et al. (2023)

**Title:** Formal Verification of Fault-Tolerant Hardware Designs.  
**Venue:** IEEE Access, October 2023, pp. 116127–116140.  
**DOI:** https://doi.org/10.1109/ACCESS.2023.3325616  
**Research record:** https://researchportal.uc3m.es/display/act565217

The work presents a formal verification method intended to show that fault-tolerance techniques prevent fault propagation and preserve functional equivalence to the original circuit. It discusses techniques including TMR, duplication with comparison, safe finite-state machines, and Hamming encoding.

**Implication:** Simulation-only test vectors do not establish exhaustive correctness. Our initial verification must use explicit properties/assertions and directed campaigns; formal verification is a possible later extension, not a claim we make from ordinary GHDL simulations.

### 3.4 Ruano et al. (2021)

**Title:** Fault Injection Emulation for Systems in FPGAs: Tools, Techniques and Methodology, a Tutorial.  
**Venue:** Sensors, 21(4), 1392 (17 February 2021).  
**DOI:** https://doi.org/10.3390/s21041392  
**Open access:** https://www.mdpi.com/1424-8220/21/4/1392

The tutorial distinguishes software/simulation fault injection from FPGA emulation. Its emulation workflow uses actual FPGA hardware and configuration-memory error injection; this is materially different from fault injection at an RTL signal/interface boundary.

**Implication:** We must label our approach accurately as RTL simulation fault injection. We must not describe it as FPGA fault-injection emulation, configuration-memory SEU testing, or radiation testing.

### 3.5 Nguyen et al. (2018)

**Title:** Reconfiguration Control Networks for FPGA-based TMR Systems with Modular Error Recovery.  
**Venue:** Microprocessors and Microsystems, July 2018, pp. 86–95.  
**DOI:** https://doi.org/10.1016/j.micpro.2018.04.006

The work studies networks that collect TMR voter error reports and trigger recovery from FPGA configuration-memory errors. It compares network topology trade-offs and notes that the recovery-control network itself affects system reliability; module-based recovery can be less reliable than scrubbing unless its control network is also protected.

**Implication:** Recovery controllers and their control paths cannot simply be assumed fault-free in a complete safety argument. Our first prototype explicitly treats the voter and Management Unit as trusted baseline components and reports this as a limitation.

### 3.6 Lukić et al. (2023)

**Title:** State-of-the-Art Technologies for Integrated Modular Avionics and the Way Ahead.  
**Venue:** 42nd IEEE/AIAA DASC 2023.  
**DOI:** https://doi.org/10.1109/DASC58513.2023.10311229  
**DLR record:** https://elib.dlr.de/199156/

The paper surveys IMA and emerging adaptive/integrated avionics computing platforms, including ARINC 653-compliant IMA technologies and future architecture directions.

**Implication:** Useful avionics context, but our first RTL model does not implement an IMA platform, ARINC 653 partitioning, or avionics network protocol.

### 3.7 Flad et al. (2026) — survey preprint

**Title:** A Comprehensive Survey of Redundancy Systems with a Focus on Triple Modular Redundancy (TMR).  
**Preprint:** https://arxiv.org/abs/2603.14411

The survey proposes a taxonomy covering spatial, temporal, and mixed redundancy and discusses voter architectures, adaptive approaches, and unresolved issues. It is a useful discovery and taxonomy source, but should be treated as a preprint rather than as a peer-reviewed final authority unless a later publication is confirmed.

**Implication:** Use a consistent taxonomy in our literature review and avoid treating “TMR” as one undifferentiated architecture.


### 3.8 TMR with spares: established architecture (2020 / 2022)

**Title:** Active Redundant Hardware Architecture for Increased Reliability in FPGA-Based Nuclear Reactors Critical Systems.  
**Conference version:** IEEE DSD 2020.  
**DOI:** https://doi.org/10.1109/DSD51259.2020.00100  
**Extended journal version:** https://www.sciencedirect.com/science/article/abs/pii/S0141933122000564

This work explicitly studies TMR with spare modules. It describes replacing failed modules in a triplex system and a controller adaptable between TMR with one spare and TMR with two spares. The extended work includes an FPGA implementation and a harsh-environment experimental case study.

**Implication:** Our three-active-plus-one-spare topology is established prior art. Neither “TMR with a spare” nor “adaptive spare count” is an acceptable novelty claim. This architecture is retained as a practical baseline for a controlled comparison only.

### 3.9 ROSACE benchmark background (2014)

**Title:** The ROSACE Case Study: From Simulink Specification to Multi/Many-Core Execution.  
**Venue:** IEEE RTAS 2014.  
**DOI:** https://doi.org/10.1109/RTAS.2014.6926012

ROSACE is an open avionics/control-engineering benchmark for a longitudinal flight controller. The 2026 ROSACE FDIR study uses it to examine system-level functional/performance requirements under sensor faults.

**Implication:** ROSACE may be a future workload if the project evolves toward system-level controller evaluation. It is not part of the initial RTL scope: implementing its control law would significantly increase complexity and introduce continuous-time/control-performance concerns.

## 4. Synthesis and novelty discipline

The following are established and must not be presented as novel individually:

- TMR and majority voting;
- a triplex system with a standby spare;
- fault injection in simulation;
- mismatch detection and channel isolation;
- recovery/reconfiguration after faults;
- YAML/configuration-driven design patterns;
- TMR-based FDIR for avionics;
- automated scenario generation and formal verification workflows.

### Candidate contribution (provisional)

A reproducible open RTL/VHDL experiment artifact that:

1. models a declared triplex-plus-warm-standby replica lifecycle;
2. distinguishes transient disagreement from persistent outlier diagnosis using a configurable persistence threshold;
3. uses a guarded Q-consecutive-sample qualification rule before promoting a shadow standby;
4. exposes static TMR, diagnosis-only, and guarded-recovery configurations;
5. executes the same controlled fault campaigns across comparable configurations; and
6. reports output correctness, false isolation, diagnosis/isolation latency, degraded service duration, promotion latency, and unsafe-valid output count with replayable configurations and seeds.

This is a candidate engineering contribution and research artifact, not yet a proven algorithmic novelty claim. A broader search is required for prior work on temporal diagnosis filters, hot/warm spare admission, requalification, and TMR spare architectures.

## 5. Proposed research questions

- **RQ1:** Under the declared single-replica fault model, how do static TMR, diagnosis-only TMR, and guarded warm-standby recovery differ in output correctness and service availability?
- **RQ2:** How does the mismatch persistence threshold trade false isolation against detection/isolation latency for transient and persistent faults?
- **RQ3:** How does the standby qualification window trade promotion latency against erroneous standby admission?
- **RQ4:** Which fault classes remain undetected or uncontained because of the voter, management controller, or common-mode assumptions?

## 6. Search method and preliminary search boundary

This is a targeted search, not a systematic review. The initial search used combinations of: `FPGA TMR fault detection`, `TMR with spare`, `TMR module recovery`, `avionics FDIR TMR`, `simulation fault injection VHDL`, `formal verification fault-tolerant hardware`, `standby qualification`, and `redundancy management configuration`. Sources screened included IEEE/IEEE conference records, SpringerLink, ScienceDirect/Elsevier, MDPI Sensors, institutional repositories, EPTCS proceedings, and arXiv. The review prioritised peer-reviewed papers and publisher/institutional records; preprints are identified as such.

The search confirms that the 3+1 topology is established. It also confirms that simulation-based FDIR, automatic fault injection, and formal analysis have been combined in recent avionics work. The remaining possible differentiator is therefore modest and must be tested against closely related prior work on diagnosis debounce, hot/warm spare qualification, and reproducible parameter sweeps.

## 7. Evidence still required before claiming novelty

- Search IEEE Xplore, Scopus/Web of Science through institutional access, ACM DL, SpringerLink, ScienceDirect, and relevant proceedings for combinations of TMR + spare + requalification/health window/diagnosis debounce.
- Inspect references/citations of the 2024 DLR paper, 2026 BECCAL paper, 2026 ROSACE FDIR paper, and 2018 recovery-network paper.
- Search for open-source RTL projects/frameworks that expose repeatable fault campaigns and quantitative comparison of static TMR versus guarded standby promotion.
- Record search strings, date, databases, inclusion/exclusion criteria, and screened-paper decisions.
- Compare exact fault assumptions, system models, metrics, and implementation layer—not only titles/abstracts.

## 8. Preliminary conclusion

The area is active and the high-level concepts are not novel. The proposed project remains worthwhile as a carefully scoped, reproducible RTL engineering artifact. A publication-level novelty claim should be withheld until the exact guarded admission policy and campaign methodology have been compared against prior work in depth.
