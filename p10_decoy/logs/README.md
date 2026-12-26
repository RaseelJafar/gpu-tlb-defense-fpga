# Phase 10 logs

| File | What it is |
|---|---|
| `board_results_p10.txt` | **The board measurement.** Raw readout by `board_tests_p10.tcl`: one `cfg` line per setting (the probe word with all counters), then one `prb` line per fingerprint with its 256-set probe row (16 words of 16 × 4 bits) |
| `check_board_p10.txt` | Output of `python3 tools/check_board_p10.py logs/board_results_p10.txt`: every counter and every probe row compared with the model. Ends with `ALL MATCH` |
| `board_probe_<cfg>.csv` | The board's probe matrix for each setting, decoded by the checker (same layout as `golden/probe_<cfg>.csv`) |
| `metrics_board.txt` | Output of `python3 tools/metrics_p10.py <PoC folder> logs board_probe_`: attacker accuracy, redirection to the decoy site and audit AUC, scored on the board's matrices with the PoC's own models |
| `sim.log` | `RESULT` lines of the simulation of all 9 settings; `python3 tools/check_sim_p10.py logs/sim.log` gives `ALL OK` (run from the phase folder, with the `sim_probe_<cfg>.csv` files it wrote) |
| `tests_p10.log`, `compile.log` | `quartus_stp` log of the test script and the Quartus compile output |
| `DONE.txt`, `TESTS_DONE.txt` | Exit-code markers of the `.bat` scripts |
