# Phase 6: one demo design with tests 2, 4b and 5

## 1. What this phase does

Phase 6 puts three board tests into **one** bitstream, so the whole demo runs from the board's buttons, with no re-programming between tests:

| Test | From phase | What it checks on the chip | Checked against |
|---|---|---|---|
| **2** | Phase 2 | keyed set index: 9,496 addresses × 16 keys | akita `keyed.go` |
| **4b** | Phase 4b (covers Phases 3 and 4) | 256 × 8 TLB, live re-key every k rounds, FlushPID, real 4-level page walks in the board SDRAM; 32,768 accesses | akita `rekey_totals.csv`, access by access |
| **5** | Phase 5, trimmed set | fused detector (honeypot + rhythm + fusion), both alarm rules (SW4) | PoC golden scores (`golden_rounds.csv`) |

KEY1 changes the test, and the HEX shows its name (`P   2`, `P  4b`, `P   5`). Inside a test, the switches, HEX and LEDs mean what they meant in that phase. The full button guide is in `DEMO_SCRIPT.md`.

Phase 3 and Phase 4 are not separate tests. Test 4b with k = off is the Phase 3 published case, and with k = 1…16 it is Phase 4, plus the page walks.

## 2. Why the data had to be made smaller

Each phase alone used 52 (P2), 266 (P4b) and 364 (P5) of the 397 on-chip memory blocks (M10K), 682 in total. The first compile of the merged design ran out of blocks. Quartus then built the 100,352-bit TLB out of flip-flops (105,458 registers), and the fitter stopped: 5,816 LABs needed, 3,207 available.

The fix keeps every test result and every check:

| Change | Before | After | Same result? |
|---|---|---|---|
| P4b trace word | 64 bits | 50 bits: bits 37:31 were always 0, the tenant is 1 bit (PID 1 or 2), and the akita outcome per k mode {hit, sub-fill, evict, cross} has only 5 values, so 3 bits instead of 4 | yes: `tools/pack_p6_4b.py` unpacks every word and compares it with the original (32,768 / 32,768) |
| P2 vector word | 48 bits | 39 bits (the unused 0 bits removed) | yes: same round-trip check (9,496 / 9,496) |
| P5 traces | 42 traces, 168 runs, 10,276 decisions | 13 traces, 52 runs, 3,164 decisions (list below) | same golden scores, same model; the twiddle ROM stops at N = 80 (a prefix of the Phase 5 table) |
| TLB RAM | inferred | `ramstyle = "M10K"` so it stays in memory | no logic change |

**P5 trimmed set** (`tools/pack_p6_p5.py`):
- **Benign:** `v1_static` (short trace, shows the round-8 false alarm), `v2_idle`, `v2_static`, `v2_k16`, `v2_k1`, `pf_idle`, `pf_k16`, `pf_k1`.
- **Attack** (generated on chip, no attacker code): `atk_static`, `atk_k16`, `atk_k1`.
- **Fill attack:** `atkf_static`, `atkf_k16`.

## 3. Files (folder `p6_demo`)

| File | Purpose |
|---|---|
| `rtl/top_p6.v` | PLL, KEY/SW synchronisers (2 flops), debounce, test select (KEY1), name display, HEX/LED mux, JTAG instance `P2` |
| `rtl/p2_unit.v` | Phase 2 checker as a unit (39-bit ROM) |
| `rtl/p4b_unit.v` | Phase 4b checker as a unit (50-bit ROM), JTAG instance `P4B` (same layout as Phase 4b) |
| `rtl/p5_unit.v` | Phase 5 controls and readout as a unit, JTAG instance `P5` (same layout as Phase 5) |
| `rtl/p5_core.v` | Phase 5 core; the only change is that the ROM depths became parameters |
| `rtl/keyed_index.v`, `sdram_ctrl.v`, `pt_walker.v` | byte-identical copies from Phase 4b |
| `rtl/tlb_region.v` | Phase 4b copy plus one line (`ramstyle = "M10K"`) |
| `vectors/` | `index_vectors39.hex`, `keys.hex` (P2); `rekey_trace50.hex`, `epoch_keys.hex`, `rekey_totals.csv` (P4b) |
| `rom/` | trimmed P5 ROMs, `expected.json` (all 16 switch settings), `expected_runs*.csv` |
| `tools/pack_p6_4b.py`, `tools/pack_p6_p5.py`, `tools/hwmodel.py` | repacking with round-trip check; trimmed P5 golden data and expected counters |
| `tb/tb_p6.v`, `tb/p5_expect.vh`, `tb/sdram_model.v`, `run_sim.sh` | Icarus test of the merged top: presses the buttons and reads the HEX |
| `compile_p6.bat` | compile only (does not program the board) |
| `DEMO_SCRIPT.md` | step-by-step demo with the expected HEX value for every step |

