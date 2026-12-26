# Phase 11 ROMs (build 11a)

Made from MGPUSim's recordings (not part of this repository) for this build's settings. `rtl/top_p11.v` and `rtl/live_det2.v` load them with `$readmemh("rom/...")`, so keep this folder name. Builds 11b to 11e have their own `rom/` with the same layout; only the event ROM, the stream table, the gold table, `cfgs.txt`, `expected11.json` and `nev.txt` change between builds (11e also has a smaller page dictionary).

| File | Words | Contents |
|---|---|---|
| `ev11.hex` | 57,886 | Victim events of every stream in this build, 40-bit words in the Phase 8 format ([`../../p8_gemm_replay/rom/README.md`](../../p8_gemm_replay/rom/README.md)) |
| `pg11.hex` | 133 | Page dictionary, Phase 8 format (identical to Phase 9a's `pg9.hex`) |
| `keys11.hex` | 128 | Epoch keys of the MGPUSim runs (identical to Phase 9's `keys9.hex`) |
| `es11.hex` | 2,048 | The attacker's eviction sets, 8 regions per set under key 0 (identical to Phase 9's `es9.hex`) |
| `dr11.hex` | 512 | Decoy regions: for each of the decoy's 45 sets (index 0 to 63, 8 slots each), the 27-bit region number of each decoy entry |
| `dt11.hex` | 256 | Decoy table, indexed by {strength code 2 bits, decoy set index 6 bits}: `{set 8 bits, count 4 bits}`, the number of decoy entries to install in that set (0 to 8). Strength code 0 = decoy off (all counts 0) |
| `st11.hex` | 16 | One entry per {scenario, k code}: `{attacker on, board timer, base, length}`. `board timer` = 1 means the board re-keys every k rounds itself (Phase 9a's attack stream); 0 means the stream carries MGPUSim's own re-keys. Length 0 = this setting is not in the build |
| `gold11.hex` | 64 | Expected `{walks, flushed, rounds, signature, probe total, cross-tenant evictions, decoy entries, victim entries evicted by the decoy, decoy-caused walks, victim-channel alarms, attacker-channel alarms}` for each `cfg`, checked on chip at the end of a run |
| `tw8.hex` | 4,628 | Detector twiddle table, identical to Phases 7 to 9 |
| `expected11.json` | 20 settings | Every expected counter by `cfg`, with the scenario, k, decoy strength and stream source |
| `cfgs.txt` | — | This build's settings, in the order the scripted tests run them |
| `nev.txt` | — | Event ROM depth set in the `.qsf` (`NEV`) |

`cfg` = SW9..SW4: bit 0 = scenario (0 benign, 1 attack), bits 3:1 = k code (0 off, 1 k1, 4 k8, 5 k16, 6 k32, 7 k64), bits 5:4 = decoy on alarm (0 off, 1 strength 0.5, 2 strength 1, 3 strength 2).
