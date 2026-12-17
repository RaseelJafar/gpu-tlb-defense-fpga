# `sdram_ctrl`: closed-page SDRAM controller

**File:** `p4b_walk_timing/rtl/sdram_ctrl.v`
**Chip:** ISSI IS42S16320F on the DE1-SoC, 64 MB = 32M × 16, 4 banks, 8,192 rows, 1,024 columns.

## What it does

A deliberately simple controller: every request moves one 32-bit word (a burst of 2 × 16 bits) and opens and closes its row (READ/WRITE with auto-precharge). A page walk's reads are scattered and dependent, so each read paying the full row cost is the realistic case.

- Power-up: 200 µs wait, precharge all, auto refreshes, mode register (burst write, CL 3, sequential, BL 2).
- Auto refresh every 380 cycles (7.6 µs, under the 7.8 µs limit).
- A request that arrives in the same cycle a refresh becomes due is held (`pend` register) and served afterwards. This fixed a bug found in simulation, see [../bugs-and-lessons.md](../bugs-and-lessons.md).
- Word address (25 bits) = `{row[12:0], bank[1:0], col[9:0]}`.

## Parameters

| Name | Default | Meaning |
|---|---|---|
| `INIT_WAIT` | 10000 | Power-up wait in cycles (200 µs at 50 MHz). The testbench uses a smaller value |
| `REF_EVERY` | 380 | Cycles between auto refreshes |
| `CL` | 3 | CAS latency |

Fixed timing (cycles of 20 ns, rounded up): tRCD 2, tRP 2, tRFC 5, tMRD 2, write recovery 2.

## Ports

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `clk` | in | 1 | Logic clock, 50 MHz |
| `sample_late` | in | 1 | Capture read data one cycle later (board fallback, SW8) |
| `req` | in | 1 | Pulse while `ready`; held internally until served |
| `we` | in | 1 | 1 = write, 0 = read |
| `addr` | in | 25 | Word address, even (BL2 pair) |
| `wdata` | in | 32 | `{high word, low word}`; low word at `addr` |
| `ready` | out | 1 | Can accept a request |
| `done` | out | 1 | Pulse: write finished or `rdata` valid |
| `rdata` | out | 32 | Read data |
| `init_done` | out | 1 | Power-up sequence finished |
| `refreshes` | out | 24 | Refresh counter |
| `sd_a`, `sd_ba`, `sd_cs_n`, `sd_ras_n`, `sd_cas_n`, `sd_we_n`, `sd_cke`, `sd_dqm`, `sd_dq` | out / inout | | SDRAM pins (`sd_dq` is bidirectional) |

## Clocking

A PLL makes two 50 MHz clocks: logic at 0° and `DRAM_CLK` at 306° (3 ns early). Commands then have about 17 ns setup at the chip and read data lands in the middle of its valid window. The `.sdc` sets the SDRAM I/O as false paths because the registers sit in the I/O cells; the margin was worked out by hand (see `PHASE4B_SUMMARY.md`) and confirmed on the board by the SW8 test.

## Verification

- `tb/sdram_model.v`, a behavioural model with board-like pin delays, data valid only in its real window (X outside it), and checks of every command against the datasheet timing. Phase 4b simulation: 0 timing violations.
- On the board: 0 walk errors in normal mode; capturing one cycle late (SW8) breaks every walk (13,185 errors), so the capture timing is shown to matter and to be right.
