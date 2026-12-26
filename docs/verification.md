# How the hardware is verified

The main claim of this work is that the FPGA reproduces the simulator **exactly**. This page explains how that claim is checked, so a reader can judge it.

## 1. The rule: compare with code the hardware did not come from

Expected values are never typed by hand. They come from running the **simulator's own code** (akita, in Go) or the **PoC's own code** (Python) on the same inputs:

| Phase | Golden data made by | Compared per |
|---|---|---|
| 1, 2 | akita `keyedMap` (`tools/export_vectors_test.go`) | vector (VA, key) → set |
| 3 | akita `RegionSet` + `keyedMap` (`tools/export_trace_test.go`) | access → {hit, sub-fill, evict, cross} |
| 4, 4b | akita `RegionSet`, `keyedMap`, `Invalidate`, the `liverekey` schedule (`tools/export_rekey_test.go`) | access, for each k |
| 5 | PoC `detect/` layers and `detect/fusion.py` (`tools/make_golden.py`) | round prefix → score and alarm |
| 6 | the same akita and PoC data as Phases 2, 4b and 5, repacked (`tools/pack_p6_4b.py` checks every word against the original; `tools/pack_p6_p5.py`) | as in those phases |
| 7 | a bit-exact TLB model equal to akita (`tools/check_tlbmodel.py`) plus the Phase 5 detector model (`tools/loopmodel.py`, `tools/pack_p7.py`) | round → misses, score and alarm, for 64 settings |
| 8 | MGPUSim's own run: a read-only recorder in akita and MGPUSim (`tools/*.patch`) writes every last-level TLB event; `tools/pack_p8.py` packs it and runs the bit-exact replay model, whose matrices equal MGPUSim's `k*_matrix.csv` | event → hit, set and flush count; round × set → fills, for every k |
| 9 | MGPUSim's live re-key probe runs: the Phase 8 recordings plus the attacker's eviction sets (`tools/pack_p9.py`), and a bit-exact model with the attacker (`tools/p9loop.py`); MGPUSim's own probe and fill matrices are kept in `mgpusim_ref/` | event → hit (and set and flush count for 9b, 9c); round × set → victim fills and attacker evictions, against the model and MGPUSim |
| 10 | The public PoC: its fingerprints (`deceive/websites.py`) and decoy draws (`deceive/deception.py`), packed with a bit-exact TLB model by `tools/pack_p10.py`; rebuilt byte for byte from the PoC repository | fingerprint → 256-set probe row; 6 totals and the signature per setting |
| 11 | MGPUSim's recordings at each k (benign: Phase 8's runs; attack: Phase 9's), with the attacker's eviction sets and the PoC's decoy footprint, run through a bit-exact model of the whole loop; the model and the packer are not in this repository, but with the decoy off the attack matrices equal Phase 9's board matrices | event → hit (and akita's set for the benign streams); round × set → attacker evictions; 11 totals per run, checked on chip, including both detector channels' alarms and signature |

How to regenerate each set: [golden-data.md](golden-data.md).

## 2. The chain for every phase

```mermaid
sequenceDiagram
    participant G as akita / PoC code
    participant P as Python packer
    participant I as Icarus simulation
    participant Q as Quartus
    participant B as DE1-SoC board
    G->>P: golden CSV (inputs + expected outputs)
    P->>I: .hex ROM images
    I->>I: replay, count mismatches (must be 0)
    I->>Q: same RTL, same .hex
    Q->>Q: compile, check every pin against the .pin report, check timing
    Q->>B: .sof upload
    B->>B: replay on chip, count mismatches
    B-->>G: counters and signature equal the golden totals
```

1. **Golden data** from akita or the PoC, saved as CSV.
2. **Pack** to `.hex` with the phase's `tools/*.py`.
3. **Simulate** with Icarus. The testbench presses the buttons like a person and reads the counters. Must give 0 mismatches before anything goes to the board.
4. **Compile** with Quartus. Every pin location in the fitter's `.pin` report is checked against the DE1-SoC manual (0 differences in every phase). Timing must be met at all corners.
5. **Run on the board** and read the counters (HEX displays, or JTAG in 4b to 9).
6. **Compare** with the golden totals and the simulation; write the phase summary.

## 3. Negative controls (fault switches)

A checker that always says "0 errors" proves nothing. Every board phase from 2 to 6 has a switch that breaks the design on purpose. The board must then report mismatches, and the expected count is known in advance from the model.

| Phase | Fault | Expected and measured |
|---|---|---|
| 2 | SW9: clear row 0 bit 0 of every key | 2,450 errors (`0992`), first bad key 00 |
| 3 | SW9: always evict way 0 instead of LRU | 21,178 mismatches (published), 21,507 (keyed) |
| 4 | SW9: re-key without flush | 289 (k = 16), 2,954 (k = 1) |
| 4b | SW9: no flush / SW7: bad leaves / SW8: late SDRAM capture | 289 / 9,776 walk errors / 13,185 walk errors |
| 5 | SW7: no mean removal / SW8: honeypot off / SW9: period 19, and all 7 combinations | e.g. 2,326 / 5,642 / 2,746 score mismatches; all match the model |
| 6 | The faults of tests 2, 4b and 5 in the merged design; test 5 with SW4 up and down (16 settings) | 2,450 errors (test 2); 289 mismatches, 9,776 walk errors (test 4b); e.g. 684 / 1,700 / 808 score mismatches (test 5); all match the model |
| 7 | No fault switch: the switches choose k, the scenario and the honeypot window. Its datapath is the one checked with faults in Phases 4b and 6, and every round is compared with the model | 0 round mismatches in all 64 settings; the benign runs give 0 alarms and the mean honeypot misses the late attacks, as the model predicts |
| 8 | No fault switch. Every event is checked as it is replayed, and the what-if mode acts as a control: with k on it must, and does, differ from MGPUSim by the walks the model predicts (2,634 instead of 10,426 at k = 16) | 0 mismatches in all 32 settings; every board fill matrix equals the model's; what-if walks equal the model for every k |
| 9 | No fault switch. The victim view acts as a control for the attacker view: the same run must give 0 alarms watching the victim and an alarm in every round watching the attacker | 0 mismatches in all 12 settings; probe and fill matrices identical to MGPUSim's; 0 alarms (victim view) and 79 to 81 alarms from round 1 (attacker view), as the model predicts |
| 10 | No fault switch. The no-decoy setting is the control: it must give the PoC's clean accuracy (0.928) and 0 decoy entries, while the decoy settings must change the probe rows exactly as the model predicts | 0 mismatches in all 9 settings; all 4,340 probe rows equal the model; the PoC's models score the board's matrices within 0.02 of the PoC (audit AUC within 0.09) |
| 11 | No fault switch. The benign scenario is the control: with no attacker nothing may alarm and the decoy must install 0 entries, while under attack the victim's own channel must stay silent and the other tenant's channel must alarm; the decoy-off attack runs must give Phase 9's probe matrices | 0 mismatches in all 36 runs; 0 alarms in every benign run; under attack 0 alarms on the victim's channel and an alarm in every round on the attacker's; decoy-off matrices identical to Phase 9's |

After each fault run, a normal run must return to 0, showing nothing was left in a broken state.

## 4. Signatures

Besides counting mismatches, each design keeps a running signature (rotate-XOR of every output). Equal signatures in simulation and on the board mean every single output matched, not only the totals. Examples: `4F6B` (Phases 2 and 6), `947396F4` (Phase 5), `CAA98302` (Phase 6, trimmed detector set).

## 5. Count of checks

| Source | Checks |
|---|---|
| Phase 1 (simulation) | 9,496 vectors |
| Phase 2 (board) | 9,496 vectors |
| Phase 3 (board) | 32,768 accesses × 2 maps = 65,536 |
| Phase 4 (board) | 32,768 × 6 values of k = 196,608 |
| Phase 4b (board) | 32,768 × 6 = 196,608 |
| Phase 5 (board) | 10,276 decisions |
| Phase 6 (board, one design) | 9,496 vectors + 196,608 accesses (6 values of k) + 3,164 decisions = 209,268 |
| Phase 7 (board, live loop) | 64 settings × 96 rounds = 6,144 rounds, each checked for misses, score and alarm |
| Phase 8 (board, MGPUSim's GEMM) | 32 settings, 399,086 replayed events, each checked for hit, set and flush count; plus every fill matrix, cell by cell |
| Phase 9 (board, attacker on the chip) | 12 settings, 612,288 replayed events (9a: 8 × 51,446; 9b: 2 × 49,443; 9c: 2 × 50,917); plus every fill and probe matrix, cell by cell, against the model and MGPUSim |
| Phase 10 (board, decoy) | 9 settings, 4,340 fingerprints, each checked as one 256-set probe row |
| Phase 11 (board, all three together) | 36 runs, 1,409,128 replayed events (11a: 836,016; 11b: 218,782; 11c: 216,354; 11d: 100,330; 11e: 37,646), each checked for hit; plus every attack probe matrix, cell by cell |
| **Total** | **3,128,274, 0 mismatches** |

Phase 1's 9,496 checks ran in simulation; all the others ran on the board. Phase 6 repeats the checks of Phases 2, 4b and 5 in the merged design, so they are counted again: it is a different bitstream with packed ROMs. Fault runs and the second alarm rule of Phase 6 are not counted. In Phase 7 the 64 settings are the experiment itself (every k, scenario and honeypot window), so each round of each setting is counted once. In Phases 8 and 9 each replayed event is counted once; the matrix cells, compared as well, are not added to the total.

## 6. Lessons that became rules

- Compare the board with code it did not come from.
- Verify every file copied to the build machine with an md5 checksum (a stale `top_p4b.v` once survived a "successful" copy).
- Synchronise every signal from another clock (buttons, switches, JTAG sources).
- Keep the fault switches in the design as permanent negative controls.

See [bugs-and-lessons.md](bugs-and-lessons.md) for the bugs these rules caught.
