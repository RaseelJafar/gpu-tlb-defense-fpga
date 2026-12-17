# `keyed_index`: keyed GF(2) set index

**File:** `rtl/keyed_index.v` (identical in `p1_keyed_index`, `p2_board_test`, `p3_tlb_replay`, `p4_rekey_flush`, `p4b_walk_timing`)
**Mirrors:** `setMap.index()` in `akita/mem/vm/tlb/keyed.go`

## What it does

Maps the 1 MB region number of an address to one of 256 TLB sets using a secret key:

```
set[r] = parity( VA[46:20] AND row[r] )    r = 0..7
set    = set XOR offset
```

Each output bit is a 27-input AND-XOR tree. Key 0 holds the published rows (row r takes bits 20+r, 28+r, 36+r, 44+r), so the same unit also computes the undefended, published hash. The key itself is computed in software (akita's `keyedMap`); the hardware only receives the rows and the offset.

```mermaid
flowchart LR
    VA["va_hi<br/>VA[46:20]"] --> AND["AND with row r<br/>(8 rows × 27 bits)"]
    ROWS["rows"] --> AND
    AND --> PAR["parity<br/>(XOR tree)"] --> X["XOR offset"]
    OFF["offset"] --> X
    X --> REG["register"] --> SET["set_idx"]
```

## Parameters

| Name | Default | Meaning |
|---|---|---|
| `W` | 27 | Width of the region number VA[46:20] |

## Ports

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `clk` | in | 1 | Clock |
| `va_hi` | in | W | VA[46:20] |
| `rows` | in | 8·W | Key rows; row r = `rows[r*W +: W]` |
| `offset` | in | 8 | Key offset (affine part) |
| `set_idx` | out | 8 | Set index, registered |

## Timing

One lookup per clock, 1 cycle latency (one output register).

## Cost (Phase 2, slow 85 °C corner, register to register)

| Variant | LUTs | Registers | Fmax |
|---|---|---|---|
| Fixed, published map | 9 | 35 | 665 MHz (clock-network limit) |
| Keyed linear (rows only) | 97 | 251 | 322 MHz |
| Keyed affine (rows + offset, used) | 97 | 259 | 319 MHz |

The offset costs 8 registers and no LUTs. Source: [`p2_board_test/PHASE2_SUMMARY.md`](../../p2_board_test/PHASE2_SUMMARY.md).

## Verification

- Phase 1: 9,496 vectors × 16 keys exported from akita, 0 errors in Icarus (`p1_keyed_index/run_t1.sh`).
- Phase 2: the same vectors on the board, 0 errors, signature `4F6B`; SW9 clears row 0 bit 0 of every key and gives 2,450 errors.
