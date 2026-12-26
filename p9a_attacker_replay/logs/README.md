# Phase 9 logs (build 9a)

| File | What it is |
|---|---|
| `board_results_p9.txt` | **The board measurement.** Raw readout by `board_tests_p9.tcl`: one line per setting with the probe word (all counters), then for each run its round records, fill matrix and probe matrix |
| `check_board_p9.txt` | Output of `check_board_p9.bat`: every counter compared with the model, and both matrices of every run compared with the model and with MGPUSim. Ends with `ALL MATCH` |
| `board_fills_<cfg>.csv`, `board_probe_<cfg>.csv`, `board_rounds_<cfg>.json` | The board's fill matrix, probe matrix and round records, decoded by the checker |
| `recoverable_board.txt` | Recoverable shares computed from the board's probe matrices by `tools/recoverable_p9.py` |
| `sim.log` | `RESULT` lines of `sh run_sim.sh +cfgs=0,16`; `python3 tools/check_sim_p9.py . logs/sim.log` gives `ALL OK` |
| `tests_p9.log`, `compile.log` | `quartus_stp` log of the test script and the Quartus compile output |
| `DONE.txt`, `TESTS_DONE.txt` | Exit-code markers of the `.bat` scripts |

Builds 9b and 9c keep the same files in their own `logs/`.
