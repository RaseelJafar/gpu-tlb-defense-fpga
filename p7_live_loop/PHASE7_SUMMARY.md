# Phase 7: prevention every k rounds and live detection, on one chip

## 1. What this phase does

Phase 7 runs the full defence of the project on one chip, round by round, on 96 rounds of the Phase 4 two-tenant trace (victim GEMM-like + graph tenant; 32,768 accesses replayed 3 times = 98,304 accesses):

1. **Prevent, every k rounds (fixed timer):** at the start of every k-th round the victim gets a new secret key and its TLB entries are flushed (FlushPID). This happens whether or not an attacker is there, so the attacker's eviction sets go stale **before** they can be used. This is the project's prevention (PoC R, Phase Two k), as in Phase 4b.
2. **Serve the accesses:** the TLB (keyed index, 256 × 8 region TLB, real 4-level page walks in the board SDRAM) handles the 1,024 accesses of the round and counts the fills (misses) of every set.
3. **Detect, live:** at the end of every round the detector (Phase 5 arithmetic, `rtl/live_det.v`) scores all rounds so far and raises the alarm. **It only reports; the re-key stays on the k timer.** Layer C always uses the **60-round warm-up** (it does not count before round 60), the rule chosen for live use after Phase 5; the PoC rule "Layer C from round 8" is not used here.
4. **Self-check:** every round's miss count, score and alarm are compared on chip with the bit-exact model.

The attack is the Phase 5 attacker footprint (T = 8 in every set, generated on chip, no attacker code), injected into the detector input from a chosen round.

## 2. Controls (switches latched at KEY0; configuration number cfg = SW9..SW4)

| Switch | Meaning |
|---|---|
| **SW6:4** | **Re-key period k:** 000 off · 001 k1 · 010 k2 · 011 k4 · 100 k8 · 101 k16 · 110 k32 · 111 k64 |
| SW8:7 | Scenario: 00 benign only · 01 attack from round 1 · 10 from round 41 · 11 from round 81 |
| SW9 | Honeypot window: 0 mean of all rounds (PoC) · 1 current round only. (Layer C: 60-round warm-up in both) |
| SW3:0 | Counter on HEX (table below) |

| SW3:0 | Counter | SW3:0 | Counter |
|---|---|---|---|
| 0 | Round mismatches vs model (must be 0) | 8 | Victim misses |
| 1 | Rounds (96) | 9 | Run cycles |
| 2 | Alarms | A | Flushed entries |
| 3 | Re-keys | B | Walk errors (must be 0) |
| 4 | False alarms (rounds with no attack) | C | Max detector cycles per round |
| 5 | First alarm round | D | Hits |
| 6 | Detection time: cycles from the end of the first attack round to the alarm | E | Detector cycles in total |
| 7 | Misses (= page walks) | F | Signature (low 24 bits) |

- **KEY0** starts a run (about 40–70 ms; the first run also writes the page tables, +28 ms). **KEY1** clears.
- **LEDs:** R0 PASS, R1 running, R2 done, R3 alarm, R4 re-key + flush, R5 detecting, R6 attack active, R7 heartbeat, R8 re-keying on, R9 FAIL.

## 3. How it is checked

- **`tools/tlbmodel.py`** is a bit-exact copy of the TLB datapath. It reproduces **akita** for k = off, 1, 2, 4, 8, 16: all 32,768 access outcomes and all totals (`tools/check_tlbmodel.py`).
- **`tools/loopmodel.py`** adds the live detector (Phase 5 `hwmodel.py`). `tools/pack_p7.py` runs all 64 switch settings and writes the golden data: misses, score and alarm for each of the 96 rounds.
- **On chip,** every round is compared with that golden data. LEDR0 PASS needs 96 matching rounds and 0 walk errors.
- **Simulation (Icarus, this exact design, through KEY0/SW/HEX):** 9 settings of the final version (k off/16, all four scenarios, both honeypot windows), every counter = model (`logs/sim_d.log`, `logs/sim_e.log`, `python tools/check_sim_p7.py logs/sim_*.log` → ALL MATCH). All 64 settings were then checked on the board with `run_tests_p7.bat` (section 9).

