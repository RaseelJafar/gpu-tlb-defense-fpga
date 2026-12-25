# Phase 8 ROMs (build A)

Made by `tools/pack_p8.py` from the MGPUSim recordings (the `.ev` event files, which are not part of this repository). `rtl/top_p8.v` and `rtl/live_det.v` load them with `$readmemh("rom/...")`, so keep this folder name. Builds B, C and D have their own `rom/` with the same layout.

| File | Words | Contents |
|---|---|---|
| `ev8.hex` | 47,461 | All streams of this build, back to back, as 40-bit event words: `[39:38]` kind (0 H, 1 F, 2 R, 3 K), `[18:0]` gap in FPGA cycles (GPU cycles / 20). H and F: `[37:27]` page index, `[26:19]` akita's set. R: `[19]` full round. K: `[25:19]` key epoch, `[37:26]` entries akita flushed |
| `pg8.hex` | 133 | Page dictionary: `{pid 2, VA[46:20], VA[19:16]}` for each distinct 64 KB page |
| `st8.hex` | 16 | Start and length of each stream in `ev8.hex` |
| `keys8.hex` | 128 | The epoch keys of the MGPUSim runs (from `vectors/epoch_keys.csv`) |
| `gold8.hex` | 64 | Expected walks, flushed entries, rounds and signature for each `cfg` (0 for a setting that is not in this build) |
| `tw8.hex` | 4,628 | Detector twiddle table, identical to Phase 7 |
| `expected8.json` | 26 settings | Expected walks, hits, re-keys, flushed entries, alarms, false alarms, first alarm, rounds and signature, by `cfg` |
| `nev.txt` | — | Number of event words in this build (the `NEV` parameter in the `.qsf`) |

`cfg` = SW9..SW4: bit 0 = mode (exact), bits 3:1 = k code (0 off, 1, 2, 4, 8, 16, 32, 64), bit 4 = attack from round 31.
