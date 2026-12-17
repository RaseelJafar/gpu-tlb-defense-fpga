# Phase 5 — The Phase Two detector running on the FPGA

**Project:** GPU Malware Detection and Prevention for AI Systems
**Board:** Terasic DE1-SoC (Cyclone V 5CSEMA5F31C6), 50 MHz

## 1. What this phase does

Phases 2–4b put the *victim side* on the chip: the keyed TLB index, the region TLB, the live
re-key with flush, and real page walks on SDRAM. Phase 5 puts the **Detect** step on the chip:
the same fused detector that Phase Two (Board 3a) used to score the traces.

The detector gives every round prefix a score:

```
fuse = 0.15·A + 0.20·B + 0.35·C + 0.30·H        alarm if fuse ≥ 0.3906 (the PoC threshold)
```

| Layer | What it measures | Where it is computed in Phase 5 |
|---|---|---|
| A — provenance | flag from host metadata (0 or 1) | host flag, a run parameter |
| B — macro anomaly | IsolationForest on host telemetry | host value, one ROM entry per round prefix |
| **C — rhythm** | share of the timeline's spectral energy at the vGPU slice frequency (period 20 rounds) and 2 harmonics, ±1 bin | **FPGA**: 9 DFT bins + Parseval total + division |
| **H — honeypot** | mean fill of the 8 dark sets / 8 | **FPGA**: per-row dark-set sum + division |
| **Fusion + alarm** | weighted sum vs threshold, first alarm round | **FPGA** |

A and B stay on the host, as they did in Phase Two: they come from host telemetry, not from the
TLB. C, H and the decision are the hardware-relevant parts.

**No attacker code is used.** In Phase Two the attack input was already derived (T = 8 in all
256 sets for every active round), and the board generates exactly that row on chip. The benign
inputs are the recorded victim-fill matrices.

## 2. Inputs (the exact Board 3a inputs)

| Group | Traces | Rounds | Source |
|---|---|---|---|
| benign v1 (linear key, 1 repeat) | 8 | 1–12 | `live-rekey/v1-linear-repeat1/*_matrix.csv` |
| benign v2 (affine key, 8 repeats) | 9 | 1–79 | `live-rekey/v2-affine-repeat8/*_matrix.csv` |
| benign probe (victim fills) | 9 | 1–81 | `live-rekey-probe/*_victim_fills.csv` |
| attack (access, T = 8) | 8 | 75–79 | generated on chip from `*_summary.json` active rounds |
| attack-fills (sensitivity) | 8 | 78–81 | `live-rekey-probe/*_matrix.csv` |

Each trace runs in 2 views (raw, steered = dark sets zeroed for benign) × 2 A values
→ **168 runs, 10,276 round prefixes**. Fills are capped at 8, as in the PoC.

## 3. How the hardware computes it

For each prefix of N rounds:

1. **Row reduction:** read the 256 fills of round N (64 words × 4 cells), giving
   S = Σ fills and D = Σ dark-set fills.
2. **Running sums:** Σ S, Σ S², the alternating sum Σ(−1)ⁿS, and Σ D.
3. **Total spectral energy** (Parseval, integers only):
   `2·total·N² = N·ΣS² − (ΣS)² (+ (alternating)² if N is even)`.
4. **For each of up to 9 bins:** a DFT over the mean-removed timeline `x = N·S[n] − ΣS`, using a
   twiddle table with exact angles 2πm/N for every N from 8 to 128 (8,228 entries, 2¹⁷ amplitude).
   The bin centre is `round(N·h/20)` with ties to even, like Python.
5. **C** = min(1, energy/total) in Q24, by a 24-step restoring divider.
   **H** = ΣD / (64·N) in Q24, by a 32-step divider.
6. **Score** = 15·A + 20·B + 35·C + 30·H (in units of 2⁻²⁴), compared with ⌈100·thr·2²⁴⌉.

Precision check: the integer score never differs from the PoC's floating-point fuse by more than
**1.9 × 10⁻⁶**. The closest benign prefix is 2.0 × 10⁻⁵ from the threshold, so the margin is 10×.
(First attempts with a 4K phase table and Q16 gave 35, then 4, prefix decisions different from
the PoC. Exact twiddles, integer mean removal and Q24 brought this to 0.)

