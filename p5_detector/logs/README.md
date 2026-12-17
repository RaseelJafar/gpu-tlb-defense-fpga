# Phase 5 logs

| File | What it is |
|---|---|
| `board_results.txt` | **The board measurement.** Raw readout by `board_tests.tcl`: 9 mode lines (normal, 7 fault combinations, normal again) and 168 per-run record lines, each `label sources_hex probe_hex`. Decode with `python3 tools/parse_board.py logs/board_results.txt` |
| `repeat_p19.txt`, `repeat.log` | Output of the clock-domain-crossing diagnostic (`repeat_p19.tcl`): one run with the period-19 fault, 30 re-reads, one normal run, 30 re-reads |
| `tb_faults.log` | Testbench counters for all 8 switch settings (`run_p5.sh +faults`) |
| `tb_runs.csv` | Testbench per-run records: `run, first, first60, final_alarm, final_score, rounds` (overwritten by every simulation) |
| `cables.txt`, `program.log`, `tests.log` | Cable list, upload log and test-script log from `board_run.bat` |
| `compile.log` | Quartus compile output (2.7 MB, kept as evidence for resources and timing) |
| `DONE.txt`, `BOARD_DONE.txt`, `REPEAT_DONE.txt` | Exit-code markers from the `.bat` scripts |
