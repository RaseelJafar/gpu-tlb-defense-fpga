# Board top modules

Each phase has one top-level module that connects the block under test to the board: golden ROMs, a control state machine, counters, the HEX displays and the LEDs. All tops share the same board ports and a `hex7seg` helper (hex digit → active-low 7-segment).

| Top | Phase | Extra parameters | Extra ports |
|---|---|---|---|
| `t0_smoke` | 0 | — | only `HEX0`, `HEX1` |
| `top_de1soc` | 2 | `NV` = 9496 vectors, `NK` = 16 keys, `DB_BITS` = 19 | — |
| `top_p3` | 3 | `NA` = 32768 accesses, `NK` = 16, `KEY_P1` = 3, `KEY_P2` = 7, `DB_BITS` | — |
| `top_p4` | 4 | `NA`, `NE` = 32 epoch keys, `SLICE_B` = 10 (round = 2¹⁰ accesses), `DB_BITS` | — |
| `top_p4b` | 4b | as Phase 4, plus `INIT_WAIT` = 10000 | 39 SDRAM pins (`DRAM_*`) |
| `top_p5` | 5 | — (parameters live in `p5_core`) | — |

**Common board ports:** `CLOCK_50`, `KEY[3:0]` (active low), `SW[9:0]`, `LEDR[9:0]`, `HEX0` … `HEX5` (active low segments).

`DB_BITS` = 19 sets the button debounce to 2¹⁹ cycles = 10.5 ms.

## Controls by phase

| Control | Phase 2 | Phase 3 | Phase 4 | Phase 4b | Phase 5 |
|---|---|---|---|---|---|
| KEY0 | start | start (clears TLB) | start | start | run all 168 runs |
| KEY1 | clear | clear | clear | clear | — |
| Counter select | SW1:0 → HEX3..0 | SW2:0 → HEX5..0 | SW3:0 | SW3:0 | SW3:0 |
| SW6:4 | — | — | k: 0 off, 1 k1, 2 k2, 3 k4, 4 k8, 5 k16 | same | — |
| SW7 | — | — | — | fault: bad leaf | fault: no mean removal |
| SW8 | — | 1 = keyed map | — | SDRAM late capture | fault: honeypot off |
| SW9 | fault: row0 bit0 cleared | fault: always evict way 0 | fault: no flush | fault: no flush | fault: slice period 19 |
| LEDR0 / LEDR9 | PASS / FAIL | PASS / FAIL | PASS / FAIL | PASS / FAIL | PASS / FAIL |

Switches are sampled when KEY0 is pressed. Each phase README and summary lists every counter code and the value to expect.

## JTAG readout (Phases 4b and 5)

`top_p4b` and `top_p5` include an Intel In-System Sources & Probes block (`altsource_probe`). A host Tcl script (`board_tests.tcl`, run by `board_run.bat`) sets the sources like switches, presses start, waits and reads all counters, so no number is typed by hand.

| Instance | Probe bits | Source bits | Layout |
|---|---|---|---|
| `P4B` | 400 | 9 | 16 × 24-bit counters [383:0], run count [391:384], done 392, pass 393, fail 394, pt_ok 395, sd_init_done 396, mode [399:397]. Sources: [0] remote, [1] start, [2] clear, [5:3] k, [6] no flush, [7] bad leaf, [8] late capture |
| `P5` | 469 | 14 | 14 × 24-bit counters [335:0], cycles [367:336], signature [399:368], run record [452:400], done 453, pass 454, fail 455, busy 456, faults [459:457], last alarm 460, run count [468:461]. Sources: [0] remote, [1] start, [10:3] run index, [13:11] {period19, hpoff, nomean} |

All JTAG sources go through a 2-flop synchroniser before the 50 MHz logic uses them (see [../bugs-and-lessons.md](../bugs-and-lessons.md) for why).

Because `altsource_probe` is an Intel IP, `top_p4b` and `top_p5` compile only in Quartus. The Icarus testbenches drive the core directly (`tb_p4b.v` uses `-DSIM`; `tb_p5.v` instantiates `p5_core`).
