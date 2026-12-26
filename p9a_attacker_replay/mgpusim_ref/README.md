# MGPUSim reference results

The output of MGPUSim's live re-key probe runs (1024³ GEMM victim and the Prime+Probe attacker) for each k of this build, used by `tools/check_board_p9.py` and `tools/check_sim_p9.py` to compare the FPGA with the architectural model (ARCH) directly.

| File | Contents |
|---|---|
| `<k>_r01_matrix.csv` | MGPUSim's probe contention matrix (rounds × 256 sets) |
| `<k>_r01_victim_fills.csv` | MGPUSim's victim fill matrix (rounds × 256 sets) |
| `<k>_r01_summary.json` | MGPUSim's totals: rounds, full and active rounds, re-keys, probe contention, victim walks, flushed entries, cross-tenant evictions, simulated time |

`<k>` is `static` (no re-key) or `k1` … `k64`. The board's matrices are identical to these files.
