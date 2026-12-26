# Phase 9 ROMs (build 9a)

Made by `tools/pack_p9.py` from the MGPUSim recordings (not part of this repository). `rtl/top_p9.v` and `rtl/live_det.v` load them with `$readmemh("rom/...")`, so keep this folder name. Builds 9b and 9c have their own `rom/` with the same layout.

| File | Words | Contents |
|---|---|---|
| `ev9.hex` | 51,446 | Victim events, 40-bit words in the Phase 8 format ([`../../p8_gemm_replay/rom/README.md`](../../p8_gemm_replay/rom/README.md)) |
| `pg9.hex` | 133 | Page dictionary, Phase 8 format |
| `keys9.hex` | 128 | Epoch keys of the MGPUSim runs, identical to Phase 8's `keys8.hex` |
| `es9.hex` | 2,048 | The attacker's eviction sets: the 27-bit region number (VA[46:20]) of each of its 8 regions in each set, set 0 first. Built under key 0, so region i of set s maps to set s with the published map |
| `st9.hex` | 8 | One entry per k code: `{timer, base, length}`. `timer` = 1 means the board re-keys every k rounds itself (9a); 0 means the stream carries MGPUSim's own re-keys (9b, 9c). Length 0 = this k is not in the build |
| `gold9.hex` | 64 | Expected `{walks, flushed, rounds, signature, probe total, cross-tenant evictions}` for each `cfg` |
| `tw8.hex` | 4,628 | Detector twiddle table, identical to Phases 7 and 8 |
| `expected9.json` | 8 settings | Every expected counter by `cfg`, with the stream, k and detector view |
| `nev.txt` | — | Event ROM depth set in the `.qsf` (`NEV`) |

`cfg` = SW9..SW4: bits 3:1 = k code (0 off, 1, 2, 4, 8, 16, 32, 64), bit 4 = detector view (attacker), bits 0 and 5 = 0.