On-chip checking: every prefix score is compared with the golden score, and every alarm with the
**PoC's own alarm bit** (computed by `detect/fusion.py`). Mismatches are counted.

## 4. Simulation results (Icarus, before upload)

| Counter (HEX code) | Meaning | Expected = simulated |
|---|---|---|
| 0 | prefixes scored | 10,276 (`002824`) |
| 1 | score ≠ golden | **0** |
| 2 | alarm ≠ PoC | **0** |
| 3 | runs | 168 (`0000A8`) |
| 4 | benign final alarms (all views, A = 0/1) | 50 (`000032`) |
| 5 | attack final alarms | 32 / 32 (`000020`) |
| 6 | attack-fills final alarms | 20 / 32 (`000014`) |
| 7 | benign runs with an alarm at any prefix | 92 (`00005C`) |
| 8 | the same with a 60-round rhythm warm-up | 32 (`000020`), all A = 1 |
| 9 | attack latency sum (rounds) | 32 → **1 round** each (`000020`) |
| A | attack-fills latency sum | 256 → 8 rounds each (`000100`) |
| B | DFT bins computed | 58,780 (`00E59C`) |
| C | total cycles | 4,452,888 = **89 ms** at 50 MHz |
| D | slowest decision after a round | 894 cycles = **17.9 µs** |
| E | average decision | 367 cycles = **7.3 µs** |
| F | signature | `947396F4` (HEX shows `7396F4`) |

All 168 per-run records (first alarm, first alarm with warm-up, final alarm, final score, rounds)
match the model exactly.

**Negative controls** (all match the model):

| Switches | Fault | Score mismatches | Alarm mismatches | Attack alarms |
|---|---|---|---|---|
| SW7 | no mean removal (DC leaks into bins) | 2,326 | 0 | 32 |
| SW8 | honeypot forced to 0 | 5,642 | 2,479 | **0** |
| SW9 | slice period 19 instead of 20 | 2,746 | 211 | 32 |
| SW7+SW8 | | 6,784 | 2,479 | 0 |
| SW7+SW9 | | 3,888 | 211 | 32 |
| SW8+SW9 | | 6,996 | 2,698 | 0 |
| SW7+SW8+SW9 | | 7,566 | 2,698 | 0 |

The SW8 row shows that the honeypot is what catches the access-pattern attack. Without it, no
attack run alarms.

## 5. What the results say

* **The detector is exact on hardware.** It reproduces 10,276 PoC decisions with 0 differences.
* **Detection speed:** the access attack is flagged at **round 1** (H = 1 → fuse 0.5). The fill
  attack is flagged at round 8, the first round where Layer C has 8 samples.
* **Hardware decision time:** at most 17.9 µs after a round ends, 7.3 µs on average. A round in
  Phase 4b takes about 28,000 cycles (≈ 0.56 ms), so the detector keeps up with the TLB with
  ~30× headroom.
* **Finding — streaming use of Layer C:** Board 3a judged benign traces only on the full trace,
  where every long benign trace stays below the threshold (max 0.364). Evaluated after *every*
  round, every non-idle benign trace alarms at round 8. With only 8–20 samples, the "slice
  frequency" falls in bins 0–1, so C ≈ 1 for any non-flat timeline. A 60-round warm-up for
  Layer C removes all benign alarms with A = 0 and keeps attack latency at 1 round (the honeypot
  needs no warm-up). The fill attack then waits until round 60. The board reports both policies:
  first alarm (PoC) and first alarm with warm-up.

## 6. Compile results (Quartus 25.1)

| Item | Value |
|---|---|
| Logic | 1,924 ALMs (6 %) |
| Memory | 364 / 397 M10K (92 %), 2.78 Mbit: mostly the 1,954 recorded fill rows |
| DSP | 23 / 87 (26 %): DFT products and squares |
| Timing at 50 MHz | worst setup slack **+2.13 ns**, hold +0.12 ns, TNS 0 (final build) |
| Pins | 67, every location checked against the fitter's .pin file (0 differences) |
| Upload | done with `board_run.bat` (see section 9) |

## 7. Files

