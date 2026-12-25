# Phase 8 logs (build A)

| File | What it is |
|---|---|
| `board_results_p8.txt` | **The board measurement.** Raw readout by `board_tests_p8.tcl` for the 26 settings of build A: one `cfg` line per setting (probe word with all counters) and one `rec` line per round (round record and that round's 256 fill counts) |
| `board_check_p8.txt` | Output of `python3 tools/check_board_p8.py logs/board_results_p8.txt`: every counter and every fill matrix compared with the model. Ends with `ALL MATCH` and `MATRICES ALL MATCH`. The checker also writes `board_matrix_<cfg>.csv`, `board_rounds_<cfg>.json` and `board_results_p8_parsed.txt` here |
| `sim_a.log` | `RESULT` lines of `sh run_sim.sh +cfgs=1,11` (exact static and exact k16); `python3 tools/check_sim_p8.py logs/sim_a.log` gives `ALL MATCH` |
| `tests_p8.log` | `quartus_stp` log of the test script |
| `compile.log` | Quartus compile output of build A |
| `DONE.txt`, `TESTS_DONE.txt`, `ALL_DONE.txt` | Exit-code markers of the `.bat` scripts |

Builds B, C and D keep the same files in their own `logs/`.
