# Phase 6 vectors (tests 2 and 4b)

The golden data of Phase 2 and Phase 4b, with the same values in the same order. Two files are packed into narrower words so that all three tests fit in the FPGA's on-chip memory. `rtl/p2_unit.v` and `rtl/p4b_unit.v` load them with `$readmemh("vectors/...")`, so keep this folder name.

| File | Words | Width | Contents |
|---|---|---|---|
| `index_vectors39.hex` | 9,496 | 39 bits | Test 2: `{key id[38:35], VA[46:20] [34:8], expected set[7:0]}`. The Phase 2 48-bit word with its always-zero bits removed |
| `keys.hex` | 16 | — | Test 2: the 16 keys, identical to [Phase 2](../../p2_board_test/vectors/) |
| `rekey_trace50.hex` | 32,768 | 50 bits | Test 4b: `{tenant[49], akita outcome for the 6 k modes [48:31], VA[46:16] [30:0]}`. Tenant 0 = PID 1 (victim), 1 = PID 2. Each outcome is a 3-bit code: 0 = fill with no eviction, 1 = hit, 2 = sub-fill, 3 = eviction, 4 = cross-tenant eviction |
| `epoch_keys.hex` | 32 | 224 bits | Test 4b: the victim's key for each epoch, identical to [Phase 4b](../../p4b_walk_timing/vectors/) |
| `rekey_totals.csv` | 6 rows | — | akita totals for each k (hits, misses, victim misses, flushed, re-keys, cross-tenant), identical to Phase 4b. Used by `tools/parse_board_p6.py` |

**Rebuild** (from the `p6_demo` folder):

```sh
python3 tools/pack_p6_4b.py ../p2_board_test/vectors/index_vectors.hex ../p4b_walk_timing/vectors/rekey_trace.hex vectors/
```

The script unpacks every new word and checks that it equals the original word (`4b words 32768 p2 words 9496 round trip OK`). The output is byte-identical to the files here. For where the original data comes from, see [docs/golden-data.md](../../docs/golden-data.md).