## 4. Expected results

### Cost of prevention: re-key every k rounds (benign, SW8:7 = 00)

| k (SW6:4) | Re-keys | Misses (page walks) | Run cycles | Cost vs off |
|---|---|---|---|---|
| off (000) | 0 | 23,727 | 1,855,740 | 0 |
| k64 (111) | 1 | 25,782 | 1,959,968 | +5.6 % |
| k32 (110) | 2 | 27,823 | 2,063,571 | +11.2 % |
| **k16 (101)** | **5** | **33,549** | **2,354,636** | **+26.9 %** |
| k8 (100) | 11 | 43,062 | 2,838,725 | +53.0 % |
| k4 (011) | 23 | 50,251 | 3,208,059 | +72.9 % |
| k2 (010) | 47 | 52,271 | 3,321,903 | +79.0 % |
| k1 (001) | 95 | 51,965 | 3,331,166 | +79.5 % |

The miss counts are exact (= model); run cycles are from simulation and can differ by a few cycles on the board (SDRAM refresh). The trend matches Phases 4b and Phase Two: smaller k means more page walks and more cost.

Here the cost is higher than the +10.8 % of the 32-round Phase 4b run. The trace is replayed, so without re-keying almost everything stays in the TLB after the first pass, and every re-key throws that away. The run also has no computation between accesses, so these are upper bounds.

### Live detection with prevention at k16 (SW6:4 = 101), 60-round warm-up for Layer C

| Scenario | Honeypot = current round (SW9 = 1) | Honeypot = mean of all rounds (SW9 = 0) |
|---|---|---|
| Benign | **0 alarms, 0 false** | 0 alarms, 0 false |
| Attack from round 1 | round 1, 96 alarms, detection 73 cycles = 1.5 µs | round 1, 96 alarms |
| Attack from round 41 | **round 41**, 56 alarms, 569 cycles = 11.4 µs | **never detected** |
| Attack from round 81 | **round 81**, 16 alarms, 929 cycles = 18.6 µs | **never detected** |

With the warm-up, Layer C adds nothing before round 60 and stays low on benign traffic after it, so there are no false alarms in either setting. An attack round makes the dark sets full (D = 64). The current-round honeypot then gives H = 1 and a score of 0.106 + 0.30 = 0.406 ≥ 0.3906, an alarm in that same round. The mean over all rounds grows too slowly when the attack starts late (16/96 = 0.17 at round 96 for an attack from round 81).

The re-key schedule does not depend on the detector, so the k16 cost is the same in every scenario: 5 re-keys and 33,549 misses.

### Other expected values

- **Round mismatches and walk errors:** `000000` in every setting.
- **Rounds:** `000060` (96).
- **Detector time:** at most 1,064 cycles (21 µs) per round, about 3 % of a ≈ 19,300-cycle round.

## 5. What the results mean

