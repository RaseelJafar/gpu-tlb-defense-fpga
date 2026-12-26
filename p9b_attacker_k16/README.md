# Phase 9b: the attacker's view at k = 16

Build 9b of Phase 9. The phase, the design, the controls and the results of all three builds are described in [../p9a_attacker_replay/README.md](../p9a_attacker_replay/README.md), and the full write-up is [../p9a_attacker_replay/PHASE9_SUMMARY.md](../p9a_attacker_replay/PHASE9_SUMMARY.md).

This build replays MGPUSim's own live re-key probe run with a re-key every 16 rounds (49,443 events). The re-keys happen where MGPUSim did them, and every set and flush count is checked against akita's. The RTL, tools and scripts are the same as in 9a; only the ROMs, the golden data, the MGPUSim reference files and the logs differ.

| Path | What it is |
|---|---|
| `rom/`, `golden/` | This build's event ROM and the model's matrices for `cfg` 10 (layouts in [9a's rom/](../p9a_attacker_replay/rom/README.md) and [golden/](../p9a_attacker_replay/golden/README.md)) |
| `mgpusim_ref/` | MGPUSim's probe matrix, fill matrix and summary for k = 16 and for no re-key ([format](../p9a_attacker_replay/mgpusim_ref/README.md)) |
| `logs/` | Board readout and its check (`check_board_p9.txt`: `ALL MATCH`), simulation, compile and test-script logs ([format](../p9a_attacker_replay/logs/README.md)) |

**Board result:** victim view (`cfg` 10) and attacker view (`cfg` 26) both give 80 rounds, 49,357 victim walks and a probe contention of 428. The attacker view alarms in every round from round 1, with 0 false alarms. Both matrices are identical to MGPUSim's.

**Run:** `sh run_sim.sh +cfgs=10` then `python3 tools/check_sim_p9.py . sim.log` (about 2 minutes). On the board, set SW7:5 = 101 and press KEY0: mismatches `000000`, rounds `000050` (80), victim walks `00C0CD` (49,357), probe `0001AC` (428), LEDR0 on. Scripted: `run_tests_p9.bat`, then `check_board_p9.bat`.
