# Phase 4b: page walks timed on real SDRAM (test T6)

**Proves:** on every TLB miss the board does a real 4-level page walk in its 64 MB SDRAM and the TLB waits for it, so the cost of re-keying is **measured on the chip**, not assumed. A page walk takes **50 cycles = 1.0 µs**; re-keying every 16 rounds costs **+10.85 %** run time.
**Status:** simulation PASS · compiled · all 10 board tests PASS, read over JTAG. Full write-up: [PHASE4B_SUMMARY.md](PHASE4B_SUMMARY.md). Switch-by-switch guide: [BOARD_GUIDE.md](BOARD_GUIDE.md).

```mermaid
flowchart LR
    TR["trace ROM"] --> KI["keyed_index"] --> TLB["tlb_region<br/>(Phase 4 + flush)"]
    TLB -- "miss: stall" --> PW["pt_walker<br/>L0 → L1 → L2 → L3"]
    PW --> SC["sdram_ctrl"] <--> SD[("SDRAM 64 MB")]
    PW -- "leaf checked" --> TLB
    TLB --> CNT["16 counters:<br/>walks, walk time,<br/>run time, ..."]
    CNT --> HEX["HEX"]
    CNT --> JT["JTAG probes 'P4B'"]
```

## Files

| Path | What it is |
|---|---|
| `rtl/sdram_ctrl.v` | Closed-page SDRAM controller. [Module page](../docs/modules/sdram_ctrl.md) |
| `rtl/pt_walker.v` | Writes the page tables, then walks them. [Module page](../docs/modules/pt_walker.md) |
| `rtl/top_p4b.v` | Phase 4 top + PLL + SDRAM + walker + timing counters + JTAG Sources & Probes |
| `rtl/tlb_region.v`, `rtl/keyed_index.v` | Unchanged from Phase 4 |
| `tb/sdram_model.v` | Behavioural SDRAM model with board-like delays and datasheet timing checks |
| `tb/tb_p4b.v`, `run_t6.sh` | T6 simulation: 6 runs including 2 faults |
| `vectors/` | Identical copies of the Phase 4 golden data ([format](../p4_rekey_flush/vectors/README.md)) |
| `tools/` | Identical copies of the Phase 4 export and pack tools |
| `p4b_walk_timing.qpf/.qsf/.sdc`, `compile_p4b.bat` | Quartus project (106 pins: 67 board + 39 SDRAM), compile-only script |
| `board_run.bat`, `board_tests.tcl` | Upload over JTAG, then run the 10 board tests and save every counter |
| `tests_all.bat`, `board_tests_all.tcl` | Every fault combination for every k (48 cases). **Written but not run on the board** |
| `logs/` | Compile, upload and board readouts. See [logs/README.md](logs/README.md) |
| `BOARD_GUIDE.md` | Every key, switch, LED and display of this design, with expected values |

## Run

**Simulate:** `sh run_t6.sh` (about 2.5 minutes). Expected:

```
k= 0 : mism=0 ... walks=13185 walkErr=0 walk avg/min/max=50/50/56 ...
...
SDRAM model: 671792 ACT, 393228 reads, 278564 writes, 24200 refreshes, 0 timing violations
T6-sim: PASS
```

**On the board, by hand:** upload `output_files/p4b_walk_timing.sof`, set SW9 = SW8 = SW7 = 0, choose k with SW6:4, press KEY0. The first run also writes the page tables (LEDR5, 28 ms). Read with SW3:0:

| SW3:0 | Value | k off | k = 16 | k = 4 | k = 1 |
|---|---|---|---|---|---|
| 0 | mismatches | `000000` | `000000` | `000000` | `000000` |
| 4 | walks | `003381` | `003AF6` | `005049` | `0052CB` |
| 5 | walk errors | `000000` | `000000` | `000000` | `000000` |
| 6 | avg walk cycles | `000032` (50) | `000032` | `000032` | `000032` |
| 8 | max walk cycles | `000038` (56) | `000038` | `000038` | `000038` |
| 9 | run cycles | ≈ `0DABA4` | ≈ `0F2775` | ≈ `136ABE` | ≈ `141954` |

"≈": counts must match exactly; cycle totals vary by a few hundred cycles because the SDRAM refresh timer starts at power-up. If walk errors are not 0 with SW7 down, try SW8 up (later read capture).

**On the board, scripted:** double-click `board_run.bat`. It uploads the design and writes all 10 tests to `logs/board_results.txt`.

## Results (board)

| k | Walks | Run time | Slowdown vs off |
|---|---|---|---|
| off | 13,185 | 17.92 ms | — |
| 16 | 15,094 | 19.87 ms | +10.85 % |
| 8 | 18,214 | 23.04 ms | +28.5 % |
| 4 | 20,553 | 25.45 ms | +42.0 % |
| 2 | 21,225 | 26.21 ms | +46.3 % |
| 1 | 21,195 | 26.34 ms | +47.0 % |

Faults caught: no flush → 289 mismatches; late SDRAM capture → 13,185 walk errors; bad leaves → 9,776 walk errors (exactly tenant 2's misses). 2,202 ALMs (7 %), 266 M10K, setup slack +1.20 ns.

**Why +10.85 % and not MGPUSim's +1.07 %:** the trace runs translations back to back with no compute in between, so walks are 74 to 82 % of the run. On a real GPU the same extra walks are a much smaller share. This is an upper bound.
