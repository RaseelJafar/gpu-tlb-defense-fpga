# Module reference

One page per Verilog module: what it does, its ports and parameters, its timing, and how it is checked. The pages follow the source comments in each `.v` file; if they ever disagree, the code wins.

| Module | One line | Page |
|---|---|---|
| `keyed_index` | Keyed GF(2) set index: VA[46:20] + 8 key rows + offset → 8-bit set, 1 cycle | [keyed_index.md](keyed_index.md) |
| `tlb_region` | 256 × 8 region TLB with true LRU, hit / sub-fill / replace, and FlushPID | [tlb_region.md](tlb_region.md) |
| `sdram_ctrl` | Closed-page controller for the board's 64 MB SDRAM | [sdram_ctrl.md](sdram_ctrl.md) |
| `pt_walker` | Writes 4-level page tables into SDRAM and walks them on a TLB miss | [pt_walker.md](pt_walker.md) |
| `p5_core` | The fused detector: row reduction, rhythm DFT, honeypot, fusion, golden check | [p5_core.md](p5_core.md) |
| `live_det` | The same detector, run live on the TLB's fill counts one round at a time (Phases 7 to 9) | [p5_core.md](p5_core.md#phase-7-live_det) |
| `live_det2` | `live_det` time-shared between two channels, one per tenant (Phase 11) | [p5_core.md](p5_core.md#phase-11-live_det2-two-channels) |
| Board tops | `t0_smoke`, `top_de1soc`, `top_p3`, `top_p4`, `top_p4b`, `top_p5`, `top_p6`, `top_p7`, `top_p8`, `top_p9`, `top_p10`, `top_p11`: the test harness of each phase | [board-tops.md](board-tops.md) |
| Test units | `p2_unit`, `p4b_unit`, `p5_unit`: the Phase 2, 4b and 5 harnesses as units of the merged Phase 6 design | [board-tops.md](board-tops.md#phase-6-one-design-for-three-tests) |

**Conventions used in all modules**

- One clock domain, `clk` = 50 MHz, except the SDRAM clock in Phases 4b and 6 to 9 and the JTAG clock of the Sources & Probes blocks.
- A "pulse" input or output is high for exactly one clock cycle.
- `$readmemh` paths (`vectors/...`, `rom/...`) are relative to the phase folder. Run simulations and compiles from inside the phase folder, and do not rename those folders.
- Bit ranges such as VA[46:20] refer to the 47-bit GPU virtual address.
