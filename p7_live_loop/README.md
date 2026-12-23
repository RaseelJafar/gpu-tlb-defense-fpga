# Phase 7: prevention and live detection on one chip

**Proves:** the whole defence runs on one chip, round by round. Every k rounds the victim gets a new secret key and its TLB entries are flushed (prevention), the TLB serves real accesses with real page walks in SDRAM, and at the end of every round the fused detector scores the fills the TLB just counted (detection). Every round's miss count, score and alarm equal the bit-exact model, whose TLB part equals akita.
**Status:** simulation PASS · compiled, timing met · all 64 switch settings PASS on the board, read over JTAG (`ALL MATCH`). Full write-up: [PHASE7_SUMMARY.md](PHASE7_SUMMARY.md).

```mermaid
flowchart LR
    TMR["k timer<br/>every k rounds:<br/>new key + FlushPID"] --> TLB
    TR["trace ROM<br/>1,024 accesses per round"] --> KI["keyed_index"] --> TLB["tlb_region"]
    TLB -- "miss" --> PW["pt_walker"] <--> SD[("SDRAM")]
    TLB -- "fill count<br/>per set" --> FR["fill RAM<br/>256 sets"]
    ATK["attacker footprint<br/>(scenario switch)"] -.-> DET
    FR --> DET["live_det<br/>rhythm + honeypot + fusion"]
    DET --> AL["alarm<br/>(reported)"]
    DET --> CMP{"= model?"}
    GOLD["golden ROM<br/>per round"] --> CMP
```

## What happens in each round

The run is 96 rounds: the 32,768-access two-tenant trace of Phase 4 (a GEMM-like victim and a graph-like second tenant), replayed 3 times, 1,024 accesses per round.

1. **Prevent.** At the start of every k-th round the victim (PID 1) switches to the next epoch key and its TLB entries are flushed. This runs on a fixed timer whether or not anyone attacks, so an attacker's eviction sets go stale before they can be used. It is the project's main defence, as in Phase 4b.
2. **Serve.** The TLB handles the round's 1,024 accesses (keyed index, 256 × 8 region TLB, a real 4-level page walk in SDRAM on every miss) and counts the fills of every set.
3. **Detect.** At the end of the round `live_det` scores all rounds so far with the Phase 5 arithmetic and raises the alarm if the score reaches the threshold. The alarm is reported; it does not change the re-key timer.
4. **Self-check.** The round's miss count, score and alarm are compared on chip with the golden data.

The attack is the Phase 5 attacker footprint (fill 8 in every set, generated on chip), fed into the detector from a chosen round. The rhythm layer (Layer C) always uses the 60-round warm-up found in Phase 5, so it does not count before round 60.

## Controls

The switches are latched at KEY0. Together, SW9 to SW4 form the setting number `cfg` (0 to 63) used in the scripts and logs.

| Switch | Meaning |
|---|---|
| SW6:4 | Re-key period k: 000 off · 001 k = 1 · 010 k = 2 · 011 k = 4 · 100 k = 8 · 101 k = 16 · 110 k = 32 · 111 k = 64 |
| SW8:7 | Scenario: 00 benign only · 01 attack from round 1 · 10 from round 41 · 11 from round 81 |
| SW9 | Honeypot window: 0 = mean over all rounds (the PoC rule) · 1 = current round only |
| SW3:0 | Counter on HEX5..HEX0 (table below) |

| SW3:0 | Counter | SW3:0 | Counter |
|---|---|---|---|
| 0 | Round mismatches with the model (must be 0) | 8 | Victim misses |
| 1 | Rounds (96 = `000060`) | 9 | Run cycles |
| 2 | Alarms | A | Flushed entries |
| 3 | Re-keys | B | Walk errors (must be 0) |
| 4 | False alarms (alarms in rounds with no attack) | C | Slowest detector time in one round, cycles |
| 5 | First alarm round (0 = never) | D | Hits |
| 6 | Detection time: cycles from the end of the first attack round to the alarm | E | Detector cycles in total |
| 7 | Misses (= page walks) | F | Signature (low 24 bits) |

**KEY0** starts a run (40 to 70 ms; the first run after upload also writes the page tables, +28 ms). **KEY1** clears.
**LEDs:** R0 PASS, R1 running, R2 done, R3 alarm, R4 re-key + flush, R5 detecting, R6 attack active, R7 heartbeat, R8 re-keying on, R9 FAIL.

