# Phase 6 detector ROMs (test 5)

The Phase 5 detector data for a trimmed set of 13 traces (52 runs, 3,164 round decisions), so test 5 fits next to tests 2 and 4b. Same golden scores and same bit-exact model as Phase 5. `rtl/p5_core.v` loads the `.hex` files with `$readmemh("rom/...")`, so keep this folder name.

Made by `python3 tools/pack_p6_p5.py ../p5_detector/golden rom/` (run from the `p6_demo` folder). The output is byte-identical to the files here, and the log matches `logs/pack_p5.log`.

| File | Words | Width | Contents |
|---|---|---|---|
| `trom.hex` | 35,840 | 16 bits | Recorded fill rows of the benign and fill-attack traces: 64 words per round, 4 sets × 4-bit fill per word (capped at 8). Attack traces are generated on chip |
| `ttab.hex` | 13 | 34 bits | Trace table: `{class[33:32], rounds[31:25], first row[24:13], B base[12:0]}`; class 0 benign, 1 attack, 2 fill attack |
| `bq.hex` | 1,582 | 25 bits | Layer B value per (trace, view, round prefix), Q24 |
| `tw.hex` | 3,212 | 38 bits | Twiddle table for N = 8 … 80: `{cos[37:19], sin[18:0]}`. The first 3,212 entries of the Phase 5 table |
| `gold.hex` | 3,164 | 33 bits | Golden result per prefix: `{alarm with 60-round warm-up[32], PoC alarm[31], score × 100 × 2²⁴ [30:0]}` |
| `expected.json` | — | — | Expected value of every counter for all 16 switch settings (8 fault combinations × SW4), from `tools/hwmodel.py` |
| `expected_runs.csv` | 52 | — | Expected per-run record with the PoC alarm rule: `run, name, cls, steer, A, rounds, first, first60, final_alarm, final_score` |
| `expected_runs_warm.csv` | 52 | — | The same with the 60-round warm-up rule (SW4 up) |

The traces kept: 8 benign (`v1_static`, `v2_idle`, `v2_static`, `v2_k16`, `v2_k1`, `pf_idle`, `pf_k16`, `pf_k1`), 3 attack (`atk_static`, `atk_k16`, `atk_k1`) and 2 fill attack (`atkf_static`, `atkf_k16`). Each runs in 2 views (raw, steered) × 2 Layer A values. The full set and its format are described in [p5_detector/rom/](../../p5_detector/rom/README.md).
