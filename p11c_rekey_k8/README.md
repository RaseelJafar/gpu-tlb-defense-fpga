# Phase 11c: attack at k = 8, benign at k = 32

Build 11c of Phase 11. The phase, the design, the controls and the results of all five builds are described in [../p11a_rekey_static_k64_k32_k1/README.md](../p11a_rekey_static_k64_k32_k1/README.md), and the full write-up is [../p11a_rekey_static_k64_k32_k1/PHASE11_SUMMARY.md](../p11a_rekey_static_k64_k32_k1/PHASE11_SUMMARY.md).

This build replays MGPUSim's own run with the attacker and a re-key every 8 rounds (50,917 events), and MGPUSim's benign GEMM with a re-key every 32 rounds (6,343 events). The RTL, testbench, tools and scripts are the same as in 11a; only the ROMs, the golden data and the logs differ.

| Path | What it is |
|---|---|
| `rom/`, `golden/` | This build's event ROM and the model's results for the settings in `rom/cfgs.txt` (layouts in [11a's rom/](../p11a_rekey_static_k64_k32_k1/rom/README.md) and [golden/](../p11a_rekey_static_k64_k32_k1/golden/README.md)) |
| `logs/` | Board readout and its check (`check_board_p11.txt`: `ALL MATCH`), simulation, compile and test-script logs ([format](../p11a_rekey_static_k64_k32_k1/logs/README.md)) |

**Board result:** under attack at k = 8, 81 rounds, 9 re-keys and 50,820 victim walks (50,821 with the decoy: one recorded hit missed because of the decoy); the attacker's channel alarms in all 81 rounds. Probe contention 441 with the decoy off (identical to Phase 9c's matrix) and 6,441 / 11,481 / 22,489 with the decoy. Benign at k = 32, 2 re-keys, 6,266 walks, no alarm.

**Run:** `sh run_sim.sh +cfgs=12,9` then `python3 tools/check_sim_p11.py . sim.log` (about 3 minutes). On the board, set SW4 = 1 and SW7:5 = 100 and press KEY0: mismatches `000000`, rounds `000051` (81), victim walks `00C684` (50,820), probe `0001B9` (441), LEDR0 on. Scripted: `run_tests_p11.bat`, then `check_board_p11.bat`.
