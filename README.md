# GPU TLB side-channel defence on an FPGA (DE1-SoC)

**The FPGA prototype of the project "GPU Malware Detection and Prevention for AI Systems".**
This repository takes the defence that the project first built in Python and then in a GPU simulator, and builds it as real hardware on a Terasic DE1-SoC board (Intel Cyclone V FPGA). Every result on the board is checked, item by item, against the simulator's own code.

> **In one sentence:** we put a copy of a GPU's shared TLB on an FPGA, added our keyed set index, live re-keying with a flush, real page walks in DRAM and the fused attack detector, and showed that the hardware gives exactly the same answers as the simulator in **3,128,274 checks with 0 mismatches**. The later phases run it all from one design, run prevention and live detection together, round by round, on one chip, replay MGPUSim's own GEMM workload on the board, event for event, add MGPUSim's Prime+Probe attacker, whose view of the victim the board reproduces exactly, build the decoy with real TLB entries, and finally run all three parts of the defence together on one chip: fixed-count re-keying, a live two-channel detector and the decoy on alarm.

---

## Contents

- [Where this fits in the project](#where-this-fits-in-the-project)
- [What the FPGA work shows](#what-the-fpga-work-shows)
- [How every phase is verified](#how-every-phase-is-verified)
- [The phases at a glance](#the-phases-at-a-glance)
- [Try it](#try-it)
- [Repository map](#repository-map)
- [Documentation](#documentation)
- [Status and future work](#status-and-future-work)
- [Related repositories and reference](#related-repositories-and-reference)

---

## Where this fits in the project

The project studies a **cross-VM Prime+Probe attack on the shared last-level TLB** of a time-sliced virtual GPU (after Jin, Guo and Zhang, NDSS 2026) and proposes a three-part defence: **Detect → Deceive → Prevent**. It is evaluated on three vehicles of increasing fidelity, each one checked against the one before it:

```mermaid
flowchart LR
    L1["Behavioural model (BEH)<br/>Python model of the TLB<br/>(PoC-Graduation-Project)"]
    L2["Architectural model (ARCH)<br/>MGPUSim + Akita, Go<br/>(mgpusim, akita)"]
    L3["FPGA prototype (FPGA)<br/>Verilog on the DE1-SoC<br/>(this repository)"]
    L1 -- "detector, threshold 0.3906" --> L2
    L2 -- "golden data: keys, traces,<br/>TLB outcomes, detector inputs" --> L3
    L1 -- "detector code gives<br/>golden scores" --> L3
```

| Vehicle | Repository | What it gives this repository |
|---|---|---|
| Behavioural model, BEH (Python) | [sarimurad/PoC-Graduation-Project](https://github.com/sarimurad/PoC-Graduation-Project) | The fused detector (`detect/`) and its threshold 0.3906; Phase 5 uses its code to make the golden scores |
| Architectural model, ARCH (MGPUSim + Akita, Go) | [sarimurad/akita](https://github.com/sarimurad/akita), [sarimurad/mgpusim](https://github.com/sarimurad/mgpusim) | The keyed set index, the region TLB, re-key and flush. Go tests inside akita export the golden data for Phases 1 to 4b |
| FPGA prototype, FPGA (Verilog) | this repository | The same mechanisms as real hardware, with measured timing and cost |

New to the topic? Read [docs/background.md](docs/background.md) first. It explains TLBs, Prime+Probe and our defence in plain words.

## What the FPGA work shows

| Question | Answer measured on the board |
|---|---|
| Does the keyed set index give the right answer on real silicon? | Yes. 9,496 vectors, 0 errors, same signature as simulation (`4F6B`) |
| What does the keyed index cost in hardware? | +88 LUTs and a 216-bit key register: under 1 % of the FPGA, still 6.4× faster than the 50 MHz clock needs |
| Does our hardware TLB behave exactly like the simulator's TLB? | Yes. 256 sets × 8 ways, true LRU, 32,768 accesses, 0 mismatches with the published map and with the keyed map |
| Does the secret key slow down normal programs? | No. 19,590 hits keyed vs 19,583 published (+0.04 %) |
| Do re-keying and flushing behave like the simulator? | Yes, for k = off, 1, 2, 4, 8 and 16 rounds. One flush takes 514 cycles (10.3 µs) |
| How long is a real page walk? | **50 cycles = 1.0 µs** at 50 MHz on the board's SDRAM (max 56 with a refresh). MGPUSim assumes a fixed 100 cycles |
| What does re-keying cost when walks are timed? | +10.85 % run time at k = 16, up to +47.0 % at k = 1 (upper bound: no compute between accesses) |
| Can the fused detector run in hardware, exactly? | Yes. 10,276 decisions, 0 score and 0 alarm differences from the Python PoC. Attack flagged at round 1, 7.3 µs per decision on average |
| Do all the tests fit in one design? | Yes. Phase 6 runs the keyed index, the TLB with re-key, flush and page walks, and the detector from one bitstream: 374 of 397 memory blocks, timing met, every board value equal to akita and the PoC |
| Can prevention and detection run together, live? | Yes. Phase 7 re-keys every k rounds and scores each round's TLB fills as it ends: no false alarms, and with the current-round honeypot an attack is caught in the round it starts, 1.5 to 18.6 µs after that round ends; all 64 switch settings equal the model |
| Does the board agree with the simulator on a real GPU workload? | Yes. Phase 8 replays every last-level TLB event of MGPUSim's 1024³ GEMM for 8 values of k: every hit, set and flush, and every per-round, per-set fill count, equal MGPUSim's. 32 settings, 399,086 events, 0 mismatches |
| Does the board see what the attacker sees? | Yes. Phase 9 adds MGPUSim's Prime+Probe attacker with real TLB accesses. For 6 re-key rates its probe contention matrix equals MGPUSim's, and the share of the signal it can tie to the victim falls from 100 % to 82 % at k = 64 and 5.6 % at k = 1, as in MGPUSim |
| Does the decoy fool the attacker on real hardware? | Yes. Phase 10 installs the PoC's decoy as real TLB entries. The PoC's website classifier, attacking the board's probe matrices, falls from 92.8 % to 9.2 % accuracy (chance 4 %), as in the PoC; the decoy pushes out 0.2 % to 14.5 % of the victim's entries, a cost measured only on the board |
| Do detect, deceive and prevent work together on one chip? | Yes. Phase 11 re-keys every k rounds, scores both tenants live, and arms the decoy on the alarm, on MGPUSim's GEMM with the attacker. The attacker is caught in round 1 at every k; at k = 16 it keeps 23.7 % of the victim's real signal and 96.2 % of what it measures is fake. With no attack nothing ever alarms, so the decoy costs nothing. 36 board runs, 0 mismatches |
| Is each checker honest? | Yes. Phases 2 to 6 have fault switches (negative controls) that must, and do, produce mismatches. Phases 7 to 11 reuse the same TLB and detector, checked against the model in every round |

## How every phase is verified

The board never checks itself against numbers we typed. Each phase follows the same chain, so the hardware is compared with code it did not come from:

```mermaid
flowchart LR
    A["Simulator or PoC code<br/>(akita Go tests,<br/>PoC detect/)"] --> B["Golden data<br/>CSV"]
    B --> C["Pack to .hex<br/>(tools/*.py)"]
    C --> D["Icarus Verilog<br/>simulation<br/>(run_t*.sh)"]
    D --> E["Quartus compile<br/>pins checked against<br/>the .pin report"]
    E --> F["DE1-SoC board run<br/>(KEY0 or JTAG script)"]
    F --> G["Board counters<br/>vs golden totals"]
    G -. "fault switches<br/>must give mismatches" .-> F
```

More in [docs/verification.md](docs/verification.md).

## The phases at a glance

Each phase builds on the one before. Every folder is a self-contained Quartus project with its RTL, testbench, golden data, scripts, logs and a detailed summary.

| Phase | Folder | What it adds | Result (board unless noted) | FPGA use @ 50 MHz |
|---|---|---|---|---|
| 0 | [`t0_smoke/`](t0_smoke/) | Board bring-up: clock, keys, switches, LEDs, HEX | Works | 24 ALMs |
| 1 | [`p1_keyed_index/`](p1_keyed_index/) | Keyed GF(2) set index in Verilog | 9,496 vectors, 0 errors (simulation only) | — |
| 2 | [`p2_board_test/`](p2_board_test/) | Keyed index on silicon + cost of fixed / linear / affine index | 0 errors, signature `4F6B`; fault: 2,450 errors | 352 ALMs, 52 M10K |
| 3 | [`p3_tlb_replay/`](p3_tlb_replay/) | Full 256 × 8 region TLB with true LRU, replaying a two-tenant trace | 32,768 accesses, 0 mismatches (published and keyed) | 850 ALMs, 174 M10K |
| 4 | [`p4_rekey_flush/`](p4_rekey_flush/) | Re-key every k rounds + FlushPID of the victim | 0 mismatches for every k; no-flush fault caught | 1,581 ALMs, 266 M10K |
| 4b | [`p4b_walk_timing/`](p4b_walk_timing/) | Real 4-level page walks in SDRAM; TLB stalls on a miss; JTAG readout | Walk = 50 cycles; +10.85 % at k = 16 | 2,202 ALMs, 266 M10K |
| 5 | [`p5_detector/`](p5_detector/) | The fused detector (rhythm DFT + honeypot + fusion) on chip | 10,276 decisions, 0 differences | 1,924 ALMs, 364 M10K, 23 DSP |
| 6 | [`p6_demo/`](p6_demo/) | Phases 2, 4b and a trimmed Phase 5 in one design, chosen with a button | All three tests match akita and the PoC; 0 differences | 4,448 ALMs, 374 M10K, 23 DSP |
| 7 | [`p7_live_loop/`](p7_live_loop/) | Live loop: re-key + flush every k rounds, and the detector scoring each round's real TLB fills | 64 settings × 96 rounds, 0 mismatches; 0 false alarms; k = 16 costs +26.9 % | 2,988 ALMs, 221 M10K, 23 DSP |
| 8 | [`p8_gemm_replay/`](p8_gemm_replay/) | MGPUSim's real GEMM TLB events replayed in GPU time through the same hardware, exact for each k | 32 settings in 4 builds, 0 mismatches; every fill matrix equals MGPUSim's | 3,126 ALMs, 346 M10K, 23 DSP (largest build) |
| 9 | [`p9a_attacker_replay/`](p9a_attacker_replay/), [`p9b_attacker_k16/`](p9b_attacker_k16/), [`p9c_attacker_k8/`](p9c_attacker_k8/) | MGPUSim's Prime+Probe attacker on the chip: prime, victim events, probe, every round | 12 settings in 3 builds, 0 mismatches; probe and fill matrices identical to MGPUSim's for 6 values of k | 3,375 ALMs, 388 M10K, 23 DSP (largest build) |
| 10 | [`p10_decoy/`](p10_decoy/) | The decoy (Deceive) with real TLB entries: victim, attacker and hypervisor decoy share the TLB | 9 settings, 4,340 fingerprints, 0 mismatches; attacker accuracy as in the PoC | 1,631 ALMs, 292 M10K |
| 11 | [`p11a_rekey_static_k64_k32_k1/`](p11a_rekey_static_k64_k32_k1/) and 11b to 11e | The full defence on one chip: re-key every k rounds, two-channel live detector, decoy on alarm, with MGPUSim's GEMM and attacker | 36 runs in 5 builds, 0 mismatches; detected in round 1 at every k; no false alarm | up to 4,106 ALMs and 390 M10K, 23 DSP |
| 12 | [`p12_demo_flash/`](p12_demo_flash/) | The final demo: build 11b (k = 16) in the board's flash, started at power-on and run with switches, buttons and the HEX displays only | Same bitstream as build 11b (`ALL MATCH`); flash image made, 0 errors; not yet programmed on the board | as build 11b |

All numbers with their sources: [docs/results.md](docs/results.md).

```mermaid
flowchart TB
    P0["Phase 0<br/>smoke test"] --> P1["Phase 1<br/>keyed_index.v<br/>(simulation)"]
    P1 --> P2["Phase 2<br/>keyed index on the board<br/>+ cost table"]
    P2 --> P3["Phase 3<br/>+ tlb_region.v<br/>(full TLB, true LRU)"]
    P3 --> P4["Phase 4<br/>+ re-key every k rounds<br/>+ FlushPID"]
    P4 --> P4b["Phase 4b<br/>+ sdram_ctrl.v, pt_walker.v<br/>(timed page walks)"]
    P2 -.-> P5["Phase 5<br/>p5_core.v<br/>(fused detector)"]
    P2 --> P6["Phase 6<br/>one demo design:<br/>tests 2, 4b and 5"]
    P4b --> P6
    P5 --> P6
    P4b --> P7["Phase 7<br/>live loop: prevent every k rounds<br/>+ live_det.v on real TLB fills"]
    P5 --> P7
    P7 --> P8["Phase 8<br/>MGPUSim's GEMM events<br/>replayed exactly"]
    P8 --> P9["Phase 9<br/>+ MGPUSim's Prime+Probe<br/>attacker on the chip"]
    P9 --> P10["Phase 10<br/>the decoy with<br/>real TLB entries"]
    P9 --> P11["Phase 11<br/>detect, deceive and prevent<br/>together on one chip"]
    P10 --> P11
    P11 --> P12["Phase 12<br/>the full defence<br/>in flash (demo)"]
```

## Try it

You can check the hardware three ways. The first needs no board.

### 1. Simulate (any Linux, macOS or WSL; no board)

Needs [Icarus Verilog](https://steveicarus.github.io/iverilog/) (checked with version 12, `sudo apt install iverilog`) and Python 3.

```sh
cd p1_keyed_index  && bash run_t1.sh   # < 1 s    -> "T1: 9496 vectors, 16 keys, 0 errors -> PASS"
cd ../p2_board_test && sh run_t2.sh    # < 1 s    -> "T2-sim: PASS ... sig=4f6b"
cd ../p3_tlb_replay && sh run_t4.sh    # ~25 s    -> "T4-sim: PASS"
cd ../p4_rekey_flush && sh run_t5.sh   # ~1 min   -> "T5-sim: PASS" (6 values of k, 0 mismatches each)
cd ../p4b_walk_timing && sh run_t6.sh  # ~2.5 min -> "T6-sim: PASS" (with an SDRAM chip model)
cd ../p5_detector && sh run_p5.sh      # ~20 s    -> "RESULT mode=0 10276 0 0 168 ..."
cd ../p6_demo && sh run_sim.sh +t2     # < 1 s    -> "T-P6 sim: PASS (0 failures)" (+t4b ~3 min, +t5 ~2.5 min)
cd ../p7_live_loop && sh run_sim.sh +cfgs=37   # ~1 min -> "RESULT cfg=37 mism=0 rounds=96 ... pass=1"
cd ../p8_gemm_replay && sh run_sim.sh +cfgs=1,11  # ~1 min -> "RESULT cfg=1 mism=0 rounds=75 walks=2104 ... pass=1"
cd ../p9a_attacker_replay && sh run_sim.sh +cfgs=0  # ~2 min -> "RESULT cfg=0 mism=0 rounds=79 walks=50009 probe=427 ... pass=1"
cd ../p10_decoy && sh run_sim.sh +cfgs=4            # ~5 min -> "RESULT cfg=4 mism=0 obs=480 ptot=245091 ... pass=1"
cd ../p11b_rekey_k16 && sh run_sim.sh +cfgs=11      # ~3 min -> "RESULT cfg=11 mism=0 rounds=80 walks=49357 probe=428 ... pass=1"
```

All twelve reproduce the saved logs with Icarus Verilog 12. Times are from a 4-core Linux machine.

Each phase README says what the output should be.

### 2. Compile (Windows, Quartus Prime Lite)

Install **Quartus Prime Lite 25.1std** with Cyclone V support. Open the phase's `.qpf` in Quartus and run *Compile Design*, or double-click its `compile_*.bat`.

> The `.bat` scripts expect Quartus at `C:\altera_lite\25.1std\quartus\bin64`. Change the path at the top of the script if yours is elsewhere. The scripts only compile; they never program the board.

### 3. Run on a DE1-SoC

1. Connect the USB-Blaster II cable and the 12 V supply, and switch the board on.
2. Quartus → *Tools → Programmer* → *Hardware Setup* = `DE-SoC [USB-1]` → *Auto Detect* → pick **5CSEMA5** → *Change File* → `output_files/<project>.sof` → tick *Program/Configure* → *Start*.
3. Press **KEY0**. Read the counters on the HEX displays, choosing which one with the switches.

Phases 4b and 5 can also run and read every counter over the USB cable with `board_run.bat`, and Phases 6 to 10 with `run_tests_p6.bat` to `run_tests_p11.bat`. See [docs/de1-soc/](docs/de1-soc/) for the board, why we chose it, and how to run each design.

## Repository map

```
.
├── README.md                 you are here
├── docs/                     explanations, split by reader (start at docs/README.md)
│   ├── de1-soc/              the board: what it is, why we chose it, how to run the designs
│   └── modules/              one page per Verilog module: ports, parameters, behaviour
├── t0_smoke/                 Phase 0: board bring-up
├── p1_keyed_index/           Phase 1: keyed set index, simulation
├── p2_board_test/            Phase 2: keyed index on the board + cost table (cost/)
├── p3_tlb_replay/            Phase 3: full region TLB, trace replay
├── p4_rekey_flush/           Phase 4: live re-key + FlushPID
├── p4b_walk_timing/          Phase 4b: page walks timed on SDRAM, JTAG readout
├── p5_detector/              Phase 5: fused detector on chip (golden/ = PoC-made inputs)
├── p6_demo/                  Phase 6: one demo design with tests 2, 4b and 5
├── p7_live_loop/             Phase 7: prevention and live detection on one chip
├── p8_gemm_replay/           Phase 8: MGPUSim's GEMM replayed on the board (builds A to D)
├── p9a_attacker_replay/      Phase 9: MGPUSim's attacker on the chip (k off, 64, 32, 1; describes the phase)
├── p9b_attacker_k16/         Phase 9: the same at k = 16
├── p9c_attacker_k8/          Phase 9: the same at k = 8
├── p10_decoy/                Phase 10: the decoy (deception) with real TLB entries
├── p11a_rekey_static_k64_k32_k1/  Phase 11: the full defence on one chip (k off, 64, 32, 1; describes the phase)
├── p11b_rekey_k16/           Phase 11: the same at k = 16
├── p11c_rekey_k8/            Phase 11: attack at k = 8, benign at k = 32
├── p11d_rekey_k1_benign/     Phase 11: benign at k = 1
├── p11e_rekey_k8_benign/     Phase 11: benign at k = 8
└── p12_demo_flash/           Phase 12: build 11b as a flash image for a stand-alone demo
```

Inside every phase folder the layout is the same:

| Item | What it holds |
|---|---|
| `README.md` | What the phase proves, how to run it, what to expect |
| `PHASE*_SUMMARY.md` | The full write-up of the phase, with every result and a short Arabic summary |
| `rtl/` | Synthesisable Verilog |
| `tb/` | Icarus Verilog testbenches (and the SDRAM model in 4b) |
| `vectors/` or `rom/` | Golden data packed as `.hex` for `$readmemh`, plus the source CSVs |
| `tools/` | Go tests that export golden data from akita, and Python packers |
| `*.qpf`, `*.qsf`, `*.sdc` | Quartus project, pin assignments, timing constraints |
| `run_t*.sh`, `run_p5.sh`, `run_sim.sh` | Simulation script |
| `compile_*.bat`, `board_run.bat`, `run_tests_p6.bat` to `run_tests_p11.bat`, `*.tcl` | Windows compile, upload and JTAG test scripts |
| `logs/`, `t*_result.log` | Compile logs, simulation output and board readouts kept as evidence |

## Documentation

| If you want to… | Read |
|---|---|
| Understand the problem and the idea, with no background | [docs/background.md](docs/background.md), then [docs/glossary.md](docs/glossary.md) |
| See the results | [docs/results.md](docs/results.md) |
| Know why the results can be trusted | [docs/verification.md](docs/verification.md) |
| Learn about the board, or run the designs on one | [docs/de1-soc/](docs/de1-soc/) |
| Read or change the Verilog | [docs/architecture.md](docs/architecture.md) and [docs/modules/](docs/modules/) |
| Regenerate the test data from the simulator | [docs/golden-data.md](docs/golden-data.md) |
| Build on this work | [docs/future-work.md](docs/future-work.md) and [docs/bugs-and-lessons.md](docs/bugs-and-lessons.md) |

## Status and future work

Phases 0 to 11 are complete and confirmed on the board. Phase 12 puts build 11b in a flash image (`.jic`) for a stand-alone demo; writing it to the flash and testing the power-on start on the board are still to be done. Possible next steps:

- **Adaptive attacker:** Phase 9's attacker keeps its eviction sets on the published key, as in MGPUSim; an attacker that rebuilds its sets after each re-key is the next test. k = 4 and k = 2 need new MGPUSim recordings.
- **Late-starting attack:** in Phase 11 the attacker is present from round 1, so detection in round 1 is by construction; a recording where the attack starts later would measure the real detection delay.
- **Detector in software:** run the detector on the board's ARM cores and generate keys at run time.

Details: [docs/future-work.md](docs/future-work.md).

**Main limitations** (each is explained in its phase summary): the Phase 3 to 7 traces are synthetic two-tenant workloads replayed back to back with no compute between accesses, so the slowdown is an upper bound; Phase 8 uses MGPUSim's real GEMM events in GPU time, but every page walk still stalls the replay, so its slowdown is also an upper bound for the board's memory, not a GPU prediction; the attacker is modelled at translation level, as in the simulator (in Phase 9 it makes real TLB accesses, but reads residency, not timing); Layers A and B of the detector come from host data in ROM; designs are loaded as volatile `.sof` files (the Phase 12 flash image is made but not yet tested on the board); the Phase 6 detector runs a trimmed set of 13 of the 42 traces; in Phases 5 to 9 the attacker's footprint that the detector scores is generated ("all sets full") rather than counted from real TLB accesses (Phase 11 counts it on chip); Phase 8's what-if mode is only a lower bound on walks when k is on.

## Related repositories and reference

- Behavioural model (BEH), Python: [PoC-Graduation-Project](https://github.com/sarimurad/PoC-Graduation-Project)
- Architectural model (ARCH), MGPUSim + Akita: [akita](https://github.com/sarimurad/akita) and [mgpusim](https://github.com/sarimurad/mgpusim). The golden data for Phases 1 to 4b comes from akita branch `phaseTwo` (commit `7f882e0d`); see [docs/golden-data.md](docs/golden-data.md).
- Reference attack: Jin, Guo and Zhang, *Exploiting TLBs in Virtualized GPUs for Cross-VM Side-Channel Attacks*, NDSS 2026.
