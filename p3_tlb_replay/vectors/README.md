# Phase 3 golden trace

Made by `tools/export_trace_test.go` inside akita (branch `phaseTwo`), packed by `tools/pack_trace.py`.

| File | Rows | Format |
|---|---|---|
| `trace.csv` | 32,768 | `i, pid, va (hex), pub_hit, pub_subfill, pub_evict, pub_cross, key_hit, key_subfill, key_evict, key_cross`: akita's outcome of each access with the published map and with the keyed map |
| `trace.hex` | 32,768 | One 48-bit word per access: `[47:46]` pid · `[45:42]` published outcome {hit, subfill, evict_valid, evict_cross} · `[41:38]` keyed outcome · `[37:31]` 0 · `[30:0]` VA[46:16] |
| `trace_totals.csv` | 2 | akita's totals per mode: accesses, hits, misses, sub-fills, valid evictions, cross-tenant evictions |
| `keys.hex` | 16 | Same keys as Phase 1 (format in [../../p1_keyed_index/vectors/README.md](../../p1_keyed_index/vectors/README.md)). Keyed mode uses key 3 for PID 1 and key 7 for PID 2 |

Expected outcomes assume each miss is filled immediately (no MSHR overlap), which is what one access does to one set in akita.
