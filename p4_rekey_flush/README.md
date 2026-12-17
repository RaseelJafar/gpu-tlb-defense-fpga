# Phase 4: live re-key + FlushPID on the DE1-SoC (test T5)

**Proves:** the prevention mechanism, a new secret key for the victim every k rounds plus a flush of its TLB entries, behaves **exactly** like the Phase Two simulator (`samples/liverekey` in MGPUSim) for every k.
**Status:** simulation PASS · compiled · board confirmed. Full write-up: [PHASE4_SUMMARY.md](PHASE4_SUMMARY.md).

```mermaid
flowchart LR
    RC["round counter<br/>(1 round = 1,024 accesses)"] --> D{"r mod k = 0?"}
    D -- yes --> EP["epoch + 1<br/>victim key ← epoch_keys[epoch]"]
    EP --> FL["tlb_region FLUSH<br/>PID 1, 256 sets × 2 cycles"]
    FL --> ACC
    D -- no --> ACC["access: key → keyed_index → tlb_region"]
    ACC --> CMP{"= akita<br/>for this k?"} --> CNT["counters → HEX"]
    SW9["SW9: skip flush"] -.-> FL
```

PID 1 is the protected tenant (victim); PID 2 stays on the published map. Same 32,768-access trace as Phase 3 (32 rounds).

## Files

| Path | What it is |
|---|---|
| `rtl/tlb_region.v` | Phase 3 TLB plus the FLUSH operation (2 cycles per set) |
| `rtl/top_p4.v` | Board top: round counter, re-key decision, epoch key register, flush control, per-access comparison, counters |
| `rtl/keyed_index.v` | Unchanged since Phase 1 |
| `tools/export_rekey_test.go` | Go test in akita: runs the trace through akita's `RegionSet`, `keyedMap` and `Invalidate` for 6 values of k. Needs `export_trace_test.go` (same folder) for the trace generator |
| `tools/export_trace_test.go` | Same file as in Phase 3 |
| `tools/pack_rekey.py` | Packs the golden data into `.hex` |
| `vectors/` | Trace with outcomes for every k, epoch keys, totals, flush log. See [vectors/README.md](vectors/README.md) |
| `tb/tb_p4.v`, `run_t5.sh` | T5 simulation: 6 values of k + 2 fault runs + 1 repeat |
| `p4_rekey_flush.qpf/.qsf/.sdc`, `compile_p4.bat` | Quartus project (67 pins), compile-only script |
| `logs/compile.log`, `t5_sim_result.log` | Compile log, simulation output |

## Run

**Simulate:** `sh run_t5.sh` (about 1 minute; Icarus prints many harmless `@* is sensitive to all 8 words` warnings). Expected: `mism=0` for k = 0, 1, 2, 4, 8, 16; `mism=289` and `mism=2954` for the two no-flush runs; `T5-sim: PASS`.

**On the board:** upload `output_files/p4_rekey_flush.sof`, set SW9 = 0, choose k with SW6:4, press KEY0 (about 4.6 to 4.9 ms), read with SW3:0.

| Control | Meaning |
|---|---|
| KEY0 / KEY1 | Start (clears the TLB first) / clear |
| SW6:4 | `000` off · `001` k=1 · `010` k=2 · `011` k=4 · `100` k=8 · `101` k=16 |
| SW9 | Fault: re-key without flush (LEDR6) |
| SW3:0 | 0 mismatches · 1 hits · 2 misses · 3 victim misses · 4 other misses · 5 valid evictions · 6 cross-tenant · 7 flushed entries · 8 re-keys · 9 cycles · A flush cycles · B accesses checked · C epoch |
| LEDs | LEDR0 PASS · LEDR1 running · LEDR2 done · LEDR3 flushing · LEDR8 rotation on · LEDR9 FAIL |

| SW3:0 | off | k=1 | k=2 | k=4 | k=8 | k=16 |
|---|---|---|---|---|---|---|
| 0 mismatches | `000000` | `000000` | `000000` | `000000` | `000000` | `000000` |
| 1 hits | `004C7F` | `002D35` | `002D17` | `002FB7` | `0038DA` | `00450A` |
| 3 victim misses | `000D51` | `002CAB` | `002CAB` | `002A20` | `0020FE` | `0014B9` |
| 7 flushed | `000000` | `000855` | `0007CE` | `0003CE` | `0001BE` | `000096` |
| 8 re-keys | `000000` | `00001F` | `00000F` | `000007` | `000003` | `000001` |
| A flush cycles | `000000` | `003E3E` | `001E1E` | `000E0E` | `000606` | `000202` |
| 9 total cycles | `038102` | `03BF40` | `039F20` | `038F10` | `038708` | `038304` |

Fault check: k = 16 with SW9 = 1 → mismatches `000121` (289); k = 1 with SW9 = 1 → `000B8A` (2,954).

## Results

0 mismatches for every k. A flush takes 514 cycles (10.3 µs). Victim misses (page walks needed) rise +56 % at k = 16 and +235 % at k ≤ 2, while the other tenant is unaffected. Without the flush, cross-tenant evictions more than double. 1,581 ALMs (5 %), 266 M10K, setup slack +0.81 ns. In this phase misses are only counted, not timed; Phase 4b times them.
