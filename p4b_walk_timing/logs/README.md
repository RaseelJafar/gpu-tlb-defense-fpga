# Phase 4b logs

| File | What it is |
|---|---|
| `board_results.txt` | **The board measurement.** Raw readout of the 10 tests by `board_tests.tcl`: one line per test, `label sources_hex probe_hex`. Probe = 16 × 24-bit counters (LSB first, in SW3:0 order), then run count and flags (layout in [docs/modules/board-tops.md](../../docs/modules/board-tops.md)) |
| `board_results_run1.txt` | An earlier identical run of the same tests (byte-identical to `board_results.txt`) |
| `cables.txt` | `quartus_pgm -l` output: the cable and JTAG devices found |
| `program.log` | `quartus_pgm` upload log |
| `tests.log` | `quartus_stp` log of the test script |
| `compile.log` | Quartus compile output |
| `DONE.txt`, `BOARD_DONE.txt` | Exit codes written by `compile_p4b.bat` and `board_run.bat` |
