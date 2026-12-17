# Phase 1 golden vectors

Exported from akita by `tools/export_vectors_test.go`, packed by `tools/to_hex.py`. Phase 2 uses identical copies of `keys.hex` and `index_vectors.hex`.

| File | Rows | Format |
|---|---|---|
| `keys.csv` | 16 | `key_id, key (64-bit seed, hex), offset, row0 … row7` (hex). Key 0 = published map |
| `keys.hex` | 16 | One 224-bit word per key: `{offset[7:0], row7[26:0], …, row0[26:0]}` |
| `keys.mif` | 16 | Same words as a Quartus memory initialisation file |
| `index_vectors.csv` | 9,496 | `kind, key_id, va (hex), expected_set` |
| `index_vectors.hex` | 9,496 | One 48-bit word per vector: `{key_id[7:0], 5'b0, VA[46:20], expected_set[7:0]}` |
| `index_vectors.mif` | 9,496 | Same words as a `.mif` |

The `.hex` files are read with `$readmemh` from the phase folder, so keep this folder name.
