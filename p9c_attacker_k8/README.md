# Phase 9c: the attacker's view at k = 8

Build 9c of Phase 9. The phase, the design, the controls and the results of all three builds are described in [../p9a_attacker_replay/README.md](../p9a_attacker_replay/README.md), and the full write-up is [../p9a_attacker_replay/PHASE9_SUMMARY.md](../p9a_attacker_replay/PHASE9_SUMMARY.md).

This build replays MGPUSim's own live re-key probe run with a re-key every 8 rounds (50,917 events). The re-keys happen where MGPUSim did them, and every set and flush count is checked against akita's. The RTL, tools and scripts are the same as in 9a; only the ROMs, the golden data, the MGPUSim reference files and the logs differ.

| Path | What it is |
|---|---|
| `rom/`, `golden/` | This build's event ROM and the model's matrices for `cfg` 8 (layouts in [9a's rom/](../p9a_attacker_replay/rom/README.md) and [golden/](../p9a_attacker_replay/golden/README.md)) |
| `mgpusim_ref/` | MGPUSim's probe matrix, fill matrix and summary for k = 8 and for no re-key ([format](../p9a_attacker_replay/mgpusim_ref/README.md)) |
| `logs/` | Board readout and its check (`check_board_p9.txt`: `ALL MATCH`), simulation, compile and test-script logs ([format](../p9a_attacker_replay/logs/README.md)) |

**Board result:** victim view (`cfg` 8) and attacker view (`cfg` 24) both give 81 rounds, 50,820 victim walks and a probe contention of 441. The attacker view alarms in every round from round 1, with 0 false alarms. Both matrices are identical to MGPUSim's.

**Run:** `sh run_sim.sh +cfgs=8` then `python3 tools/check_sim_p9.py . sim.log` (about 2 minutes). On the board, set SW7:5 = 100 and press KEY0: mismatches `000000`, rounds `000051` (81), victim walks `00C684` (50,820), probe `0001B9` (441), LEDR0 on. Scripted: `run_tests_p9.bat`, then `check_board_p9.bat`.
