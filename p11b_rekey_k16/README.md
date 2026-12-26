# Phase 11b: the operating point, k = 16

Build 11b of Phase 11. The phase, the design, the controls and the results of all five builds are described in [../p11a_rekey_static_k64_k32_k1/README.md](../p11a_rekey_static_k64_k32_k1/README.md), and the full write-up is [../p11a_rekey_static_k64_k32_k1/PHASE11_SUMMARY.md](../p11a_rekey_static_k64_k32_k1/PHASE11_SUMMARY.md).

This build replays MGPUSim's own runs with a re-key every 16 rounds, with the attacker (49,443 events) and without it (10,505 events), at decoy strengths off, 0.5, 1 and 2 under attack, and off and 1 benign. The RTL, testbench, tools and scripts are the same as in 11a; only the ROMs, the golden data and the logs differ.

| Path | What it is |
|---|---|
| `rom/`, `golden/` | This build's event ROM and the model's results for the settings in `rom/cfgs.txt` (layouts in [11a's rom/](../p11a_rekey_static_k64_k32_k1/rom/README.md) and [golden/](../p11a_rekey_static_k64_k32_k1/golden/README.md)) |
| `logs/` | Board readout and its check (`check_board_p11.txt`: `ALL MATCH`), simulation, compile and test-script logs ([format](../p11a_rekey_static_k64_k32_k1/logs/README.md)) |

**Board result:** under attack, 80 rounds, 4 re-keys and 49,357 victim walks; the attacker's channel alarms in all 80 rounds from round 1, the victim's channel never. The probe contention is 428 with the decoy off (the matrix is identical to Phase 9b's) and 6,353 / 11,330 / 22,197 with the decoy at strength 0.5 / 1 / 2, so 93.3 / 96.2 / 98.1 % of it is fake. Benign, 4 re-keys, 10,426 walks, no alarm and no decoy entries.

**Run:** `sh run_sim.sh +cfgs=10,11` then `python3 tools/check_sim_p11.py . sim.log` (about 3 minutes). On the board, set SW4 = 1 and SW7:5 = 101 and press KEY0: mismatches `000000`, rounds `000050` (80), victim walks `00C0CD` (49,357), probe `0001AC` (428), LEDR0 on. Scripted: `run_tests_p11.bat`, then `check_board_p11.bat`.
