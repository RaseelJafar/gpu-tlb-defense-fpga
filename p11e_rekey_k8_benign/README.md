# Phase 11e: benign at k = 8

Build 11e of Phase 11. The phase, the design, the controls and the results of all five builds are described in [../p11a_rekey_static_k64_k32_k1/README.md](../p11a_rekey_static_k64_k32_k1/README.md), and the full write-up is [../p11a_rekey_static_k64_k32_k1/PHASE11_SUMMARY.md](../p11a_rekey_static_k64_k32_k1/PHASE11_SUMMARY.md).

This build replays MGPUSim's benign GEMM with a re-key every 8 rounds (18,823 events), with the decoy off and at strength 1. The RTL, testbench, tools and scripts are the same as in 11a; only the ROMs, the golden data and the logs differ.

| Path | What it is |
|---|---|
| `rom/`, `golden/` | This build's event ROM and the model's results for the settings in `rom/cfgs.txt` (layouts in [11a's rom/](../p11a_rekey_static_k64_k32_k1/rom/README.md) and [golden/](../p11a_rekey_static_k64_k32_k1/golden/README.md)) |
| `logs/` | Board readout and its check (`check_board_p11.txt`: `ALL MATCH`), simulation, compile and test-script logs ([format](../p11a_rekey_static_k64_k32_k1/logs/README.md)) |

**Board result:** 9 re-keys, 89 flushed entries and 18,738 victim walks, the same as MGPUSim's run; no alarm and no decoy entries. The run takes 1,851,666 cycles (+123 % against no re-keying).

**Run:** `sh run_sim.sh +cfgs=8` then `python3 tools/check_sim_p11.py . sim.log` (about 1 minute). On the board, set SW7:5 = 100 (other switches down) and press KEY0: mismatches `000000`, victim walks `004932` (18,738), re-keys (SW3:0 = 4) `000009`, LEDR0 on. Scripted: `run_tests_p11.bat`, then `check_board_p11.bat`.
