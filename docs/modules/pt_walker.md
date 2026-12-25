# `pt_walker`: page tables in SDRAM and a hardware walker

**File:** `p4b_walk_timing/rtl/pt_walker.v`

## What it does

1. **INIT:** writes a 4-level radix page table for each tenant (PID 1 and 2) into SDRAM, covering every 64 KB page the trace can reach: 4,096 regions × 16 pages per tenant, **139,282 entries**, 28.2 ms on the board. It runs at the first start, and again only if the bad-leaf fault switch changes.
2. **WALK:** on a TLB miss, reads L0 → L1 → L2 → L3, each read using the pointer the previous read **returned** (dependent reads, as in a real walker), then checks that the leaf equals the leaf that belongs to (pid, VA). Otherwise `walk_err`.

| Level | VA bits | Entries used | Points to |
|---|---|---|---|
| L0 | VA[46:38] | 1 (index `L0IDX`: 448, or 0 for the Phase 8 GEMM) | the L1 table |
| L1 | VA[37:29] | 8 | 8 L2 tables |
| L2 | VA[28:20] | 512 per table | one L3 table per 1 MB region |
| L3 | VA[19:16] | 16 per table | leaf for each 64 KB page |

Each entry is 32 bits (2 SDRAM words): `{valid, level tag[5:0], next base or leaf[24:0]}`.

## Parameters

| Parameter | Default | Meaning |
|---|---|---|
| `L0IDX` | 448 | VA[46:38] of the mapped space, the one L0 entry that is written. Added in Phase 8, whose GEMM addresses have VA[46:38] = 0; in Phases 4b, 6 and 7 the value 448 is fixed in the code |

## Ports

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `clk` | in | 1 | Clock |
| `init_start` | in | 1 | Pulse: (re)write all page tables |
| `fault_leaf` | in | 1 | Test: tenant-2 leaves written with bit 0 flipped |
| `walk_start` | in | 1 | Pulse: walk (`walk_pid`, `walk_vp`) |
| `walk_pid` | in | 2 | Tenant |
| `walk_vp` | in | 31 | VA[46:16] |
| `busy` | out | 1 | INIT or WALK in progress |
| `init_done`, `walk_done` | out | 1 | Pulses |
| `walk_err` | out | 1 | Valid with `walk_done`: wrong or missing entry |
| `m_*` | | | Request port to `sdram_ctrl` (`m_ready`, `m_req`, `m_we`, `m_addr`, `m_wdata`, `m_done`, `m_rdata`) |

## Timing (measured on the board)

One walk = 4 reads ≈ 12.5 cycles each = **50 cycles (1.0 µs)**; up to 56 cycles when a refresh falls in the walk.

## Verification

- Walks = misses in every mode (each miss triggers exactly one walk).
- Bad-leaf fault (SW7) gives exactly 9,776 walk errors = tenant 2's miss count: every bad leaf caught, no good one flagged.
