# Phase 1: keyed set index in simulation (test T1)

**Proves:** the Verilog keyed set index gives exactly the same set as akita's `keyedMap` for every test address and key.
**Status:** simulation PASS: 9,496 vectors, 16 keys, 0 errors. (No board run in this phase; Phase 2 puts the same file on the board.)

```mermaid
flowchart LR
    A["akita keyedMap<br/>(export_vectors_test.go)"] --> V["vectors/*.csv"]
    V --> H["tools/to_hex.py"] --> X["vectors/*.hex"]
    X --> TB["tb/tb_keyed_index.v"]
    RTL["rtl/keyed_index.v"] --> TB
    TB --> R["errors per key<br/>(must be 0)"]
```

## Files

| Path | What it is |
|---|---|
| `rtl/keyed_index.v` | The keyed GF(2) set-index unit. Module page: [docs/modules/keyed_index.md](../docs/modules/keyed_index.md) |
| `tb/tb_keyed_index.v` | Replays every golden vector, one per clock, and counts mismatches per key |
| `vectors/` | Golden keys and vectors from akita, as CSV, `.hex` (Icarus) and `.mif` (Quartus). See [vectors/README.md](vectors/README.md) |
| `tools/export_vectors_test.go` | Go test that runs inside akita and writes the CSVs |
| `tools/to_hex.py` | CSV → `.hex` and `.mif` |
| `quartus/` | Synthesis-only preview of the unit on the 5CSEMA5 (not a board design) |
| `run_t1.sh` | Runs T1 |
| `t1_result.log` | Output of the last run |

## Run

```sh
bash run_t1.sh
```

Expected last lines (the `$readmemh` "not enough words" warning is harmless: the memory is sized for 16,384 vectors):

```
T1: 9496 vectors, 16 keys, 0 errors -> PASS
simulated time:  189.91 us at 50 MHz (one vector per clock)
```

## The test vectors

16 keys: key 0 is the published map, keys 1 to 15 come from akita's `keyedMap`. The 9,496 vectors are, per kind (column `kind`):

| Kind | Count | What |
|---|---|---|
| `region0`, `allones`, `lowbits`, `highbits` | 16 each (one per key) | Edge cases: region 0, all address bits set, only low or only high region bits |
| `walk1` | 432 (27 per key) | A single 1 walking across the 27 region bits, which checks each key row bit by bit |
| `random` | 9,000 | Random addresses |

## Regenerate the vectors

See [docs/golden-data.md](../docs/golden-data.md) (use akita branch `phaseTwo`).
