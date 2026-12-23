# Phase 6 logs

| File | What it is |
|---|---|
| `board_results_p6.txt` | **The board measurement.** Raw readout by `board_tests_p6.tcl`: one line per test, `unit label sources_hex probe_hex`, for the instances `P2`, `P4B` and `P5`, plus the 52 per-run records of test 5. Probe layouts: [docs/modules/board-tops.md](../../docs/modules/board-tops.md#jtag-readout-phases-4b-5-6-and-7) |
| `board_check_p6.txt` | Output of `python3 tools/parse_board_p6.py logs/board_results_p6.txt`: every board value compared with akita and the PoC model. Ends with `ALL MATCH` |
| `sim_t2.log`, `sim_t4b.log`, `sim_t5.log` | Output of `sh run_sim.sh +t2`, `+t4b` and `+t5` (Icarus Verilog). A new run gives the same output; in `sim_t2.log` only the testbench line number on the last line differs by one, from an earlier copy of `tb_p6.v` |
| `pack_p5.log` | Output of `tools/pack_p6_p5.py`: ROM sizes and the expected counters for all 16 switch settings |
| `tests_p6.log` | `quartus_stp` log of the test script |
| `compile.log` | Quartus compile output (11 MB, kept as evidence for resources and timing) |
| `DONE.txt`, `TESTS_DONE.txt` | Exit codes written by `compile_p6.bat` and `run_tests_p6.bat` |
