# Phase 9 golden data (build 9a)

Written by `tools/pack_p9.py`, which runs the bit-exact model of the replay with the attacker (`tools/p9loop.py`). One set of files per k, named by its victim-view `cfg` (0 off, 2 k1, 12 k32, 14 k64; 9b has 10 = k16, 9c has 8 = k8). The attacker-view settings (`cfg` + 16) have the same matrices.

| File | Contents |
|---|---|
| `fills_<cfg>.csv` | Victim fill matrix: one row per round, 256 columns (one per set). Same layout as MGPUSim's `*_victim_fills.csv` |
| `probe_<cfg>.csv` | Probe contention matrix: one row per round, 256 columns, each cell = attacker regions of that set evicted in that round (0 to 8). Same layout as MGPUSim's `*_matrix.csv` |
| `rounds_<cfg>.json` | One record per round: round, victim walks, flushed entries, detector score, alarm, key epoch, probe total |

Both matrices equal MGPUSim's for every k (`mgpusim_ref/`), and the board's equal these (`tools/check_board_p9.py`).
