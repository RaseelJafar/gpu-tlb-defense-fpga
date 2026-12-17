# Phase 5 ROM images

Packed from `../golden/` by `python3 tools/pack_p5.py golden rom` (run from the phase folder). `p5_core.v` loads the `.hex` files with `$readmemh("rom/...")`, so keep this folder name.

| File | Words | Width | Contents |
|---|---|---|---|
| `trom.hex` | 125,056 | 16 bits | Recorded fill rows: 64 words per round, each word = 4 sets × 4-bit fill (capped at 8), set 4w in bits [3:0]. Attack-class traces are not stored (made on chip) |
| `ttab.hex` | 42 | 34 bits | Trace table: `{class[33:32], rounds[31:25], first row[24:13], B base[12:0]}`; class 0 benign, 1 attack, 2 attack-fills |
| `bq.hex` | 5,138 | 25 bits | Layer B value per (trace, view, round prefix), Q24 |
| `tw.hex` | 8,228 | 38 bits | Twiddle table for N = 8 … 128: `{cos[37:19], sin[18:0]}`, amplitude 2¹⁷, exact angles 2πm/N |
| `gold.hex` | 10,276 | 32 bits | Golden result per prefix: `{PoC alarm[31], score × 100 × 2²⁴ [30:0]}` |
| `expected.json` | — | — | Expected value of every counter in all 8 switch settings (from `hwmodel.py`) |
| `expected_runs.csv` | 168 | — | Expected per-run record: `run, name, cls, steer, A, rounds, first, first60, final_alarm, final_score` |
