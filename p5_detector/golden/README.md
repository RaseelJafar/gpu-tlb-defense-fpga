# Phase 5 golden data (made by the PoC)

Written by `tools/make_golden.py`, which runs the PoC's own `detect/` layers and `detect/fusion.py` on every round prefix of every trace. `tools/pack_p5.py golden rom` turns it into the ROM images in `../rom/` (checked: byte-identical to the committed ones).

| File | Rows | Contents |
|---|---|---|
| `golden_meta.json` | — | Threshold (0.3905998530036334) and its integer form `thr100` = 655,317,811; dark sets; slice period 20; fixed-point settings (`Q` 24, `amp` 17, `rs` 8, `lbits` 14); the list of 42 traces as `[name, class, rounds]` |
| `golden_rounds.csv` | 10,276 | One row per prefix: `trace, steer, A, k` (prefix length), `Bq, Cq, Hq` (Q24 layer values), `score100` (integer score), `alarm_hw`, `alarm_py` (PoC alarm), `fuse_py` (PoC floating-point score) |
| `golden_traces.csv` | 168 | One row per run: final scores and alarms in Python and in the integer model, first alarm round, and `maxdiff`, the largest difference between the two scores |
| `traces.npy` | 42 | The fill matrices (rounds × 256 sets) of all traces, a NumPy object array. Load with `np.load(..., allow_pickle=True)`; only load copies you trust, since pickled data can run code |
