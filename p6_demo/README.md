# Phase 6: one demo design with three board tests

**Proves:** the keyed set index (Phase 2), the TLB with live re-keying, flush and real page walks (Phase 4b), and the fused detector (Phase 5) all fit in **one** FPGA design, and each one still gives exactly the same answers as akita and the Python PoC. A demo can run every test from the board's buttons, with no re-programming between tests.
**Status:** simulation PASS · compiled, timing met · every board test matches, read over JTAG (`ALL MATCH`, 0 differences). Full write-up: [PHASE6_SUMMARY.md](PHASE6_SUMMARY.md). Step-by-step demo with the expected display for every step: [DEMO_SCRIPT.md](DEMO_SCRIPT.md).

```mermaid
flowchart LR
    BTN["KEY0 start<br/>KEY1 next test<br/>KEY2 show name<br/>KEY3 clear"] --> TOP["top_p6<br/>test select,<br/>HEX and LED mux"]
    TOP --> U2["p2_unit<br/>test 2: keyed index<br/>9,496 vectors"]
    TOP --> U4["p4b_unit<br/>test 4b: TLB + re-key + flush<br/>+ page walks, 32,768 accesses"]
    TOP --> U5["p5_unit<br/>test 5: fused detector<br/>3,164 decisions"]
    U4 <--> SD[("SDRAM 64 MB")]
    U2 --> JT["JTAG probes<br/>'P2', 'P4B', 'P5'"]
    U4 --> JT
    U5 --> JT
```

## The three tests

| Test | From | What it checks on the chip | Checked against |
|---|---|---|---|
| **2** | [Phase 2](../p2_board_test/) | Keyed set index: 9,496 addresses × 16 keys | akita `keyedMap` |
| **4b** | [Phase 4b](../p4b_walk_timing/), which covers Phases 3 and 4 | 256 × 8 TLB, re-key every k rounds, FlushPID, real 4-level page walks in SDRAM; 32,768 accesses | akita, access by access, for every k |
| **5** | [Phase 5](../p5_detector/), trimmed set | Fused detector (honeypot + rhythm + fusion) with both alarm rules (SW4) | PoC golden scores |

Test 4b with k = off is the Phase 3 published case, and with k = 1 … 16 it is Phase 4 plus the page walks, so Phases 3 and 4 need no test of their own.

KEY1 steps through the tests (2 → 4b → 5 → 2), and the HEX shows the name (`P   2`, `P  4b`, `P   5`) for about 2 s. Inside a test, the switches, HEX and LEDs mean exactly what they meant in that phase. LEDR7 blinks while the design runs.

## Making it fit

On their own, the three phases use 52 + 266 + 364 = 682 of the 397 on-chip memory blocks (M10K). The first merged compile ran out of blocks: Quartus moved the TLB into flip-flops and the fitter failed. Four changes made it fit, and none of them changes a result:

| Change | Before | After | Why the result is the same |
|---|---|---|---|
| Phase 4b trace word | 64 bits | 50 bits | Bits 37:31 were always 0, the tenant needs 1 bit, and each 4-bit akita outcome takes only 5 values, so 3 bits. `tools/pack_p6_4b.py` unpacks every word and compares it with the original (32,768 / 32,768) |
| Phase 2 vector word | 48 bits | 39 bits | Unused zero bits removed; same round-trip check (9,496 / 9,496) |
| Phase 5 data | 42 traces, 168 runs, 10,276 decisions | 13 traces, 52 runs, 3,164 decisions | Same golden scores and same model. The twiddle table stops at N = 80, a prefix of the Phase 5 table |
| TLB RAM | inferred | `(* ramstyle = "M10K" *)` | Keeps the TLB in memory blocks; no logic change |

The 13 detector traces keep every class: 8 benign (`v1_static`, which shows the round-8 false alarm, `v2_idle`, `v2_static`, `v2_k16`, `v2_k1`, `pf_idle`, `pf_k16`, `pf_k1`), 3 attack (`atk_static`, `atk_k16`, `atk_k1`, generated on chip) and 2 fill attack (`atkf_static`, `atkf_k16`).

**New switch in test 5:** SW4 chooses the alarm rule. SW4 down is the PoC rule (the rhythm layer counts from round 8). SW4 up uses a 60-round warm-up for the rhythm layer, the fix found in Phase 5. Scores and the signature do not change; only the alarms do.

## Files

