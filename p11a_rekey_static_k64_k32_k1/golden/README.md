# Phase 11 golden data (build 11a)

The bit-exact model's result for every setting (`cfg`) of this build. Builds 11b to 11e have the same files for their own settings.

| File | Contents |
|---|---|
| `probe_<cfg>.csv` | The attacker's probe contention matrix: one line per round, 256 comma-separated values (how many of the attacker's 8 entries in that set were gone at the probe). All zeros in the benign scenario, where there is no attacker |
| `rounds_<cfg>.json` | One record per round: victim walks, flushed entries, alarm on channel 0 (`a0`, victim) and channel 1 (`a1`, the other tenant), key epoch, decoy entries installed, probe contention, and both channels' fused scores (`score0`, `score1`, fixed point) |

With the decoy off, the attack matrices `probe_1`, `probe_3`, `probe_13` and `probe_15` are identical to Phase 9a's board matrices for no re-key, k = 1, 32 and 64, and so to MGPUSim's.