## 4. Simulation results (Icarus, the merged design, through buttons and HEX)

| Test | Case | Result |
|---|---|---|
| 2 | normal | errors 0000, checked 2518, cycles 251D, signature 4F6B, LEDR0 PASS |
| 2 | SW9 fault | 0992 errors, signature F438, LEDR9 FAIL (expected) |
| 4b | k off | hits 19,583, misses 13,185, victim 3,409, cross 108 = akita; 0 mismatches, 0 walk errors, walk 50/50/56 cycles |
| 4b | k16 | 17,674 / 15,094 / 5,305, flushed 150, 1 re-key, cross 125 = akita |
| 4b | k1 | 11,573 / 21,195 / 11,435, flushed 2,133, 31 re-keys, cross 807 = akita |
| 4b | k16 no flush | 289 mismatches, LEDR9 FAIL (same as Phase 4b) |
| 4b | SDRAM model | 0 timing violations |
| 5 | SW4 = 0 | 3,164 decisions, 0 score / 0 alarm differences, attack 12/12 at round 1, benign any 24, fill 4/8, signature A98302 |
| 5 | SW4 = 1 | same scores and signature; benign any **10**, benign final 8, fill latency sum 480 (round 60) |
| 5 | SW8 honeypot off | 1,700 / 930 differences, 0 attacks caught, LEDR0 off (expected) |
| 5 | SW4 + SW9 | 808 / 24 differences, LEDR0 off (expected) |
| all | KEY1 / KEY2 names | `P   2`, `P  4b`, `P   5` shown correctly |

Logs: `logs/sim_t2.log`, `logs/sim_t4b.log`, `logs/sim_t5.log`. Every number matches its golden source: **0 failures**.

## 5. Compile results (Quartus Prime Lite 25.1)

| Item | Value |
|---|---|
| Logic | 4,448 ALMs (14 %), 4,940 registers |
| Memory | **374 / 397 M10K (94 %)**, 2.95 Mbit |
| DSP | 23 / 87 (26 %) |
| Timing at 50 MHz | met in every corner: worst setup slack **+0.20 ns** (slow 0 °C), hold +0.11 ns, TNS 0 |
| Critical warnings | 0 |
| Pins | 106; every location checked against the fitter's `.pin` file: **0 differences** |
| Unconstrained | only the JTAG pins `altera_reserved_tdi/tms/tdo` (normal) |
| Output | `output_files/p6_demo.sof`, uploaded with the Quartus Programmer (GUI) |

**Note on timing:** the margin is positive but thin (+0.20 ns; Phase 4b alone had +1.20 ns). It is valid as it is. The planned fix, if more margin is wanted, is to pipeline the TLB 8-way compare. That is optional, and worth doing before writing the design to flash.

## 6. Open items

1. The board results in section 7 were read over JTAG. The button-by-button demo in `DEMO_SCRIPT.md` is checked in simulation (`tb/tb_p6.v` presses the buttons and reads the HEX).
2. Optional: pipeline the TLB compare for more timing margin.
3. Boot from flash: convert `.sof` → `.jic` for the board's EPCQ flash, program it, power-cycle and confirm that the design starts without a host PC. Check the flash device and the MSEL switch setting in the DE1-SoC manual first.

## 7. Board results (read over JTAG by `board_tests_p6.tcl`)

`p6_demo.sof` was programmed with the Quartus Programmer (GUI, device 5CSEMA5 @2, 100 % successful). Then `run_tests_p6.bat` drove the three JTAG instances (P2, P4B, P5) and read back every counter. `tools/parse_board_p6.py` compared each value with akita and the PoC (full output in `logs/board_check_p6.txt`): **ALL MATCH**, 0 differences.

| Test | Cases run on the board | Result |
|---|---|---|
| 2 | normal, SW9 fault, normal again | 9,496 checked, 0 errors, signature 4F6B; fault 2,450 errors / F438 (caught) |
| 4b | k off, k16, k8, k4, k2, k1 | hits, misses, victim misses, re-keys, flushed and cross-tenant = akita for every k; 0 mismatches, 0 walk errors, walk 50/50/56 cycles |
| 4b | no flush (k16), bad leaf | 289 mismatches / 9,776 walk errors: both caught, as in Phase 4b |
| 4b | run time (cycles) | off 895,998 · k16 993,165 (+10.8 %) · k8 1,152,104 · k4 1,272,475 · k2 1,310,668 · k1 1,317,301 (+47.0 %) |
| 5 | all 16 switch settings (8 faults × SW4 up/down) + normal again | every counter and signature = model; SW4 = 0: benign any 24, final 12; SW4 = 1: benign any 10, final 8; attack 12/12 at round 1 in both |
| 5 | 52 per-run records | 0 field differences |

All Phase 2, 4b and 5 results reproduce exactly in the merged design. Phase 4b on its own board run checked all six k values too, and they are identical here.
