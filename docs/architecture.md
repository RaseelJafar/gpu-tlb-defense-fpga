# Architecture

How the hardware is put together, from the smallest block to the full Phase 4b to Phase 11 designs. For each module's ports and parameters, see [modules/](modules/).

## 1. Target and clocking

| Item | Value |
|---|---|
| Board | Terasic DE1-SoC |
| FPGA | Intel Cyclone V SE 5CSEMA5F31C6: 32,070 ALMs, 397 M10K memory blocks, 87 DSP blocks |
| Clock | `CLOCK_50`, 50 MHz (20 ns per cycle). Phase 4b adds a PLL for the SDRAM clock |
| External memory | 64 MB SDRAM, ISSI IS42S16320F, 16-bit (used from Phase 4b) |
| Tools | Quartus Prime Lite 25.1std (synthesis, fit, timing), Icarus Verilog (simulation) |
| Inputs and outputs | KEY0 to KEY3, SW0 to SW9, LEDR0 to LEDR9, HEX0 to HEX5; JTAG In-System Sources & Probes in 4b to 11 |

All golden data and test traces are stored in **on-chip ROM** (M10K blocks) loaded with `$readmemh` when the FPGA is configured. That is why memory, not logic, is the limiting resource (Phase 5 uses 92 % of M10K, Phase 6 94 %).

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
| `pt_walker` | `p4b_walk_timing/rtl/pt_walker.v` | 4b, 6 to 9, 11 | [modules/pt_walker.md](modules/pt_walker.md) |
| `p5_core` | `p5_detector/rtl/p5_core.v` | 5, 6 | [modules/p5_core.md](modules/p5_core.md) |
| `live_det` | `p7_live_loop/rtl/live_det.v` | 7, 8, 9 | [modules/p5_core.md](modules/p5_core.md#phase-7-live_det) |
| `live_det2` | `p11a_rekey_static_k64_k32_k1/rtl/live_det2.v` | 11 | [modules/p5_core.md](modules/p5_core.md#phase-11-live_det2-two-channels) |
| Test units | `p6_demo/rtl/p2_unit.v`, `p4b_unit.v`, `p5_unit.v` | 6 | [modules/board-tops.md](modules/board-tops.md#phase-6-one-design-for-three-tests) |
| Board tops | `top_de1soc.v`, `top_p3.v`, `top_p4.v`, `top_p4b.v`, `top_p5.v`, `top_p6.v`, `top_p7.v`, `top_p8.v`, `top_p9.v`, `top_p10.v`, `top_p11.v` | one per phase | [modules/board-tops.md](modules/board-tops.md) |

> Each phase folder holds its own copy of the shared modules so that it compiles on its own. The copies of `keyed_index.v` are byte-identical in Phases 1 to 9 and 11, `sdram_ctrl.v` in 4b, 6 to 9 and 11, and `pt_walker.v` in 4b, 6 and 7 (Phase 8 adds the parameter `L0IDX`, the top-level page-table index of the mapped space, and Phases 9 and 11 use the Phase 8 file). `tlb_region.v` is identical in 4 and 4b; Phase 3 has the earlier version without FLUSH, and Phase 6 adds one line that keeps the TLB in M10K (the same file is used in Phases 7 and 8; Phase 9 adds the attacker's probe and prime operations, and Phase 10 the `evict_pid` output, which Phase 11 reuses).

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
- **Inputs from another clock** (buttons, switches, and JTAG sources in 4b to 11) pass through a 2-flop synchroniser. Buttons are also debounced (2¹⁹ cycles = 10.5 ms).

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

### Phase 6: three tests in one design

```mermaid
flowchart LR
    K["KEY0 to KEY3, SW0 to SW9<br/>(synchronised, debounced)"] --> SEL["top_p6<br/>test select (KEY1)"]
    SEL --> U2["p2_unit<br/>Phase 2 datapath"]
    SEL --> U4["p4b_unit<br/>Phase 4b datapath"]
    SEL --> U5["p5_unit<br/>p5_core"]
    U4 <--> SD[("SDRAM")]
    U2 --> MUX["HEX / LED mux<br/>+ test name"]
    U4 --> MUX
    U5 --> MUX
    U2 --> JT["JTAG 'P2', 'P4B', 'P5'"]
    U4 --> JT
    U5 --> JT
```

Each phase's datapath became a unit with the same counters and JTAG layout as before; the PLL, buttons, display and LEDs moved into `top_p6`. Only the selected unit receives KEY0, and the display shows that unit's value exactly as its own phase did. To fit the memory, the trace and vector ROM words are packed narrower (same data) and the detector runs 13 of the 42 traces.

### Phase 7: the live loop

```mermaid
flowchart LR
    RC["round control<br/>96 rounds × 1,024 accesses"] --> TMR{"round r,<br/>r mod k = 0?"}
    TMR -- "yes" --> RK["new victim key<br/>+ FlushPID"]
    RK --> TLB
    TMR -- "no" --> TLB["keyed_index + tlb_region<br/>+ page walks in SDRAM"]
    TLB -- "fills per set" --> FR["fill RAM"]
    FR --> DET["live_det"]
    DET --> CMP{"misses, score, alarm<br/>= golden ROM?"}
    CMP --> CNT["counters, HEX,<br/>JTAG 'P7'"]
```

A round has three steps. At its start, if r is a multiple of k, the victim switches to the next epoch key and its entries are flushed. During the round, the Phase 4b datapath serves 1,024 accesses and a small RAM counts the fills of each of the 256 sets. At its end, `live_det` reads that RAM and scores all rounds so far with the Phase 5 arithmetic, keeping its running sums from round to round. The round's miss count, score and alarm are then compared with the golden ROM. The alarm is reported only; the re-key always follows the timer.

### Phase 8: MGPUSim's GEMM, replayed

```mermaid
flowchart LR
    ROM["event ROM<br/>H hit, F fill,<br/>R round end, K re-key"] --> GAP["wait the recorded gap<br/>(GPU cycles / 20)"]
    GAP --> KI["keyed_index"] --> TLB["tlb_region<br/>+ page walks in SDRAM"]
    TLB -- "fills per set" --> FM["fill matrix RAM<br/>round × set"]
    FM --> DET["live_det"]
    TLB --> CMP{"hit, set, flush count,<br/>matrix = recording?"}
    DET --> CNT["counters, HEX,<br/>JTAG 'P8'"]
    CMP --> CNT
```

`top_p8` reads one event at a time from the ROM and waits the gap MGPUSim recorded before it; a page walk stalls the replay, as a miss does in Phase 4b. A hit must hit and a fill must land in akita's set; a re-key event switches the victim to the next MGPUSim epoch key and must flush exactly akita's number of entries. A round event closes the round: `live_det` scores the round's fill counts and the round record is stored. The whole fill matrix (up to 128 rounds × 256 sets) stays in RAM so the JTAG script can read it back. In what-if mode the board ignores the recorded re-keys and re-keys every k rounds itself. The eight recordings do not fit in one FPGA, so four builds (A to D) use the same RTL with different ROMs.

### Phase 9: the attacker on the chip

```mermaid
flowchart LR
    ES["eviction-set ROM<br/>2,048 attacker regions<br/>(key 0)"] --> AU["attacker unit<br/>prime / probe"]
    EV["victim event ROM<br/>(Phase 8 format)"] --> RP["victim replay"]
    AU -- "prime, probe" --> TLB["tlb_region<br/>+ page walks in SDRAM"]
    RP -- "access" --> TLB
    TLB -- "victim fills" --> FM["fill matrix RAM"]
    TLB -- "attacker regions gone" --> PM["probe matrix RAM<br/>round × set × 4 bits"]
    FM --> DET["live_det<br/>(victim or attacker view)"]
    FM --> CNT["counters, HEX,<br/>JTAG 'P9'"]
    PM --> CNT
    DET --> CNT
```

`top_p9` adds an attacker unit to the Phase 8 replay. It shares the TLB port through a request type: an ordinary access, a probe (read-only: no insert, no LRU change) or a prime (install the region if it is missing and make it most recent), as akita's `tlb_probe.go` does. Before the first event and after every round the unit primes all 2,048 attacker regions; at every round end it probes them and writes the count for each set into the probe matrix RAM. The victim's fills evict attacker entries in the TLB itself, so the cross-tenant evictions are real. The attacker's own cycles are not added to the run time.

### Phase 10: the decoy

```mermaid
flowchart LR
    VR["victim fingerprint ROM<br/>500 × 256 counts"] --> LOOP
    DR["decoy stream ROM<br/>(the PoC's draws)"] --> DU["decoy unit"] --> LOOP
    RG["region tables<br/>attacker, victim, decoy"] --> LOOP
    LOOP["TLB-operation loop<br/>prime, install, probe"] --> TLB["tlb_region<br/>(evict_pid)"]
    TLB -- "attacker regions gone" --> PM["probe RAM<br/>fingerprint × set × 4 bits"]
    TLB -- "who was evicted" --> CNT["counters, HEX,<br/>JTAG 'P10'"]
    PM --> CNT
```

`top_p10` drives one loop of TLB operations per fingerprint: clear, prime the attacker's 2,048 regions, install the victim's `c[s]` regions in each set, let the decoy unit install its `d[s]` regions, then probe. `tlb_region` reports which tenant lost each evicted way (`evict_pid`), so the chip counts the decoy's cost to the victim. There is no page walk and no re-key in this phase: all three tenants use the published map, and the SDRAM is idle.

### Phase 11: detect, deceive and prevent on one chip

```mermaid
flowchart LR
    EV["event ROM<br/>(MGPUSim recordings)"] --> TLB["keyed index +<br/>tlb_region<br/>+ page walks"]
    ATK["attacker unit<br/>prime / probe"] --> TLB
    DEC["decoy unit<br/>(armed by the alarm)"] --> TLB
    TLB --> C0["victim fills<br/>per set"]
    TLB --> C1["other tenant's<br/>accesses per set"]
    C0 --> DET["live_det2<br/>ch 0 / ch 1"]
    C1 --> DET
    DET -- "alarm" --> DEC
    TMR["re-key timer<br/>every k rounds"] --> FL["new key + FlushPID"] --> TLB
```

`top_p11` is Phase 9's replay and attacker unit with three additions: the Phase 10 decoy unit, a counter of each tenant's TLB accesses per set, and `live_det2`, which scores both tenants each round. The alarm arms the decoy for every later round. Re-keying stays on a fixed round count and does not listen to the alarm, so a tenant cannot cause re-keys. The design is compiled into five builds that differ only in their ROMs and `NEV`.

### Phase 12: the demo in flash

No new hardware. Build 11b's bitstream is converted unchanged into a flash image (`quartus_cpf -c -d EPCS128 -s 5CSEMA5`), so the whole Phase 11 design starts at power-on and is run with SW9..SW0, KEY0, KEY1, the HEX displays and the LEDs. See [`p12_demo_flash/`](../p12_demo_flash/).

## 5. Resource use

| Phase | ALMs | Registers | M10K (of 397) | DSP | Pins | Setup slack @ 50 MHz |
|---|---|---|---|---|---|---|
| 0 | 24 | — | 0 | 0 | — | +17.3 ns |
| 2 | 352 (1 %) | 469 | 52 | 0 | 67 | +13.08 ns |
| 3 | 850 (3 %) | 431 | 174 (44 %) | 0 | 67 | +4.53 ns |
| 4 | 1,581 (5 %) | 818 | 266 | 0 | 67 | +0.81 ns |
| 4b | 2,202 (7 %) | 1,976 | 266 | 0 | 106 | +1.20 ns |
| 5 | 1,924 (6 %) | — | 364 (92 %) | 23 | 67 | +2.13 ns |
| 6 | 4,448 (14 %) | 4,940 | 374 (94 %) | 23 | 106 | +0.20 ns |
| 7 | 2,988 (9 %) | 2,804 | 221 (56 %) | 23 | 106 | +1.36 ns |
| 8, build A | 3,126 (10 %) | — | 346 (87 %) | 23 | 106 | +1.34 ns |
| 8, build B | 3,014 (9 %) | — | 246 (62 %) | 23 | 106 | +1.53 ns |
| 8, build C | 3,076 (10 %) | — | 350 (88 %) | 23 | 106 | +1.56 ns |
| 8, build D | 3,060 (10 %) | — | 286 (72 %) | 23 | 106 | +1.56 ns |
| 9a | 3,375 (11 %) | — | 388 (98 %) | 23 | 106 | +2.06 ns |
| 9b (k16) | 3,336 (10 %) | — | 372 (94 %) | 23 | 106 | +1.57 ns |
| 9c (k8) | 3,327 (10 %) | — | 376 (95 %) | 23 | 106 | +0.38 ns |
| 10 | 1,631 (5 %) | — | 292 (74 %) | — | 106 | +1.67 ns |
| 11a | 4,075 (13 %) | — | 374 (94 %) | 23 | 106 | +1.27 ns |
| 11b (k16) | 4,015 (13 %) | — | 390 (98 %) | 23 | 106 | +1.37 ns |
| 11c | 4,008 (12 %) | — | 370 (93 %) | 23 | 106 | +1.07 ns |
| 11d | 4,106 (13 %) | — | 334 (84 %) | 23 | 106 | +0.68 ns |
| 11e | 3,969 (12 %) | — | 190 (48 %) | 23 | 106 | +0.45 ns |

"—" means the value is not recorded in the phase logs we have. The critical path from Phase 3 on is the TLB update (RAM read → compare 8 ways → choose victim → update LRU → write). Adding FLUSH in Phase 4 lowered Fmax from 64.7 to 52.8 MHz; the merged Phase 6 design still meets timing, with +0.20 ns, and pipelining the 8-way compare is the planned fix if more margin is needed.
