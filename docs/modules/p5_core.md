# `p5_core`: the fused detector on chip

**File:** `p5_detector/rtl/p5_core.v`
**Mirrors:** the PoC's `detect/` layers and `detect/fusion.py`, as used in the Phase Two detector evaluation (Board 3a).

## What it does

For each of 42 traces × 2 views (raw, steered) × 2 Layer-A values = **168 runs**, and for each round prefix N = 1 … rounds (**10,276 prefixes** in all), the core computes:

```
fuse = 0.15·A + 0.20·B + 0.35·C + 0.30·H      alarm if fuse ≥ 0.3906
```

| Step | Hardware |
|---|---|
| 1. Row reduction | Read the 256-set fill row of round N (64 words × 4 cells of 4 bits, capped at 8): S = Σ fills, D = Σ fills of the 8 dark sets {26, 43, 66, 95, 234, 243, 244, 247}. Steered benign view: dark sets zeroed |
| 2. Running sums | Σ S, Σ S², Σ(−1)ⁿS, Σ D |
| 3. Total energy (Parseval, integers) | `2·total·N² = N·ΣS² − (ΣS)² (+ alternating² if N even)` |
| 4. Layer C rhythm | Up to 9 DFT bins (slice frequency N/20 and 2 harmonics, ±1 bin) over x = N·S[n] − ΣS, with an exact twiddle table for N = 8 … 128 (8,228 entries, 2¹⁷ amplitude). Bin centre = round(N·h/20), ties to even like Python |
| 5. Divide | C = min(1, energy/total) in Q24 (24-step divider); H = ΣD / (64·N) in Q24 (32-step divider) |
| 6. Fuse | 15·A + 20·B + 35·C + 30·H in units of 2⁻²⁴, compared with `THR` |
| 7. Check | Score vs golden score, alarm vs the PoC's own alarm bit; mismatches counted |

A comes from the run parameter, B from a host ROM entry per prefix (`rom/bq.hex`). Attack traces (T = 8 in every set) are generated on chip, not stored.

## Parameters

| Name | Default | Meaning |
|---|---|---|
| `NTR` | 42 | Traces |
| `NRUN` | 168 | Runs (traces × 2 views × 2 A values) |
| `THR` | 655317811 | ⌈0.3905998530036334 · 100 · 2²⁴⌉, from `golden/golden_meta.json` |
| `W60` | 60 | Rhythm warm-up length for the "first alarm with warm-up" counter |

## Ports

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `clk`, `rst` | in | 1 | Clock, reset |
| `start` | in | 1 | Pulse: run all 168 runs |
| `f_period19`, `f_hpoff`, `f_nomean` | in | 1 each | Fault switches: slice period 19, honeypot forced to 0, no mean removal |
| `rsel` | in | 8 | Which per-run record to read |
| `rrec` | out | 53 | `{rounds 7, final_score 31, final_alarm 1, first60 7, first 7}` |
| `busy`, `done`, `last_alarm` | out | 1 | Status |
| `in_dft`, `in_div`, `atk_run` | out | 1 | Activity flags for LEDs |
| `c_pref` … `c_sig` | out | 32 each | 16 counters, see below |

| Counter | Meaning | Normal value |
|---|---|---|
| `c_pref` | prefixes scored | 10,276 |
| `c_smis` | score ≠ golden | 0 |
| `c_amis` | alarm ≠ PoC | 0 |
| `c_runs` | runs | 168 |
| `c_benf` | benign runs alarming at the end | 50 |
| `c_atkf` | attack runs alarming at the end | 32 / 32 |
| `c_afif` | attack-fill runs alarming at the end | 20 / 32 |
| `c_benany` | benign runs alarming at any prefix | 92 |
| `c_ben60` | same, with 60-round rhythm warm-up | 32 |
| `c_atklat` / `c_afilat` | sum of first-alarm rounds | 32 / 256 |
| `c_bins` | DFT bins computed | 58,780 |
| `c_cyc` | total cycles | 4,452,888 (89 ms) |
| `c_dmax` / `c_davg` | slowest / average decision, cycles | 894 / 367 |
| `c_sig` | signature of all scores | `947396F4` |

