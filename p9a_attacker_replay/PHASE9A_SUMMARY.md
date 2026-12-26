# Phase 9a — Attacker view on the FPGA (static, k64, k32, k1)

## What it does
Phase 8 replayed MGPUSim's GEMM victim on the board's keyed TLB. Phase 9a adds the second tenant of
MGPUSim's `liverekeyprobe` run: the Prime+Probe attacker (MGPUSim pid 9000, board pid 2).
- **Prime**: before the first event and after every round, the attacker installs its 8 regions in each of
  the 256 sets (eviction sets built from key 0, exactly like akita `BuildAllEvictionSets`).
- **Victim**: the recorded GEMM walks run; each victim fill that lands in a set evicts an attacker entry.
- **Probe**: at every round end the attacker counts, per set, how many of its 8 regions are gone
  -> one row of the **probe contention matrix** (the attacker's view in MGPUSim).
- **Re-key**: the board re-keys every k active rounds (timer stream) and flushes the victim.

Why one stream serves 4 k values: the attacker evicts the victim every round, so the victim's TLB
behaviour is the same at static/k64/k32/k1. Proven in the model: replaying Phase 8's k1 recording with
the attacker gives MGPUSim's matrices for all four.

## Design (rtl/top_p9.v)
- Attacker unit: eviction-set ROM (2048 x 27 bit), prime/probe FSM sharing the TLB port (req_op:
  0 access, 1 probe read-only, 2 prime), probe RAM 128 rounds x 256 sets x 4 bit.
- New counters: probe total, cross-tenant evictions (victim fill evicted an attacker entry).
- Detector: SW8=0 watches the victim's fills; SW8=1 watches the attacker tenant's accesses.
- Attacker cycles are not counted in the run cycles.
- ISSP "P9": probe 497 bits, source 22 bits; read address [13:12] = 0 fills, 1 round record, 2 probe.
- Switches: SW7:5 = k code (000 static, 001 k1, 110 k32, 111 k64), SW8 = detector view, SW3:0 = HEX page
  (3 = probe total, D = cross-tenant evictions).

## Build
| item | value |
|---|---|
| events (NEV) | 51,446 (52,224) |
| ALMs | 3,375 / 32,070 (11 %) |
| RAM blocks | 388 / 397 (98 %) |
| setup slack (85C / 0C) | +2.064 / +1.775 ns |
| hold slack | +0.220 / +0.204 ns |
| critical warnings | 0 |
| pins | identical to Phase 8 |

## Simulation (Icarus, all 8 configurations) — ALL OK
| k | walks | probe total | cross-tenant | re-keys | flushed | alarms (victim view) | alarms (attacker view) | probe matrix vs MGPUSim | fills vs MGPUSim |
|---|---|---|---|---|---|---|---|---|---|
| static | 50,009 | 427 | 427 | 0 | 0 | 0 | 79 (from round 1) | IDENTICAL | IDENTICAL |
| k64 | 50,009 | 427 | 427 | 1 | 9 | 0 | 79 | IDENTICAL | IDENTICAL |
| k32 | 50,009 | 427 | 427 | 2 | 13 | 0 | 79 | IDENTICAL | IDENTICAL |
| k1 | 50,009 | 427 | 427 | 77 | 427 | 0 | 79 | IDENTICAL | IDENTICAL |

## Recoverable share (from the simulated board probe matrices, MGPUSim analyze.py method)
| k | board | MGPUSim (published) |
|---|---|---|
| k1 | 0.0562 | 0.0562 |
| k32 | 0.3958 | 0.3958 |
| k64 | 0.8244 | 0.8244 |

The total contention stays 427 at every k (the victim still evicts the attacker), but after a re-key the
victim lands in other sets, so the part the attacker can tie to the victim's footprint shrinks.

## Board
Uploaded with the Quartus Programmer, then `run_tests_p9.bat` and `check_board_p9.bat`. All 8 settings equal the
model, and the board's probe and fill matrices are identical to MGPUSim's for static, k64, k32 and k1
(`logs/check_board_p9.txt`: `ALL MATCH`). The recoverable shares computed from the board's own probe matrices are
in `logs/recoverable_board.txt`.
