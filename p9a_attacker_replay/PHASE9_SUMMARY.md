# Phase 9 — The attacker view (MGPUSim's probe contention matrix) on the FPGA

## What it does
Phase 8 replayed MGPUSim's GEMM victim on the board's keyed TLB. Phase 9 adds the second tenant of
MGPUSim's `liverekeyprobe` run: the Prime+Probe attacker (MGPUSim pid 9000, board pid 2) with 8 regions in
each of the 256 sets (its eviction sets, built under the published key, as akita BuildAllEvictionSets).
Every round: the attacker primes (installs its missing regions), the victim's recorded events run, then the
attacker probes (read-only) and counts, per set, how many of its regions are gone -> one row of the probe
contention matrix (the attacker's view in MGPUSim). Re-keying moves the victim; the attacker's eviction sets stay on key 0.

## Sub-phases
| sub-phase | k values | stream | folder | status |
|---|---|---|---|---|
| 9a | static, k64, k32, k1 | Phase 8 k1 recording; the board re-keys on its own timer (the attacker evicts the victim every round, so the victim behaves the same at these k) | p9a_attacker_replay | **board: ALL MATCH** |
| 9b | k16 | own MGPUSim liverekeyprobe recording, re-keys at the recorded K | p9b_attacker_k16 | **board: ALL MATCH** |
| 9c | k8 | own recording, as 9b | p9c_attacker_k8 | **board: ALL MATCH** |
| 9d | k4, k2 | would need a new MGPUSim recording (about 6 h) | — | not done (same path as 9b/9c) |

The k16 and k8 recordings are identical to the published live-rekey-probe runs of MGPUSim:
same probe matrix, same victim fills, same totals.

## Results (all on the board)
| k | victim walks | probe total | cross-tenant | re-keys | flushed | detector, victim view | detector, attacker view | probe matrix vs MGPUSim | fills vs MGPUSim |
|---|---|---|---|---|---|---|---|---|---|
| static | 50,009 | 427 | 427 | 0 | 0 | 0 alarms | 79/79, round 1 | identical (board) | identical (board) |
| k64 | 50,009 | 427 | 427 | 1 | 9 | 0 | 79/79, round 1 | identical (board) | identical (board) |
| k32 | 50,009 | 427 | 427 | 2 | 13 | 0 | 79/79, round 1 | identical (board) | identical (board) |
| k16 | 49,357 | 428 | 426 | 4 | 29 | 0 | 80/80, round 1 | identical (board) | identical (board) |
| k8 | 50,820 | 441 | 432 | 9 | 58 | 0 | 81/81, round 1 | identical (board) | identical (board) |
| k1 | 50,009 | 427 | 427 | 77 | 427 | 0 | 79/79, round 1 | identical (board) | identical (board) |

## Recoverable share (MGPUSim analyze.py method, from the board-side probe matrices)
| k | board | MGPUSim (published) |
|---|---|---|
| static | 1 (|F0| = 10 sets, 5.5455 per round) | 1 |
| k64 | 0.8244 | 0.8244 |
| k32 | 0.3958 | 0.3958 |
| k16 | 0.2365 | 0.2365 |
| k8 | 0.1529 | 0.1529 |
| k1 | 0.0562 | 0.0562 |

`tools/recoverable_p9.py` uses MGPUSim's rule for active rounds: **full** rounds with victim activity
(k16's last round, round 80, is partial and does not count; with it the share would read 0.2335).

The attacker sees about the same contention at every k (427-441 evictions), but after a re-key the victim
lands in other sets, so the part the attacker can tie to the victim's footprint falls from 82 % (k64) to
5.6 % (k1). The board reproduces this curve exactly.

## Builds
| build | events (NEV) | ALMs | RAM blocks | setup slack | critical warnings |
|---|---|---|---|---|---|
| 9a | 51,446 (52,224) | 3,375 (11 %) | 388 / 397 | +2.06 ns | 0 |
| 9b k16 | (50,176) | 3,336 (10 %) | 372 / 397 | +1.57 ns | 0 |
| 9c k8 | (51,200) | 3,327 (10 %) | 376 / 397 | +0.38 ns | 0 |
Pins identical to Phase 8 in all three.

## Board runs of 9b and 9c
Programmed with the Quartus Programmer GUI (JTAG ID 0x02D120DD, "Configuration succeeded"), then
`run_tests_p9.bat` and `check_board_p9.bat`.

| build | .sof checksum | test time | victim view (cfg) | attacker view (cfg) | matrices | verdict |
|---|---|---|---|---|---|---|
| 9b k16 | 076CC93E | 1 min 14 s | cfg 10: 80 rounds, 49,357 walks, probe 428, cross 426, 4 re-keys, 29 flushed, 0 alarms, 3,741,467 cycles | cfg 26: same counters, 80 alarms (first round 1), 0 false | fills and probe = model = MGPUSim (IDENTICAL) | **ALL MATCH** |
| 9c k8 | 07762669 | 1 min 19 s | cfg 8: 81 rounds, 50,820 walks, probe 441, cross 432, 9 re-keys, 58 flushed, 0 alarms, 3,845,770 cycles | cfg 24: same counters, 81 alarms (first round 1), 0 false | fills and probe = model = MGPUSim (IDENTICAL) | **ALL MATCH** |

With 9a, all six re-key rates (static, k64, k32, k16, k8, k1) now run on the board with probe and
fill matrices identical to MGPUSim's. Phase 9 is complete on hardware; 9d (k4, k2) is left as future work.
Logs: `logs/board_results_p9.txt`, `logs/check_board_p9.txt` in each folder.
