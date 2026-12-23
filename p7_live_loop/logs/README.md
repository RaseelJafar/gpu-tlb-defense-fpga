# Phase 7 logs

| File | What it is |
|---|---|
| `board_results_p7.txt` | **The board measurement.** Raw readout by `board_tests_p7.tcl`: one line per setting, `cfg<n> sources_hex probe_hex`, for all 64 settings. Probe layout: [docs/modules/board-tops.md](../../docs/modules/board-tops.md#jtag-readout-phases-4b-5-6-and-7) |
| `board_results_p7_parsed.txt` | The same readout decoded into `RESULT` lines by `tools/check_board_p7.py` |
| `board_check_p7.txt` | Output of `python3 tools/check_board_p7.py logs/board_results_p7.txt`: every setting compared with `rom/expected.json`. Ends with `ALL MATCH` |
| `sim_d.log`, `sim_e.log` | Simulation output (`RESULT` lines) for 9 settings: 5, 21, 29, 13, 53 and 37, 61, 45, 0. A new run gives the same lines |
| `pack_p7.log` | Output of `tools/pack_p7.py`: the expected totals of every setting |
| `tests_p7.log` | `quartus_stp` log of the test script |
| `compile.log` | Quartus compile output (9.8 MB, kept as evidence for resources and timing) |
| `DONE.txt`, `TESTS_DONE.txt` | Exit codes written by `compile_p7.bat` and `run_tests_p7.bat` |
