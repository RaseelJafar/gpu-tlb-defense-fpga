# Phase 10 — Reactive deception (decoy) with real TLB entries

## What it does
The PoC's deception pillar (PoC Phase 5: `demo_phase5.py` and `deceive/`) was the only pillar never shown outside
the PoC. Phase 10 does it on the board, with real entries in the 256 x 8 LRU TLB.

Three tenants share the TLB:
- **victim (pid 1):** installs c[s] regions in set s — one PoC website fingerprint (WebsiteSet, 25 sites);
- **attacker (pid 2):** Prime+Probe with its eviction sets (as Phase 9a);
- **decoy (pid 3):** hypervisor-owned entries installed by the decoy unit after an alarm.

One observation (= one PoC fingerprint): clear TLB -> attacker primes 256 x 8 -> victim -> decoy -> attacker
probes -> one 256-set contention row. The attacker reads min(c + d, 8) per set: the PoC's additive
model, produced here by LRU eviction. Scoring uses the PoC's own models: the attacker's Random Forest
(trained on the PoC's clean set) and the audit discriminator.

The decoy d is the PoC's injection (`deceive/deception.py`: strength x jitter 0.15 x decoy template x
coverage 0.8 + noise 0.3), drawn with the PoC's RNG in demo_phase5.py's order, made physical:
- a decoy can only **add** entries, so a negative injection is 0;
- a set has 8 ways, so at most 8 decoy entries per set (only at strength 2.0; the attacker's view is the
  same either way, since it is capped at 8).

## Configurations (SW7:4)
| cfg | run | fingerprints |
|---|---|---|
| 0 | clean (no decoy) | 500 (all test fingerprints, incl. 20 of the decoy site) |
| 1-4 | decoy strength 0.25 / 0.5 / 1 / 2, PoC draw A (classifier) | 480 (sites 1-24) |
| 5-8 | same strengths, PoC draw B (the audit's fresh draw) | 480 |

## Design (rtl/top_p10.v)
- One TLB-operation loop shared by prime (op 2), victim and decoy installs (op 0) and probe (op 1, read-only).
- `tlb_region.v` gains `evict_pid` (which tenant lost the evicted way), to count the decoy's cost.
- ROMs: victim fingerprints 500 x 256 nibbles; decoy stream (45 hot-set nibbles + noise-set list per
  fingerprint); region tables for the 3 tenants (2048 x 27 bit each, all under the published key).
- Probe RAM 512 x 16 words x 64 bit, read over JTAG; on-chip check of 7 totals vs golden.
- ISSP "P10": probe 367 bits, source 19 bits. SDRAM not used (pins kept idle). Pins identical to Phase 8.

## Build
| item | value |
|---|---|
| ALMs | 1,631 / 32,070 (5 %) |
| RAM blocks | 292 / 397 (74 %) |
| setup slack (slow 85C / 0C) | +1.666 / +1.696 ns |
| hold slack | +0.324 / +0.303 / +0.177 ns |
| critical warnings | 0 |

## Simulation (Icarus, all 9 configurations) — ALL OK, all 4,340 probe rows = model
(`tb/tb_p10.v`, `run_sim.sh`, checked with `tools/check_sim_p10.py`)
| cfg | decoy | probe total | decoy entries | victim entries evicted by decoy | decoy cycles | run cycles |
|---|---|---|---|---|---|---|
| 0 | off | 166,699 | 0 | 0 | 0 | 9,500,799 |
| 1 | 0.25 A | 178,371 | 18,680 | 376 | 154,103 | 9,275,014 |
| 2 | 0.5 A | 190,419 | 31,400 | 1,048 | 204,833 | 9,325,744 |
| 3 | 1.0 A | 213,395 | 57,689 | 4,361 | 309,701 | 9,430,612 |
| 4 | 2.0 A | 245,091 | 108,250 | 23,226 | 512,299 | 9,633,210 |
| 5 | 0.25 B | 178,210 | 18,512 | 369 | 153,434 | 9,274,345 |
| 6 | 0.5 B | 190,603 | 31,561 | 1,025 | 205,681 | 9,326,592 |
| 7 | 1.0 B | 213,933 | 58,297 | 4,431 | 312,517 | 9,433,428 |
| 8 | 2.0 B | 244,950 | 108,350 | 23,467 | 512,483 | 9,633,394 |

Victim installs 160,067 (500 fingerprints: 166,699); every victim install evicts one attacker entry.

## Deception scored with the PoC's own models (on the simulated board matrices)
| strength | attacker accuracy (board / PoC) | redirected to decoy (board / PoC) | audit AUC (board / PoC) |
|---|---|---|---|
| clean | 0.928 / 0.928 | — | — |
| 0.25 | 0.846 / 0.842 | 0.054 / 0.054 | 0.891 / 0.805 |
| 0.5 | 0.648 / 0.631 | 0.219 / 0.231 | 0.940 / 0.893 |
| 1.0 | 0.252 / 0.237 | 0.642 / 0.648 | 0.993 / 0.975 |
| 2.0 | 0.092 / 0.094 | 0.758 / 0.771 | 1.000 / 1.000 |

The small differences come only from the physical decoy (no negative injection): the attacker is misled
as much as in the PoC, and the decoy is a little easier to detect at low strength (audit AUC 0.891 vs
0.805), because it can only add.

**New, measured only here — the decoy's cost to the victim:** at strength 2.0 the decoy evicts 23,226 of the
victim's 160,067 TLB entries (14.5 %), which the victim would have to walk again; at 1.0: 4,361 (2.7 %);
at 0.5: 1,048 (0.7 %); at 0.25: 376 (0.2 %). Decoy install time: 154k-512k cycles over 480 fingerprints,
i.e. about 320-1,070 cycles (6-21 us) per fingerprint.

## Board
Uploaded with the Quartus Programmer, then `run_tests_p10.bat`, `python tools/check_board_p10.py
logs/board_results_p10.txt` and `tools/metrics_p10.py` on the board matrices.

- **Counters:** all 9 configurations equal the model (fingerprints, probe total, victim and decoy installs, the
  three eviction counts, signature), with the same run and decoy cycles as the simulation
  (`logs/check_board_p10.txt`: `ALL MATCH`).
- **Matrices:** all 4,340 board probe rows equal the model.
- **Deception metrics** from the board's own matrices, scored with the PoC's models (`logs/metrics_board.txt`):
  identical to the simulated values in the table above.
- **Rebuild check:** `tools/pack_p10.py` run on the public PoC repository rebuilds every file in `rom/` and
  `golden/` byte for byte, and the PoC's `demo_phase5.py` prints the PoC column of the table above.
