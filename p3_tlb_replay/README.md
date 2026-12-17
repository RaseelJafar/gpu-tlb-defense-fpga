# Phase 3: full TLB on the DE1-SoC (test T4)

**Proves:** our hardware TLB (256 sets × 8 ways, 1 MB regions with 64 KB sub-entries, true LRU) reproduces akita's TLB **access by access**, with the published map and with the keyed map.
**Status:** simulation PASS · compiled · board confirmed. Full write-up: [PHASE3_SUMMARY.md](PHASE3_SUMMARY.md).

```mermaid
flowchart LR
    TR["trace ROM<br/>32,768 accesses<br/>+ akita outcome"] --> KEY["key ROM<br/>(key 3 for PID 1,<br/>key 7 for PID 2)"]
    KEY --> KI["keyed_index"] --> TLB["tlb_region<br/>256 × 8, true LRU"]
    TLB --> CMP{"hit / sub-fill /<br/>evict / cross<br/>= akita?"}
    TR --> CMP
    CMP --> CNT["counters"] --> HEX["HEX / LEDs"]
    SW9["SW9: always evict way 0"] -.-> TLB
```

## The trace

Two benign tenants take turns (time-sliced, 1,024 accesses each), 32,768 accesses in all, same virtual layout (base `0x7000_0000_0000`):

| Tenant | Behaviour | Footprint |
|---|---|---|
| PID 1, GEMM-like | Streams matrix A page by page, walks B with an 8 MB stride, reuses a 64-region C tile | ≈ 1,088 regions |
| PID 2, graph-like | 70 % of accesses to 400 hot regions, 30 % uniform over 4,096 regions | ≈ 4,096 regions |

There is no attack traffic in this phase; it checks the TLB itself.

## Files

| Path | What it is |
|---|---|
| `rtl/tlb_region.v` | The region TLB (no flush yet). Module page: [docs/modules/tlb_region.md](../docs/modules/tlb_region.md) |
| `rtl/top_p3.v` | Board top: trace ROM → key → index → TLB → compare → counters |
| `rtl/keyed_index.v` | Unchanged since Phase 1 |
| `tools/export_trace_test.go` | Go test in akita: generates the trace and runs akita's own `RegionSet` to record each outcome |
| `tools/pack_trace.py` | Packs the trace into `vectors/trace.hex` |
| `vectors/` | Trace, totals and keys. See [vectors/README.md](vectors/README.md) |
| `tb/tb_p3.v`, `run_t4.sh` | T4 in simulation: 5 runs like a person pressing buttons |
| `p3_tlb_replay.qpf/.qsf/.sdc`, `compile_p3.bat` | Quartus project (67 pins) and compile-only script |
| `logs/compile.log` | Quartus compile log |
| `t4_sim_result.log` | Simulation output |

## Run

**Simulate:** `sh run_t4.sh` (about 25 s). Expected: published and keyed runs with `mismatches=0`, two fault runs with about 21,000 mismatches, then `T4-sim: PASS`.

**On the board:** upload `output_files/p3_tlb_replay.sof`, set the switches, press KEY0 (about 3.9 ms), read HEX5..0 with SW2:0.

| Control | Meaning |
|---|---|
| KEY0 / KEY1 | Start (clears the TLB first) / clear results |
| SW8 | 0 = published map · 1 = secret key per tenant (LEDR8) |
| SW9 | Fault: always evict way 0 instead of the LRU way (LEDR6) |
| SW2:0 | 0 mismatches · 1 hits · 2 misses · 3 sub-fills · 4 valid evictions · 5 cross-tenant evictions · 6 cycles · 7 accesses checked |

| SW2:0 | Published (SW8 = 0) | Keyed (SW8 = 1) |
|---|---|---|
| 0 mismatches | `000000` | `000000` |
| 1 hits | `004C7F` | `004C86` |
| 2 misses | `003381` | `00337A` |
| 3 sub-fills | `002511` | `002517` |
| 4 valid evictions | `000673` | `000665` |
| 5 cross-tenant | `00006C` | `000054` |
| 6 cycles | `030102` | `030102` |
| 7 checked | `008000` | `008000` |

With SW9 = 1, mismatches should read `0052BA` (published) or `005403` (keyed), and LEDR9 lights.

## Results

0 mismatches in both modes; hit rate 59.76 % published vs 59.78 % keyed. 850 ALMs (3 %), 174 M10K (44 %), setup slack +4.53 ns (Fmax 64.7 MHz). Limitations (atomic fills, synthetic trace, no page walker yet) are in the summary, § 8.
