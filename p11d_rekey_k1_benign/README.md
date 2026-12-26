# Phase 11d: benign at k = 1

Build 11d of Phase 11. The phase, the design, the controls and the results of all five builds are described in [../p11a_rekey_static_k64_k32_k1/README.md](../p11a_rekey_static_k64_k32_k1/README.md), and the full write-up is [../p11a_rekey_static_k64_k32_k1/PHASE11_SUMMARY.md](../p11a_rekey_static_k64_k32_k1/PHASE11_SUMMARY.md).

This build replays MGPUSim's benign GEMM with a re-key every round (50,165 events), with the decoy off and at strength 1. It needs its own build because this one stream nearly fills the event ROM. The RTL, testbench, tools and scripts are the same as in 11a; only the ROMs, the golden data and the logs differ.

| Path | What it is |
|---|---|
| `rom/`, `golden/` | This build's event ROM and the model's results for the settings in `rom/cfgs.txt` (layouts in [11a's rom/](../p11a_rekey_static_k64_k32_k1/rom/README.md) and [golden/](../p11a_rekey_static_k64_k32_k1/golden/README.md)) |
| `logs/` | Board readout and its check (`check_board_p11.txt`: `ALL MATCH`), simulation, compile and test-script logs ([format](../p11a_rekey_static_k64_k32_k1/logs/README.md)) |

**Board result:** 77 re-keys, 427 flushed entries and 50,009 victim walks, the same as MGPUSim's run; no alarm on either channel and no decoy entries. The run takes 3,810,269 cycles, 4.6 times the run with no re-keying.

**Run:** `sh run_sim.sh +cfgs=2` then `python3 tools/check_sim_p11.py . sim.log` (about 2 minutes). On the board, set SW7:5 = 001 (other switches down) and press KEY0: mismatches `000000`, rounds `00004F` (79), victim walks `00C359` (50,009), re-keys (SW3:0 = 4) `00004D` (77), LEDR0 on. Scripted: `run_tests_p11.bat`, then `check_board_p11.bat`.
