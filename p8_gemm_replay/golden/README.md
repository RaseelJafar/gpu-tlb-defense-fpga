# Phase 8 golden data (build A)

Written by `tools/pack_p8.py`, which runs the bit-exact model of the replay (`tools/p8loop.py`) on every stream. Builds B, C and D have their own `golden/` for their streams.

| File | Contents |
|---|---|
| `matrix_<cfg>.csv` | Fill matrix of the benign run of setting `cfg`: one row per round, 256 columns (one per set), each cell = victim fills of that set in that round. Same layout as MGPUSim's `k*_matrix.csv` |
| `rounds_<cfg>.json` | One record per round: round, walks, flushed entries, score, alarm, key epoch, and the detector inputs S, D, C and H |

For the exact streams the model's matrix equals MGPUSim's own matrix, and the board's equals the model's (`tools/check_board_p8.py`).
