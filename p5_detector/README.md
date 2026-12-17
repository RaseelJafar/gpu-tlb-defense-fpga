# Phase 5: the fused detector on the FPGA

**Proves:** the **Detect** step of the defence, the same fused detector the project used to score the Phase Two traces, runs in hardware with **0 differences** from the Python PoC on 10,276 decisions, and decides in 7.3 µs on average.
**Status:** simulation PASS · compiled · board confirmed over JTAG. Full write-up: [PHASE5_SUMMARY.md](PHASE5_SUMMARY.md).

```
fuse = 0.15·A + 0.20·B + 0.35·C + 0.30·H        alarm if fuse ≥ 0.3906
```

| Layer | Measures | Where |
|---|---|---|
| A provenance | Host metadata flag (0 or 1) | Run parameter |
| B macro anomaly | IsolationForest on host telemetry | Host value in ROM, one per round prefix |
| **C rhythm** | Spectral energy at the 20-round vGPU slice frequency and 2 harmonics | **FPGA:** 9 DFT bins + Parseval total + division |
| **H honeypot** | Mean fill of the 8 dark sets / 8 | **FPGA:** dark-set sum + division |
| **Fusion + alarm** | Weighted sum vs threshold | **FPGA** |

```mermaid
flowchart LR
    TT["trace table<br/>(42 traces)"] --> RR["row reduction<br/>S = Σ fills, D = Σ dark"]
    TROM["fill rows ROM<br/>(attack rows made on chip)"] --> RR
    RR --> RS["running sums<br/>ΣS, ΣS², Σ(−1)ⁿS, ΣD"]
    RS --> DFT["DFT bins<br/>(twiddle ROM)"] --> DIV["dividers<br/>C, H in Q24"]
    RS --> DIV
    BQ["B ROM"] --> FU["fuse + threshold"]
    DIV --> FU --> CK{"= golden score?<br/>= PoC alarm?"}
    GOLD["golden ROM"] --> CK
    CK --> CNT["16 counters + 168 run records"] --> OUT["HEX / JTAG 'P5'"]
```

## Inputs

42 traces from the Phase Two evaluation (benign v1, v2 and probe traces; attack traces; attack-fill traces), each run raw and steered, with A = 0 and A = 1: **168 runs, 10,276 round prefixes**. No attacker code is used: the attack rows (T = 8 in all 256 sets for every active round) are generated on chip, as Phase Two derived them.

## Files

| Path | What it is |
|---|---|
| `rtl/p5_core.v` | The detector datapath. [Module page](../docs/modules/p5_core.md) |
| `rtl/top_p5.v` | Board top: switches, LEDs, HEX, JTAG Sources & Probes (`P5`), 2-flop synchronisers |
| `rom/` | ROM images and expected counters. See [rom/README.md](rom/README.md) |
| `golden/` | Golden scores made by the PoC code, from which `rom/` is packed. See [golden/README.md](golden/README.md) |
| `tools/make_golden.py` | Runs the PoC's `detect/` code on every prefix → `golden/` |
| `tools/hwmodel.py` | Bit-exact Python model of the hardware datapath, including the fault switches |
| `tools/pack_p5.py` | `golden/` → `rom/`, and the expected counters for all 8 switch settings |
| `tools/parse_board.py` | Decodes `logs/board_results.txt` and compares it with `rom/expected*.{json,csv}` |
| `tb/tb_p5.v`, `run_p5.sh` | Icarus testbench: normal run, 168 per-run records, optional 7 fault modes |
| `p5_detector.qpf/.qsf/.sdc`, `compile_p5.bat` | Quartus project (67 pins), compile-only script |
| `board_run.bat`, `board_tests.tcl` | Upload, then run all 9 modes and read all 168 records over JTAG |
| `repeat_p19.bat`, `repeat_p19.tcl` | Diagnostic used to track down the clock-domain-crossing bug: one run, then 30 re-reads of the probes |
| `logs/` | Board readouts, compile log, testbench outputs. See [logs/README.md](logs/README.md) |

`run_p5.sh` reproduces the saved `logs/tb_faults.log` and `logs/tb_runs.csv` exactly.

## Run

**Simulate:** `sh run_p5.sh` (about 20 s), or `sh run_p5.sh +faults` for all 8 modes (about 2.5 minutes). Expected first line:

```
RESULT mode=0 10276 0 0 168 50 32 20 92 32 32 256 58780 4452888 894 367 2490603252
```

(the 16 counters in SW3:0 order; 2490603252 = `947396F4`).

**On the board, scripted:** double-click `board_run.bat`, then `python3 tools/parse_board.py logs/board_results.txt`.

**On the board, by hand:** upload `output_files/p5_detector.sof`, SW9..7 down, press KEY0 (89 ms), read with SW3:0:

| SW3:0 | Counter | Expected |
|---|---|---|
| 0 | prefixes scored | `002824` (10,276) |
| 1 | score ≠ golden | `000000` |
| 2 | alarm ≠ PoC | `000000` |
| 3 | runs | `0000A8` (168) |
| 4 | benign final alarms | `000032` (50) |
| 5 | attack final alarms | `000020` (32 / 32) |
| 6 | attack-fill final alarms | `000014` (20 / 32) |
| 7 | benign runs alarming at any prefix | `00005C` (92) |
| 8 | the same with a 60-round warm-up | `000020` (32) |
| 9 | attack latency sum | `000020` (1 round each) |
| A | attack-fill latency sum | `000100` (8 rounds each) |
| B | DFT bins | `00E59C` (58,780) |
| C | total cycles | `43F218` (4,452,888 = 89 ms) |
| D / E | slowest / average decision, cycles | `00037E` / `00016F` (894 / 367) |
| F | signature | `7396F4` (low 24 bits of `947396F4`) |

| Switch | Fault (negative control) | Score / alarm mismatches |
|---|---|---|
| SW7 | No mean removal | 2,326 / 0 |
| SW8 | Honeypot forced to 0 | 5,642 / 2,479, and 0 attacks caught |
| SW9 | Slice period 19 instead of 20 | 2,746 / 211 |

## Results

All 9 board modes and all 168 per-run records match the model. Attack flagged at round 1; decisions take 7.3 µs on average, 17.9 µs at most, about 30× faster than a Phase 4b round. 1,924 ALMs (6 %), 364 M10K (92 %), 23 DSP, setup slack +2.13 ns.

**Finding:** run after every round, Layer C alarms on every non-idle benign trace at round 8; a 60-round warm-up fixes this without slowing attack detection. See [docs/future-work.md](../docs/future-work.md).

**Note on the threshold constant:** the board runs used a bitstream whose threshold constant was 655,315,838 instead of the exact 655,317,811. No decision lies between the two, so no result changes. The RTL here has the corrected value; that build was compiled but not uploaded.
