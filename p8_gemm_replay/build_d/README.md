# Phase 8, build D: exact k2 stream

One of the four Phase 8 builds (see [../README.md](../README.md#four-builds)). It uses the RTL in `../rtl/` and holds only the exact recording of MGPUSim's k = 2 run (36,301 events, fills, round ends and re-keys only), because all eight recordings do not fit in one FPGA.

| Path | What it is |
|---|---|
| `p8_gemm_replay.qpf/.qsf/.sdc`, `compile_p8.bat` | Quartus project of this build (the `.qsf` sets `NEV` for its ROM size) |
| `rom/`, `golden/` | This build's event ROM, expected totals and model fill matrix ([format](../rom/README.md)) |
| `tools/` | Copies of the Phase 8 tools, so the checker runs from this folder |
| `run_tests_p8.bat`, `board_tests_p8.tcl` | Run this build's settings over JTAG. They do not program the board |
| `logs/` | Board readout, its check (`board_check_p8.txt`: `ALL MATCH`, `MATRICES ALL MATCH`), compile and test-script logs |

On the board, select exact mode with k = 2 (SW4 = 1, SW7:5 as in the main README). Any other k gives 0 rounds and LEDR9, because its stream is in another build.