| File | Purpose |
|---|---|
| `rtl/p5_core.v` | row reduction, rhythm DFT engine, dividers, fusion, golden check, per-run records |
| `rtl/top_p5.v` | switches, LEDs, HEX, JTAG Sources & Probes (instance `P5`) |
| `rom/*.hex` | trace fills (125,056 words), twiddles, B per prefix, golden score + PoC alarm, trace table |
| `tools/make_golden.py` | runs the PoC `detect/` code on every prefix; makes the golden data |
| `tools/hwmodel.py`, `tools/pack_p5.py` | bit-exact model, ROM packing, expected counters for all switch settings |
| `tb/tb_p5.v` | Icarus testbench (normal + 7 fault modes, per-run records) |
| `compile_p5.bat`, `board_run.bat`, `board_tests.tcl` | compile; upload + JTAG test of all modes and all 168 run records |

## 8. Board controls

* **KEY0:** run all 168 runs (about 0.09 s).
* **SW3:0:** counter on HEX (table above).
* **SW7 / SW8 / SW9:** faults (latched at KEY0).
* **LEDs:** R0 pass, R1 running, R2 done, R3 last alarm, R4 DFT busy, R5 dividing, R6 fault on,
  R7 heartbeat, R8 attack-class trace, R9 fail.

## 9. Board results (read over JTAG by `board_tests.tcl`)

Every number below was counted by the FPGA and read over the USB-Blaster.

| Mode | Prefixes | Score mismatches | Alarm ≠ PoC | Signature | Cycles | Matches model |
|---|---|---|---|---|---|---|
| normal | 10,276 | **0** | **0** | `947396F4` | 4,452,888 | yes, LEDR0 pass |
| SW7 no mean | 10,276 | 2,326 | 0 | `BB401014` | 4,452,888 | yes |
| SW8 honeypot off | 10,276 | 5,642 | 2,479 | `F2CAB065` | 4,452,888 | yes (0 attack alarms) |
| SW7+8 | 10,276 | 6,784 | 2,479 | `BD01246C` | 4,452,888 | yes |
| SW9 period 19 | 10,276 | 2,746 | 211 | `F4115680` | 4,463,822 | yes |
| SW7+9 | 10,276 | 3,888 | 211 | `9BFE8605` | 4,463,822 | yes |
| SW8+9 | 10,276 | 6,996 | 2,698 | `238A65B9` | 4,463,822 | yes |
| SW7+8+9 | 10,276 | 7,566 | 2,698 | `FA162ACF` | 4,463,822 | yes |
| normal again | 10,276 | 0 | 0 | `947396F4` | 4,452,888 | yes |

All class counters match too: benign final alarms 50, attack 32/32 (latency 1 round),
attack-fills 20/32 (latency 8), benign any-prefix 92, with warm-up 32. All **168 per-run records**
(first alarm, first alarm with warm-up, final alarm, final score, rounds) read from the board
match the model: **0 field differences**. Decision time on the board: max 894 cycles
(17.9 µs), average 367 cycles (7.3 µs). The whole 168-run job takes 89 ms.

### Bug found on the board and fixed: clock-domain crossing

The first upload computed every score correctly (all signatures and mismatch counts matched), but
in 2 of 14 runs some class counters showed the **sum of two runs** (for example benign alarms 100
instead of 50). 30 back-to-back reads gave the same value, so the readout was not the problem.
The cause was the JTAG "start" source: it changes in the JTAG clock domain and was used directly
in the 50 MHz logic. On some starts, the counters' clear logic missed the one-cycle pulse while
the state machine caught it, so those counters were never cleared. The fix is a 2-flop
synchronizer on all JTAG sources (`src_s1`, `src_s2` in `top_p5.v`). After recompiling and
re-uploading, all 9 modes and all 168 records match.

Simulation could not show this bug, because there the start signal is in the same clock as the
logic. Only the real board, with its separate JTAG clock, exposed it.

### Probe layout (469 bits, LSB first)

14 × 24-bit counters (codes 0–B, D, E) [335:0], cycles [367:336], signature [399:368],
run record [452:400] = {rounds 7, final score 31, final alarm 1, first60 7, first 7}, then
done 453, pass 454, fail 455, busy 456, faults 459:457, last alarm 460, run count 468:461.
Sources (14): [0] remote, [1] start, [10:3] run index, [13:11] faults {period19, hpoff, nomean}.
