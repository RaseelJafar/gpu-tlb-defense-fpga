# `tlb_region`: 256 × 8 region TLB with true LRU and FlushPID

**File:** `rtl/tlb_region.v`. Phase 3 has the version without FLUSH; Phases 4 and 4b share the version with FLUSH (byte-identical).
**Mirrors:** akita's `internal.RegionSet` (`akita/mem/vm/tlb/internal/region_set.go`), `Visit()`, and `FlushPID` / `Invalidate` / `moveToLRU`.

## What it does

The last-level TLB used in the Phase Two simulations:

| Property | Value |
|---|---|
| Sets × ways | 256 × 8 = 2,048 entries |
| One way | One 1 MB region of one tenant: `{valid, pid, region VA[46:20]}` plus 16 sub-entry valid bits (one per 64 KB page) |
| Replacement | True LRU per set, stored as an ordered list of the 8 way numbers (position 0 = least recently used). After clear: way 0 (oldest) … way 7 |
| Storage | One set = 8 × 46 + 24 = 392 bits = one word of on-chip RAM |

Each access has exactly one outcome:

| Outcome | Condition | Effect |
|---|---|---|
| Hit | Region resident for this pid and the sub-entry bit set | Way becomes MRU |
| Sub-fill | Region resident, sub-entry bit clear | Set the bit, way becomes MRU, no eviction |
| Replace | Region not resident | Evict the LRU way, install the region; `evict_valid` if the victim way was valid, `evict_cross` if it belonged to the other pid |

**FLUSH** (Phases 4, 4b) drops every way owned by `flush_pid` in all 256 sets. Ways are scanned 0..7 and each dropped way moves to the LRU end, so the new order is: dropped ways in descending way number, then the others in their old order (same as akita).

## Ports

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `clk` | in | 1 | Clock |
| `clr` | in | 1 | Pulse: invalidate all sets (256 cycles) |
| `fault_lru` | in | 1 | Test only: always evict way 0 instead of the LRU way |
| `flush` | in | 1 | Pulse: FlushPID(`flush_pid`) over all sets *(Phases 4, 4b)* |
| `flush_pid` | in | 2 | Tenant to flush *(Phases 4, 4b)* |
| `req` | in | 1 | Pulse: one access |
| `req_set` | in | 8 | Set index from `keyed_index` |
| `req_pid` | in | 2 | Tenant id |
| `req_region` | in | 27 | VA[46:20] |
| `req_sub` | in | 4 | VA[19:16], the 64 KB page inside the region |
| `req_op` | in | 2 | *(Phase 9)* 0 access, 1 probe: is the region resident? read-only, no insert and no LRU change; 2 prime: if missing, evict the LRU way and install it, then make it most recent (akita's `TLB.Prime`). For probe and prime, `hit` means the region is resident |
| `busy` | out | 1 | Operation in progress |
| `done` | out | 1 | Pulse: the outcome outputs are valid |
| `hit`, `subfill`, `evict_valid`, `evict_cross` | out | 1 each | Outcome of the access |
| `evict_pid` | out | 2 | *(Phase 10)* Tenant of the evicted way, valid with `evict_valid` |
| `flushed` | out | 12 | Ways dropped by the last flush, valid with `done` *(Phases 4, 4b)* |

No parameters; sizes are fixed by local parameters (`NW = 8`, `WAYW = 46`, `ORDW = 24`).

## Timing

- Access: read-modify-write, 1 cycle read + 1 cycle update and write. The Phase 3 top spends 6 cycles per access in total.
- Clear: 256 cycles. Flush: 2 cycles per set, 512 cycles (514 with control overhead).
- This update path is the critical path of Phases 3 to 4b: Fmax 64.7 MHz without FLUSH, 52.8 MHz with it.

## Verification

- Phase 3: 32,768 accesses, published and keyed maps, 0 mismatches against akita; `fault_lru` gives about 21,000 mismatches.
- Phase 4: same trace with re-key every k = 1, 2, 4, 8, 16 rounds and flush, 0 mismatches; re-key without flush gives 289 (k = 16) to 2,954 (k = 1).
