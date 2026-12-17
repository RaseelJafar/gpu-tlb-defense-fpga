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
5. **Run on the board** and read the counters (HEX displays, or JTAG in 4b and 5).
6. **Compare** with the golden totals and the simulation; write the phase summary.

## 3. Negative controls (fault switches)

A checker that always says "0 errors" proves nothing. Every phase has a switch that breaks the design on purpose. The board must then report mismatches, and the expected count is known in advance from the model.

| Phase | Fault | Expected and measured |
|---|---|---|
| 2 | SW9: clear row 0 bit 0 of every key | 2,450 errors (`0992`), first bad key 00 |
| 3 | SW9: always evict way 0 instead of LRU | 21,178 mismatches (published), 21,507 (keyed) |
| 4 | SW9: re-key without flush | 289 (k = 16), 2,954 (k = 1) |
| 4b | SW9: no flush / SW7: bad leaves / SW8: late SDRAM capture | 289 / 9,776 walk errors / 13,185 walk errors |
| 5 | SW7: no mean removal / SW8: honeypot off / SW9: period 19, and all 7 combinations | e.g. 2,326 / 5,642 / 2,746 score mismatches; all match the model |

After each fault run, a normal run must return to 0, showing nothing was left in a broken state.

## 4. Signatures

Besides counting mismatches, each design keeps a running signature (rotate-XOR of every output). Equal signatures in simulation and on the board mean every single output matched, not only the totals. Examples: `4F6B` (Phase 2), `947396F4` (Phase 5).

## 5. Count of checks

| Source | Checks |
|---|---|
| Phase 1 (simulation) | 9,496 vectors |
| Phase 2 (board) | 9,496 vectors |
| Phase 3 (board) | 32,768 accesses × 2 maps = 65,536 |
| Phase 4 (board) | 32,768 × 6 values of k = 196,608 |
| Phase 4b (board) | 32,768 × 6 = 196,608 |
| Phase 5 (board) | 10,276 decisions |
| **Total** | **488,020, 0 mismatches** |

Phase 1's 9,496 checks ran in simulation; all the others ran on the board.

## 6. Lessons that became rules

- Compare the board with code it did not come from.
- Verify every file copied to the build machine with an md5 checksum (a stale `top_p4b.v` once survived a "successful" copy).
- Synchronise every signal from another clock (buttons, switches, JTAG sources).
- Keep the fault switches in the design as permanent negative controls.

See [bugs-and-lessons.md](bugs-and-lessons.md) for the bugs these rules caught.