| Path | What it is |
|---|---|
| `rtl/top_p6.v` | PLL, button and switch synchronisers, debounce, test select (KEY1), name display, HEX and LED mux, JTAG instance `P2`. [Module page](../docs/modules/board-tops.md#phase-6-one-design-for-three-tests) |
| `rtl/p2_unit.v` | The Phase 2 checker as a unit (39-bit vector ROM) |
| `rtl/p4b_unit.v` | The Phase 4b checker as a unit (50-bit trace ROM), JTAG instance `P4B` with the Phase 4b layout |
| `rtl/p5_unit.v` | The Phase 5 controls and readout as a unit, JTAG instance `P5` with the Phase 5 layout plus SW4 |
| `rtl/p5_core.v` | The Phase 5 detector. Changes: ROM depths are parameters, and a `warm` input selects the alarm rule. [Module page](../docs/modules/p5_core.md) |
| `rtl/keyed_index.v`, `rtl/sdram_ctrl.v`, `rtl/pt_walker.v` | Byte-identical copies from Phase 4b |
| `rtl/tlb_region.v` | The Phase 4b copy plus one line (`ramstyle = "M10K"`) |
| `tb/tb_p6.v`, `tb/p5_expect.vh`, `tb/sdram_model.v` | Testbench of the whole design: it presses the buttons and reads the HEX like a person. The SDRAM model is the Phase 4b one |
| `run_sim.sh` | Simulation script (Icarus Verilog) |
| `vectors/` | Golden data for tests 2 and 4b. See [vectors/README.md](vectors/README.md) |
| `rom/` | Trimmed detector ROMs and expected counters for test 5. See [rom/README.md](rom/README.md) |
| `tools/pack_p6_4b.py` | Repacks the Phase 2 and Phase 4b vectors into the narrower words, with a round-trip check |
| `tools/pack_p6_p5.py`, `tools/hwmodel.py` | Packs the trimmed detector set and computes every expected counter (`hwmodel.py` is the Phase 5 model, unchanged) |
| `tools/parse_board_p6.py` | Decodes the JTAG readout and compares every value with akita and the PoC |
| `p6_demo.qpf/.qsf/.sdc`, `compile_p6.bat` | Quartus project (106 pins: 67 board + 39 SDRAM), compile-only script |
| `run_tests_p6.bat`, `board_tests_p6.tcl` | Runs all tests over JTAG on the design already on the board. It does **not** program the board |
| `logs/` | Simulation, compile and board readouts. See [logs/README.md](logs/README.md) |
| `DEMO_SCRIPT.md` | The button-by-button demo with the expected HEX value for every step |

## Run

**Simulate** (Icarus Verilog 12, from this folder):

```sh
sh run_sim.sh +t2    # test 2,  under 1 s
sh run_sim.sh +t4b   # test 4b, about 3 min
sh run_sim.sh +t5    # test 5,  about 2.5 min
sh run_sim.sh        # all three
```

Each run ends with `T-P6 sim: PASS (0 failures)`. The output of each test matches `logs/sim_t2.log`, `logs/sim_t4b.log` and `logs/sim_t5.log`.

**Rebuild the ROMs** (optional, needs Python 3 with numpy and pandas):

```sh
python3 tools/pack_p6_4b.py ../p2_board_test/vectors/index_vectors.hex ../p4b_walk_timing/vectors/rekey_trace.hex vectors/
python3 tools/pack_p6_p5.py ../p5_detector/golden rom/
```

Both give files identical to the ones in `vectors/` and `rom/`.

**On the board, by hand:** compile (or use your own build), upload `output_files/p6_demo.sof` with the Quartus Programmer, then follow [DEMO_SCRIPT.md](DEMO_SCRIPT.md). The first values to expect:

| Test | Do | Expected HEX | LED |
|---|---|---|---|
| 2 | KEY0, all switches down | `FF0000` (no bad key, 0 errors) | LEDR0 PASS |
| 4b | KEY1 to `P  4b`, KEY0 with SW6:4 = 000 | `000000` (0 mismatches with akita) | LEDR0 PASS |
| 5 | KEY1 to `P   5`, KEY0 with all switches down | `000C5C` (3,164 decisions) | LEDR0 PASS |

**On the board, scripted:** with the design on the board, double-click `run_tests_p6.bat`. It writes every probe value to `logs/board_results_p6.txt`. Then:

```sh
python3 tools/parse_board_p6.py logs/board_results_p6.txt    # ends with "ALL MATCH"
```

## Results (board)

| Test | Cases | Result |
|---|---|---|
| 2 | normal, SW9 fault, normal again | 9,496 checked, 0 errors, signature `4F6B`. Fault: 2,450 errors, signature `F438` (caught) |
| 4b | k = off, 16, 8, 4, 2, 1 | Hits, misses, victim misses, re-keys, flushed entries and cross-tenant evictions equal akita for every k. 0 mismatches, 0 walk errors, walk 50 / 50 / 56 cycles (avg / min / max) |
| 4b | no flush (k = 16), bad leaf | 289 mismatches and 9,776 walk errors: both caught, as in Phase 4b |
| 5 | all 16 switch settings (8 fault combinations × SW4 up and down), then normal again | Every counter and signature equals the model. 0 score and 0 alarm differences. Attack runs flagged 12 / 12 at round 1 |
| 5 | 52 per-run records | 0 field differences |

Run time of test 4b, in cycles at 50 MHz: off 895,998 · k = 16 993,165 (+10.8 %) · k = 8 1,152,104 · k = 4 1,272,475 · k = 2 1,310,668 · k = 1 1,317,301 (+47.0 %). These agree with Phase 4b.

**Alarm rule (test 5):** with the PoC rule (SW4 down), 24 of the 32 benign runs alarm at some round and 12 still alarm at the end. With the 60-round warm-up (SW4 up), 10 alarm at some round and 8 at the end, while all 12 attack runs are still caught at round 1. The price is the slower fill attack: its 8 runs first alarm at round 60 instead of round 8.

**Resources:** 4,448 ALMs (14 %), 4,940 registers, **374 of 397 M10K (94 %)**, 23 DSP, 106 pins (0 differences from the `.pin` report). Timing met at 50 MHz in every corner, setup slack **+0.20 ns** (Phase 4b alone had +1.20 ns).

**Limits:** the design is still loaded as a volatile `.sof`; booting from the board's flash is done for the final design in [Phase 12](../p12_demo_flash/). The detector runs a trimmed set of 13 of the 42 Phase 5 traces.
