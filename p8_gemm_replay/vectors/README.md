# Phase 8 key data

| File | What it is |
|---|---|
| `epoch_keys.csv` | The 128 epoch keys used by the MGPUSim runs, exported from akita by `tools/export_keys_p8_test.go`: epoch, the 64-bit key seed `splitmix(1234, epoch)`, the 8-bit offset and the 8 key rows (27 bits each). Epoch 0 is the published map. `tools/pack_p8.py` packs them into `rom/keys8.hex` |

The board takes the key of each epoch from this table, so its sets equal akita's for every re-key in the recordings.
