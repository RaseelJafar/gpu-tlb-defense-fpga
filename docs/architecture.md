# Architecture

How the hardware is put together, from the smallest block to the full Phase 4b and Phase 5 designs. For each module's ports and parameters, see [modules/](modules/).

## 1. Target and clocking

| Item | Value |
|---|---|
| Board | Terasic DE1-SoC |
| FPGA | Intel Cyclone V SE 5CSEMA5F31C6: 32,070 ALMs, 397 M10K memory blocks, 87 DSP blocks |
| Clock | `CLOCK_50`, 50 MHz (20 ns per cycle). Phase 4b adds a PLL for the SDRAM clock |
| External memory | 64 MB SDRAM, ISSI IS42S16320F, 16-bit (used from Phase 4b) |
| Tools | Quartus Prime Lite 25.1std (synthesis, fit, timing), Icarus Verilog (simulation) |
| Inputs and outputs | KEY0 to KEY3, SW0 to SW9, LEDR0 to LEDR9, HEX0 to HEX5; JTAG In-System Sources & Probes in 4b and 5 |

All golden data and test traces are stored in **on-chip ROM** (M10K blocks) loaded with `$readmemh` when the FPGA is configured. That is why memory, not logic, is the limiting resource (Phase 5 uses 92 % of M10K).

## 2. Building blocks

```mermaid
flowchart LR
    KI["keyed_index<br/>VA[46:20] + key → set<br/>(Phase 1)"]
    TLB["tlb_region<br/>256 × 8 region TLB, true LRU<br/>+ FLUSH (Phase 3, 4)"]
    SD["sdram_ctrl<br/>closed-page SDRAM controller<br/>(Phase 4b)"]
    PW["pt_walker<br/>4-level page tables + walker<br/>(Phase 4b)"]
    DET["p5_core<br/>rhythm DFT + honeypot + fusion<br/>(Phase 5)"]
    KI --> TLB
    TLB -- "miss" --> PW
    PW --> SD
```

| Module | File | Phases | Page |
|---|---|---|---|
| `keyed_index` | `rtl/keyed_index.v` | 1 to 4b (identical copy in each) | [modules/keyed_index.md](modules/keyed_index.md) |
| `tlb_region` | `rtl/tlb_region.v` | 3 (no flush), 4 and 4b (with flush) | [modules/tlb_region.md](modules/tlb_region.md) |
| `sdram_ctrl` | `p4b_walk_timing/rtl/sdram_ctrl.v` | 4b | [modules/sdram_ctrl.md](modules/sdram_ctrl.md) |
| `pt_walker` | `p4b_walk_timing/rtl/pt_walker.v` | 4b | [modules/pt_walker.md](modules/pt_walker.md) |
| `p5_core` | `p5_detector/rtl/p5_core.v` | 5 | [modules/p5_core.md](modules/p5_core.md) |
| Board tops | `top_de1soc.v`, `top_p3.v`, `top_p4.v`, `top_p4b.v`, `top_p5.v` | one per phase | [modules/board-tops.md](modules/board-tops.md) |

> Each phase folder holds its own copy of the shared modules so that it compiles on its own. The copies of `keyed_index.v` are byte-identical in Phases 1 to 4b; `tlb_region.v` is identical in 4 and 4b, and Phase 3 has the earlier version without FLUSH.

## 3. The common pattern: a checker around the block under test

Every board design wraps the block under test in the same harness:

```mermaid
flowchart LR
    K0["KEY0<br/>(debounced,<br/>synchronised)"] --> FSM["Control FSM<br/>IDLE → RUN → DONE"]
    ROM["Golden ROM<br/>input + expected output"] --> DUT["Block under test"]
    FSM --> ROM
    DUT --> CMP{"compare"}
    ROM --> CMP
    CMP --> CNT["Counters<br/>mismatches, hits, cycles,<br/>signature"]
    SW["Fault switches"] -. "break the DUT<br/>on purpose" .-> DUT
    CNT --> HEX["HEX / LEDs<br/>or JTAG probes"]
```

