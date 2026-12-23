# Phase 7 golden data

Made by `python3 tools/pack_p7.py` (run from the `p7_live_loop` folder, a few seconds). The script runs the bit-exact loop model (`tools/loopmodel.py`) for all 64 switch settings and writes the files below. The output is byte-identical to the files here, and the printout matches `logs/pack_p7.log`. `rtl/top_p7.v` and `rtl/live_det.v` load the `.hex` files with `$readmemh("rom/...")`, so keep this folder name.

| File | Words | Contents |
|---|---|---|
| `gold7.hex` | 6,144 = 64 settings × 96 rounds | Golden result of each round: `{misses of the round [42:32], alarm [31], score × 100 × 2²⁴ [30:0]}`. Setting `cfg` uses words 96·cfg to 96·cfg + 95 |
| `tw7.hex` | 4,628 | Twiddle table for N = 8 … 96: `{cos[37:19], sin[18:0]}`, amplitude 2¹⁷. A prefix of the Phase 5 table |
| `expected.json` | 64 entries | Expected totals per setting: re-keys, flushed entries, hits, misses, victim misses, alarms, false alarms, first alarm, rounds and signature, plus `k`, `scenario`, `start` and `detector` |

`cfg` = SW9..SW4: bits 2:0 = k (0 off, 1, 2, 4, 8, 16, 32, 64), bits 4:3 = scenario (benign, attack from round 1, 41, 81), bit 5 = honeypot window (0 mean of all rounds, 1 current round).