## Precision

The integer score never differs from the PoC's floating-point score by more than 1.9 × 10⁻⁶. The closest benign prefix is 2.0 × 10⁻⁵ from the threshold, a 10× margin.

## Resources

1,924 ALMs, 364 M10K (92 %, mostly the 1,954 recorded fill rows), 23 DSP blocks.

## Phase 6 copy

`p6_demo/rtl/p5_core.v` is the same core with two additions:

- The ROM depths are parameters (`NTROM`, `NTW`, `NBQ`, `NGOLD`; the defaults are the full Phase 5 set). Phase 6 sets them for 13 traces: 35,840, 3,212, 1,582 and 3,164.
- A `warm` input (SW4) selects the alarm rule: 0 = the PoC rule (rhythm layer counted from round 8), 1 = the 60-round warm-up drives every alarm. The golden word gains one bit (the warm-up alarm), so `gold` is 33 bits wide. Scores and the signature do not depend on `warm`.

With the trimmed set the normal values are 3,164 prefixes, 52 runs, 0 / 0 mismatches and signature `CAA98302`; see [p6_demo/rom/](../../p6_demo/rom/README.md).

## Phase 7: `live_det`

**File:** `p7_live_loop/rtl/live_det.v`

The same arithmetic as `p5_core` (row reduction with fills capped at 8, 9-bin rhythm DFT with mean removal and Parseval normalisation in Q24, honeypot over the 8 dark sets, fusion against the same threshold), run **live**, one round at a time:

- The fill row comes from a RAM that the TLB fills during the round (64 words × 4 sets × 4 bits), not from a ROM.
- One long run: the running sums are kept from round to round, and a `rst_run` pulse starts a new run. A `go` pulse scores the round now in the RAM.
- A = 0 and B = 0.530 (the benign telemetry value, parameter `BQ`), so the chip decides with C and H only.
- `atk` = 1 replaces the round's row with the attacker footprint (fill 8 in every set), as in the Phase 5 attack traces.
- `warm` = 1 applies the 60-round warm-up to Layer C (Phase 7 always sets it).
- `hwin` selects the honeypot window: 0 = mean of the dark-set fills over all rounds (the PoC), 1 = the current round only (Dₖ / 64).

| Parameter | Default | Meaning |
|---|---|---|
| `NTW` | 4,628 | Twiddles for N = 8 … 96 (`rom/tw7.hex`) |
| `THR` | 655317811 | Same threshold as Phase 5 |
| `BQ` | 8894903 | B = 0.530 in Q24 |
| `W60` | 60 | Rhythm warm-up length |

Outputs per round: `alarm`, `score` (Q24 × 100), `N` (rounds scored), the row sums `Sk_o` and `Dk_o`, and a `done` pulse. A round takes about 620 cycles on average and at most 1,096.

## Phase 11: `live_det2`, two channels

**File:** `p11a_rekey_static_k64_k32_k1/rtl/live_det2.v` (the same in all five Phase 11 builds)

`live_det` time-shared between two channels, one per tenant, as a hypervisor would run a detector per VM. Channel 0 scores the victim's per-set fills (steered, as in Phases 7 to 9). Channel 1 scores the other tenant's per-set TLB accesses, counted from its real prime and probe operations, so the attacker footprint is measured rather than generated (`atk` is gone). Each channel keeps its own history: rounds scored, the running sums, the dark-set sum and its own row-sum buffer. The datapath, the twiddle ROM, the parameters and the decision rule are shared and unchanged.

New input: `ch` selects the channel scored by a `go` pulse. The fill RAM word is 4 sets × 4 bits, as before. `top_p11` scores both channels at the end of each round; the alarm is channel 0 or channel 1.