- **Golden ROM:** each entry holds the input (an address, a trace access) and the answer akita or the PoC produced for it.
- **Counters:** mismatches must be 0; other counters (hits, evictions, cycles) are compared with the golden totals.
- **Signature:** a rotate-XOR of every output, a fingerprint of the whole run that must match simulation.
- **Fault switches:** negative controls that must make the counters fail.
- **Inputs from another clock** (buttons, switches, and JTAG sources in 4b and 5) pass through a 2-flop synchroniser. Buttons are also debounced (2¹⁹ cycles = 10.5 ms).

## 4. Phase by phase data paths

### Phase 2: keyed index on the board

A 4-stage pipeline, one vector per clock: read vector → read its key → `keyed_index` → compare. 9,496 vectors in 9,501 cycles (190 µs).

### Phase 3: full TLB replay

```
KEY0 → clear TLB (256 cycles) → for each of 32,768 accesses:
  FETCH  trace word (pid, VA)   KEY  tenant's key   IDX  keyed_index → set
  REQ    tlb_region access      WAIT read set → compare 8 ways → hit / sub-fill / replace + LRU → write set
         compare {hit, subfill, evict, cross} with akita's 4 bits → counters
```

6 cycles per access. One TLB set (8 ways × 46 bits + a 24-bit LRU order = 392 bits) is one word of on-chip RAM, so an access is a read-modify-write of one word.

### Phase 4: re-key + flush

Before the first access of round r, if r mod k = 0: the epoch register increments, the victim (PID 1) switches to `epoch_keys[epoch]`, and `tlb_region` runs FLUSH over all 256 sets (2 cycles per set, 514 cycles in all). PID 2 stays on the published map. One round = 1,024 accesses.

### Phase 4b: timed page walks

```mermaid
flowchart LR
    TR["trace ROM"] --> KI["keyed_index"] --> TLB["tlb_region"]
    TLB -- "miss: stall" --> PW["pt_walker<br/>4 dependent reads"]
    PW --> SC["sdram_ctrl"] --> SD[("64 MB SDRAM<br/>on the board")]
    PW -- "walk done, leaf checked" --> TLB
    PLL["PLL<br/>logic 50 MHz @ 0°<br/>SDRAM 50 MHz @ 306°"] --> SC
    TLB --> CNT["counters: walks, walk errors,<br/>avg/min/max walk, run cycles"]
    CNT --> JT["HEX + JTAG probes 'P4B'"]
```

On every miss the TLB stops until the walker has read L0 → L1 → L2 → L3 from SDRAM, each read using the pointer the previous one returned. At start-up the walker writes 139,282 page-table entries (28.2 ms).

### Phase 5: the detector

`p5_core` replays 42 recorded traces in 168 runs. For each round prefix it reduces a 256-set fill row to a sum S and a dark-set sum D, updates running sums, computes up to 9 DFT bins with an exact twiddle table, divides to get C and H in Q24 fixed point, fuses them with A and B, and compares with the threshold and with the PoC's own alarm. See [modules/p5_core.md](modules/p5_core.md).

## 5. Resource use

| Phase | ALMs | Registers | M10K (of 397) | DSP | Pins | Setup slack @ 50 MHz |
|---|---|---|---|---|---|---|
| 0 | 24 | — | 0 | 0 | — | +17.3 ns |
| 2 | 352 (1 %) | 469 | 52 | 0 | 67 | +13.08 ns |
| 3 | 850 (3 %) | 431 | 174 (44 %) | 0 | 67 | +4.53 ns |
| 4 | 1,581 (5 %) | 818 | 266 | 0 | 67 | +0.81 ns |
| 4b | 2,202 (7 %) | 1,976 | 266 | 0 | 106 | +1.20 ns |
| 5 | 1,924 (6 %) | — | 364 (92 %) | 23 | 67 | +2.13 ns |

"—" means the value is not recorded in the phase logs we have. The critical path from Phase 3 on is the TLB update (RAM read → compare 8 ways → choose victim → update LRU → write). Adding FLUSH in Phase 4 lowered Fmax from 64.7 to 52.8 MHz; pipelining the 8-way compare is the planned fix if a merged design needs more margin.
