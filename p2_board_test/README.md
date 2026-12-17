# Phase 2: keyed index on the DE1-SoC (tests T2 and T3)

**Proves:** the keyed set index from Phase 1 gives bit-exact results on real silicon (T2), and costs under 1 % of the FPGA (T3).
**Status:** simulation PASS · compiled · board confirmed. Full write-up: [PHASE2_SUMMARY.md](PHASE2_SUMMARY.md).

```mermaid
flowchart LR
    K0["KEY0"] --> FSM["FSM<br/>IDLE → RUN → DRAIN → DONE"]
    FSM --> VR["vector ROM<br/>(9,496 × 48 bits)"]
    VR --> KR["key ROM<br/>(16 × 224 bits)"] --> KI["keyed_index"] --> CMP{"= expected?"}
    VR --> CMP
    CMP --> C["errors, vectors, cycles,<br/>signature, first bad key"] --> HEX["HEX / LEDs"]
    SW9["SW9 fault:<br/>clear row0 bit0"] -.-> KR
```

A 4-stage pipeline checks one vector per clock: 9,496 vectors in 9,501 cycles (190 µs).

## Files

| Path | What it is |
|---|---|
| `rtl/keyed_index.v` | Unchanged from Phase 1 |
| `rtl/top_de1soc.v` | Board wrapper: ROMs, checker pipeline, counters, HEX/LEDs, debounced buttons |
| `vectors/` | Copies of Phase 1's `index_vectors.hex` and `keys.hex` (formats: [../p1_keyed_index/vectors/README.md](../p1_keyed_index/vectors/README.md)) |
| `tb/tb_top.v`, `run_t2.sh` | T2 in simulation: presses KEY0 like a person and reads the displays |
| `tb/tb_cost.v`, `run_t3.sh` | Functional check of the three cost variants (`t3_func_result.log`) |
| `cost/` | T3: fixed, linear and affine variants for the cost table. **Compile only, never program.** See [cost/README.md](cost/README.md) |
| `p2_board_test.qpf/.qsf/.sdc` | Board project; 67 pins assigned from the DE1-SoC manual |
| `compile_all.bat` | Compiles the board test and the 3 cost variants (does not program) |
| `logs/` | Quartus compile logs of all 4 projects and progress markers |
| `t2_sim_result.log`, `t3_func_result.log` | Simulation outputs |

## Run

**Simulate:** `sh run_t2.sh`. Expected:

```
SW9=0 : errors=0000 checked=2518 (9496) cycles=251d (9501) sig=4f6b first_bad_key=ff ...
SW9=1 : errors=0992 checked=2518 (9496) cycles=251d (9501) sig=f438 first_bad_key=00 ...
T2-sim: PASS (normal 0 errors, fault caught with 2450 errors, repeat run identical, sig=4f6b)
```

T3 check: `sh run_t3.sh`. Expected: `T3-func: PASS` (same as the saved `t3_func_result.log`).

**On the board:** upload `output_files/p2_board_test.sof`, press KEY0.

| Control | Meaning |
|---|---|
| KEY0 / KEY1 | Start a run / clear |
| SW9 | Fault injection: clear bit 0 of row 0 of every key |
| SW1:0 → HEX3..0 | `00` errors · `01` vectors checked · `10` cycles · `11` signature |
| HEX5:4 | Key id of the first mismatch (`FF` = none) |
| LEDR0 / LEDR9 | PASS / FAIL (LEDR1 running, LEDR2 done, LEDR7 heartbeat, LEDR8 fault on) |

| Check | Expected on HEX |
|---|---|
| Normal | `0000` errors, LEDR0 on; `2518` vectors, `251D` cycles, `4F6B` signature |
| SW9 = 1 | `0992` (2,450) errors, first bad key `00`, LEDR9 on |

## Results

Board = simulation = independent Python model = akita (same signature `4F6B`). 352 ALMs (1 %), 52 M10K, setup slack +13.08 ns. Cost table in [cost/README.md](cost/README.md).
