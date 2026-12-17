# Phase 4 golden data

Made by `tools/export_rekey_test.go` inside akita (branch `phaseTwo`), packed by `tools/pack_rekey.py`. Phase 4b uses identical copies.

| File | Rows | Format |
|---|---|---|
| `rekey_trace.csv` | 32,768 | `i, pid, va`, then for each k in {0 (off), 1, 2, 4, 8, 16}: `k<k>_hit, k<k>_sub, k<k>_ev, k<k>_cross` |
| `rekey_trace.hex` | 32,768 | One 64-bit word per access: `[63:62]` pid · `[61:38]` six modes × 4 bits {hit, subfill, evict_valid, evict_cross}, mode m at `[61-4m:58-4m]` (m = 0 off, 1 k1, 2 k2, 3 k4, 4 k8, 5 k16) · `[37:31]` 0 · `[30:0]` VA[46:16] |
| `epoch_keys.csv` | 32 | `epoch, key (seed), offset, row0 … row7`. Epoch 0 = published map; epoch e = `keyedMap(splitmix(1234, e))` |
| `epoch_keys.hex` | 32 | One 224-bit word per epoch: `{offset, row7, …, row0}` |
| `rekey_totals.csv` | 6 | akita's totals per k: hits, misses, victim misses, other misses, valid evictions, cross-tenant, flushed, re-keys |
| `flush_log.csv` | one per flush | `k, before_access, epoch, flushed`: the size of every flush. Flushes after the other tenant's slice drop 0 entries |