## How it is checked

| Step | Tool | Result |
|---|---|---|
| TLB model vs akita | `tools/tlbmodel.py`, checked by `tools/check_tlbmodel.py` | All 32,768 outcomes and all totals equal akita for k = off, 1, 2, 4, 8, 16 |
| Golden data for every setting | `tools/loopmodel.py` (TLB model + the Phase 5 detector model `hwmodel.py`), run by `tools/pack_p7.py` | Misses, score and alarm for each of the 96 rounds in all 64 settings (`rom/`) |
| Simulation of this design | `tb/tb_p7.v` presses KEY0, sets the switches and reads the HEX; `tools/check_sim_p7.py` | 9 settings, every counter equals the model |
| Board | `board_tests_p7.tcl` (JTAG), `tools/check_board_p7.py` | All 64 settings, every counter equals the model |

On chip, LEDR0 PASS needs 96 rounds, 0 round mismatches and 0 walk errors.

## Files

| Path | What it is |
|---|---|
| `rtl/top_p7.v` | Round control, k timer, fill counters, golden check, counters, display, JTAG instance `P7`. [Module page](../docs/modules/board-tops.md#phase-7-the-live-loop) |
| `rtl/live_det.v` | The live detector: the Phase 5 arithmetic, run on the live fill counts one round at a time. [Module page](../docs/modules/p5_core.md#phase-7-live_det) |
| `rtl/keyed_index.v`, `rtl/tlb_region.v`, `rtl/sdram_ctrl.v`, `rtl/pt_walker.v` | Byte-identical copies from Phase 6 |
| `tb/tb_p7.v`, `tb/sdram_model.v` | Testbench through the buttons, switches and HEX; the Phase 4b SDRAM model |
| `run_sim.sh` | Simulation script (Icarus Verilog) |
| `vectors/` | Trace, epoch keys and akita totals, identical to Phase 6. See [vectors/README.md](vectors/README.md) |
| `rom/` | Golden data per round for all 64 settings, twiddle table, expected totals. See [rom/README.md](rom/README.md) |
| `tools/tlbmodel.py`, `tools/check_tlbmodel.py` | Bit-exact TLB model and its check against akita |
| `tools/loopmodel.py`, `tools/pack_p7.py`, `tools/hwmodel.py` | Model of the whole loop and the golden data (`hwmodel.py` is the Phase 5 model, unchanged) |
| `tools/check_sim_p7.py`, `tools/check_board_p7.py` | Compare simulation output or the board readout with `rom/expected.json` |
| `p7_live_loop.qpf/.qsf/.sdc`, `compile_p7.bat` | Quartus project (106 pins), compile-only script |
| `run_tests_p7.bat`, `board_tests_p7.tcl` | Runs all 64 settings over JTAG on the design already on the board. It does **not** program the board |
| `logs/` | Simulation, compile and board readouts. See [logs/README.md](logs/README.md) |

## Run

**Simulate** (Icarus Verilog 12, from this folder):

```sh
sh run_sim.sh +cfgs=37,61,45,0     # about 1 min per setting
python3 tools/check_sim_p7.py logs/sim_d.log logs/sim_e.log    # ends with "ALL MATCH"
```

`cfg` = SW9..SW4 as one number: 37 is k = 16 benign with the current-round honeypot, 61 the same with an attack from round 81, 45 with an attack from round 1, and 0 is k = off benign with the mean honeypot. Each simulated setting prints one `RESULT` line. The two saved logs hold the 9 settings that were simulated.

**Check the models and rebuild the golden data** (Python 3, a few seconds):

```sh
python3 tools/check_tlbmodel.py    # 6 lines, each ending "= akita"
python3 tools/pack_p7.py           # rewrites rom/; the output is identical to the files here
```

**On the board, by hand:** upload `output_files/p7_live_loop.sof`, set the switches, press KEY0, then read the counters with SW3:0. For k = 16 with the current-round honeypot (SW9 = 1, SW6:4 = 101):

| Scenario (SW8:7) | Round mismatches (0) | Re-keys (3) | Misses (7) | Alarms (2) | First alarm (5) |
|---|---|---|---|---|---|
| 00 benign | `000000` | `000005` | `00830D` (33,549) | `000000` | `000000` |
| 01 attack from round 1 | `000000` | `000005` | `00830D` | `000060` (96) | `000001` |
| 10 attack from round 41 | `000000` | `000005` | `00830D` | `000038` (56) | `000029` (41) |
| 11 attack from round 81 | `000000` | `000005` | `00830D` | `000010` (16) | `000051` (81) |

**On the board, scripted:** with the design on the board, double-click `run_tests_p7.bat`, then:

```sh
python3 tools/check_board_p7.py logs/board_results_p7.txt    # ends with "ALL MATCH"
```

## Results (board, all 64 settings)

Every setting ran 96 rounds with 0 round mismatches, 0 walk errors and LEDR0 PASS: 6,144 rounds and about 6.3 million TLB accesses with real page walks.

**Cost of prevention** (benign, current-round honeypot):

| k | Re-keys | Page walks | Run time | Cost vs off |
|---|---|---|---|---|
| off | 0 | 23,727 | 37.1 ms | — |
| 64 | 1 | 25,782 | 39.2 ms | +5.6 % |
| 32 | 2 | 27,823 | 41.3 ms | +11.2 % |
| 16 | 5 | 33,549 | 47.1 ms | +26.9 % |
| 8 | 11 | 43,062 | 56.8 ms | +53.0 % |
| 4 | 23 | 50,251 | 64.2 ms | +72.9 % |
| 2 | 47 | 52,271 | 66.4 ms | +79.0 % |
| 1 | 95 | 51,965 | 66.6 ms | +79.5 % |

The cost is higher than the +10.8 % of the 32-round Phase 4b run because the trace is replayed: without re-keying almost everything stays in the TLB after the first pass, and every re-key throws that away. There is also no computation between accesses, so these costs are upper bounds.

**Live detection** (the same for every k):

| Scenario | Honeypot = current round (SW9 = 1) | Honeypot = mean over all rounds (SW9 = 0, PoC) |
|---|---|---|
| Benign | 0 alarms, 0 false alarms | 0 alarms, 0 false alarms |
| Attack from round 1 | alarm in round 1, 73 cycles (1.5 µs) after the round | alarm in round 1, 105 cycles |
| Attack from round 41 | alarm in round 41, 569 cycles (11.4 µs) | never detected |
| Attack from round 81 | alarm in round 81, 929 cycles (18.6 µs) | never detected |

- **No false alarms** with the 60-round warm-up. With the old PoC rule (rhythm layer from round 8) the same benign run gave 2 false alarms.
- **The current-round honeypot catches a late attack in its first round.** An attack round fills the 8 dark sets, so H = 1 and the score is 0.106 + 0.30 = 0.406, above the 0.3906 threshold. The PoC mean over all rounds rises too slowly when the attack starts late (16 / 96 = 0.17 at round 96 for an attack from round 81).
- **The detector is fast:** about 620 cycles per round on average, 3 % of a round at k = off (about 19,300 cycles), and at most 1,096 cycles (22 µs).
- **Prevention does not depend on detection:** at k = 16 there are 5 re-keys and 33,549 page walks in every scenario.

When an attack is never detected, counter 6 counts until the end of the run, so its value has no meaning there; read counter 5 (first alarm = 0) instead.

**Resources:** 2,988 ALMs (9 %), 2,804 registers, 221 of 397 M10K (56 %), 23 DSP, 106 pins (0 differences from the `.pin` report). Timing met at 50 MHz, setup slack +1.36 ns.

## Limits

- The attacker is the Phase 5 footprint fed into the detector input. It does not make real TLB accesses, so its leak under each k is not measured on the chip; the PoC and MGPUSim cover that.
- Layers A and B are not computed on chip: A = 0 and B = 0.530 (the benign telemetry value). An attack round therefore scores 0.406 against the 0.3906 threshold, a small margin; with the attack telemetry of the simulator (B = 1.0) it would score 0.500.
- The 32 epoch keys from akita are reused cyclically (1 to 31) when k is small; the model does the same.
- The re-key runs on a fixed timer; the alarm is reported but does not trigger a re-key.
- No computation between accesses, so the costs are upper bounds.
