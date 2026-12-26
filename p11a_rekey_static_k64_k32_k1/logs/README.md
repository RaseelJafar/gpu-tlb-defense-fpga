# Phase 11 logs (build 11a)

Builds 11b to 11e have the same files for their own settings.

| File | What it is |
|---|---|
| `board_results_p11.txt` | Raw JTAG readout of `run_tests_p11.bat`: a header with the cable, the device and the `P11` instance, then for each setting one `cfg<N>` line (the 505-bit probe word in hex: all counters, pass, cfg and the signature) and one `rec<N> <round>` line per round (the round record, and for attack runs the 32 probe words of that round, 8 sets × 4 bits each) |
| `check_board_p11.txt` | Output of `check_board_p11.bat`: one line per setting, `ALL MATCH` at the end |
| `board_probe_<cfg>.csv` | The board's probe matrices, written by `tools/check_board_p11.py` for the attack runs (same layout as `golden/probe_<cfg>.csv`) |
| `sim.log` | `RESULT` lines of the simulation of every setting of this build; `python3 tools/check_sim_p11.py . logs/sim.log` gives `ALL OK` (run from the build folder, with the `sim_probe_<cfg>.csv` files it wrote) |
| `tests_p11.log` | Console output of `quartus_stp` while the tests ran |
| `compile.log` | Quartus compile output |
| `DONE.txt`, `TESTS_DONE.txt` | Exit codes of `compile_p11.bat` and `run_tests_p11.bat` |

The run cycles on the board differ from the simulation by up to a few hundred cycles (under 0.03 %), most likely from SDRAM refresh timing on the real chip. The checks compare the logical results (every counter, the signature and the matrices), which are exact.
