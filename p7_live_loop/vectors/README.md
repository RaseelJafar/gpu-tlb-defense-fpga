# Phase 7 vectors

Identical copies of the Phase 6 files, so this project compiles on its own. `rtl/top_p7.v` loads them with `$readmemh("vectors/...")`, so keep this folder name.

| File | Contents |
|---|---|
| `rekey_trace50.hex` | The 32,768-access two-tenant trace in 50-bit words. Phase 7 replays it 3 times (96 rounds). Format: [p6_demo/vectors/](../../p6_demo/vectors/README.md) |
| `epoch_keys.hex` | The 32 epoch keys from akita. When k is small the run needs more than 31 re-keys, so keys 1 to 31 are reused in turn; the model does the same |
| `rekey_totals.csv` | akita totals for each k over one pass of the trace. `tools/check_tlbmodel.py` uses them to check the TLB model |