- **Prevention (the project's main defence) runs on the chip at every k.** The chip measures the cost of each k with real page walks. On this replayed trace, k64 / k32 / k16 cost +5.6 % / +11.2 % / +26.9 %.
- **Detection runs at the same time and reports the attack within the same round**, 1.5–18.6 µs after the round ends:
  - **The 60-round warm-up for Layer C** removes the false alarms. With the old "from round 8" rule, the same benign run gave 2 false alarms (rounds 9 and 11).
  - **The current-round honeypot** (SW9 = 1) is what catches an attack that starts late. The PoC mean over all rounds misses the attacks from round 41 and 81 completely.
- Prevention and detection are independent: the key keeps rotating every k rounds, and the alarm tells the operator that an attack is going on.

## 6. Limits

- The attacker is the Phase 5 footprint, fed into the detector input. It does not issue real TLB accesses, so its leak under each k is not measured on the chip; the PoC and MGPUSim cover that (attacker accuracy vs R or k).
- A and B are not computed on chip: A = 0 and B = 0.530 (the benign telemetry value). An attack round therefore scores 0.406 against the 0.3906 threshold, a small margin; with the attack telemetry of Phase Two (B = 1.0) it would score 0.500.
- The 32 akita epoch keys are reused cyclically (1…31) when k is small; the model does the same.
- No computation between accesses, so the costs are upper bounds.

## 7. Compile results (Quartus Prime Lite 25.1, fixed k + 60-round warm-up)

| Item | Value |
|---|---|
| Logic | 2,988 ALMs (9 %), 2,804 registers |
| Memory | 221 / 397 M10K (56 %) |
| DSP | 23 / 87 |
| Timing at 50 MHz | met: worst setup slack **+1.36 ns**, hold +0.12 ns, TNS 0 |
| Critical warnings | 0 |
| Pins | 106; every location = `.pin` file (0 differences) |
| Output | `output_files/p7_live_loop.sof`, uploaded with the Quartus Programmer (GUI) |

## 8. Files

| File | Purpose |
|---|---|
| `rtl/top_p7.v` | Round control, k timer, fill counters, golden check, counters, display, JTAG instance `P7` |
| `rtl/live_det.v` | Live detector (Phase 5 arithmetic, round by round) |
| `rtl/keyed_index.v`, `sdram_ctrl.v`, `pt_walker.v`, `tlb_region.v` | Phase 4b datapath (via Phase 6) |
| `vectors/` | 50-bit trace, epoch keys, akita totals |
| `rom/gold7.hex`, `rom/tw7.hex`, `rom/expected.json` | Golden per round for all 64 settings, twiddles N = 8…96, expected totals |
| `tools/tlbmodel.py`, `check_tlbmodel.py` | TLB model and its check against akita |
| `tools/loopmodel.py`, `pack_p7.py`, `hwmodel.py` | Model and golden data |
| `tb/tb_p7.v`, `run_sim.sh`, `tools/check_sim_p7.py` | Icarus test through KEY0, switches and HEX |
| `board_tests_p7.tcl`, `run_tests_p7.bat`, `tools/check_board_p7.py` | Board test over JTAG for all 64 settings (does not program the board) |
| `compile_p7.bat` | Compile only |

## 9. Board results (read over JTAG by `board_tests_p7.tcl`)

`p7_live_loop.sof` was programmed with the Quartus Programmer (GUI, 5CSEMA5 @2, 100 % successful). `run_tests_p7.bat` then ran **all 64 switch settings** (8 values of k × 4 scenarios × 2 honeypot windows), 96 rounds each: 6,144 rounds and 6.3 million TLB accesses with real page walks. `tools/check_board_p7.py` compared every counter with the model (`logs/board_check_p7.txt`): **ALL MATCH**. Every setting has 96 rounds, 0 round mismatches, 0 walk errors and LEDR0 PASS.

**Prevention cost measured on the board (benign, honeypot = current round):**

| k | Re-keys | Page walks | Run cycles | Cost vs off |
|---|---|---|---|---|
| off | 0 | 23,727 | 1,855,616 | 0 |
| 64 | 1 | 25,782 | 1,959,825 | +5.6 % |
| 32 | 2 | 27,823 | 2,063,494 | +11.2 % |
| 16 | 5 | 33,549 | 2,354,463 | +26.9 % |
| 8 | 11 | 43,062 | 2,838,582 | +53.0 % |
| 4 | 23 | 50,251 | 3,207,877 | +72.9 % |
| 2 | 47 | 52,271 | 3,321,860 | +79.0 % |
| 1 | 95 | 51,965 | 3,331,116 | +79.5 % |

**Detection on the board (the same for every k):**

| Scenario | Honeypot = current round | Honeypot = mean |
|---|---|---|
| Benign | 0 alarms, 0 false | 0 alarms, 0 false |
| Attack from round 1 | round 1, detection 73 cycles (1.5 µs) | round 1, 105 cycles |
| Attack from round 41 | round 41, 569 cycles (11.4 µs) | never detected |
| Attack from round 81 | round 81, 929 cycles (18.6 µs) | never detected |

When an attack is never detected, counter 6 keeps counting until the end of the run, so its value there has no meaning. Read counter 5 (first alarm) = 0 instead.
