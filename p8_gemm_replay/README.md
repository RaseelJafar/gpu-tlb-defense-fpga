# Phase 8: MGPUSim's real GEMM, replayed on the FPGA

**Proves:** the FPGA reproduces the architectural model (ARCH) event for event on a real GPU workload. MGPUSim ran a 1024³ GEMM eight times (k = off, 1, 2, 4, 8, 16, 32, 64) and recorded every event that changed its last-level TLB. The board replays each recording through its own keyed index, TLB and real page walks in SDRAM: every hit hits, every set equals akita's set, every flush removes akita's number of entries, and the per-round, per-set fill matrix equals MGPUSim's, cell by cell.
**Status:** simulation PASS · 4 builds compiled, timing met · all 32 board settings match the model, read over JTAG (`ALL MATCH`, `MATRICES ALL MATCH`). Full write-up: [PHASE8_SUMMARY.md](PHASE8_SUMMARY.md).

```mermaid
flowchart LR
    MG["MGPUSim + akita<br/>1024³ GEMM, 8 runs<br/>(recorder patch)"] --> EV["event streams<br/>H hit, F fill,<br/>R round end, K re-key"]
    EV --> PK["tools/pack_p8.py"] --> ROM["event ROM<br/>+ page dictionary"]
    ROM --> RP["replay in GPU time<br/>1 FPGA cycle = 20 GPU cycles"]
    RP --> KI["keyed_index"] --> TLB["tlb_region"]
    TLB -- "miss" --> PW["pt_walker"] <--> SD[("SDRAM")]
    TLB --> FM["fill matrix<br/>per round, per set"]
    FM --> DET["live_det<br/>(Phase 7)"]
    FM --> CMP{"= MGPUSim?"}
    DET --> CMP
```

## How the replay works

1. **Recording.** A read-only recorder added to MGPUSim's last-level TLB (`tools/akita_eventhook.patch`, `tools/mgpusim_liverekey_events.patch`) writes every event that changes the TLB, with its GPU cycle: `H` a lookup that hits, `F` a fill after a page walk, `R` the end of a round (177,984 GPU cycles), `K` a re-key plus FlushPID of the victim.
2. **Packing.** `tools/pack_p8.py` turns each run into 40-bit event words and a dictionary of the 133 distinct 64 KB pages.
3. **Replay.** The board plays the events in GPU time: each event waits its recorded gap after the previous one finishes, at 1 FPGA cycle = 20 GPU cycles. The events go through the same hardware as Phases 4 to 7: keyed GF(2) index, 256 × 8 region TLB, real 4-level page walk in SDRAM, a per-round fill counter for every set, and the Phase 7 live detector.
4. **Check.** Any difference from the recording (a hit that misses, a different set, a different flush count, a different fill matrix) increments the mismatch counter and lights LEDR9.

**Two modes** (SW4):

| Mode | Stream | What it shows |
|---|---|---|
| Exact (SW4 = 1) | The recording of MGPUSim's run with that k | The board equals MGPUSim event for event |
| What-if (SW4 = 0) | The static (k off) recording; the board re-keys every k rounds itself | With k off it equals MGPUSim exactly. With k on it is only a **lower bound**: after a flush, MGPUSim has many requests to one page in flight, each starting its own walk, and a single replayed stream cannot recreate that timing. At k = 16, what-if gives 2,634 walks against the real 10,426 |

## Four builds

The 8 exact streams do not fit in one FPGA, so there are four builds with the same RTL and different ROM contents:

| Build | Folder | Streams | Events | ALMs | M10K | Setup slack |
|---|---|---|---|---|---|---|
| A | this folder | what-if, and exact static, k8, k16, k32, k64 | 47,461 | 3,126 | 346 / 397 | +1.34 ns |
| B | [`build_b/`](build_b/) | exact k4 | 28,166 | 3,014 | 246 / 397 | +1.53 ns |
| C | [`build_c/`](build_c/) | exact k1 | 50,165 | 3,076 | 350 / 397 | +1.56 ns |
| D | [`build_d/`](build_d/) | exact k2 | 36,301 | 3,060 | 286 / 397 | +1.56 ns |

All four have 0 critical warnings and the Phase 7 pin assignment. Builds B, C and D keep only fill, round and re-key events: akita never evicts a valid entry in these runs, so the order of hits never decides anything, and the model gives identical walks, flushes, sets and matrices with and without them. Each build folder holds its own Quartus project, ROMs, golden data, scripts and logs, and uses the RTL in `rtl/`.

## Controls

The switches are latched at KEY0. SW9..SW4 form the setting number `cfg`.

| Switch | Meaning |
|---|---|
| SW4 | Mode: 0 what-if, 1 exact |
| SW7:5 | k: 000 off · 001 k1 · 010 k2 · 011 k4 · 100 k8 · 101 k16 · 110 k32 · 111 k64 |
| SW8 | 0 benign GEMM only · 1 attacker footprint from round 31 (as in Phase 7) |
| SW9 | Unused, keep at 0 |
| SW3:0 | Counter on HEX: 0 mismatches, 1 rounds, 2 page walks (victim fills), 3 hits, 4 re-keys, 5 flushed entries, 6 alarms, 7 false alarms, 8 first alarm round, 9 detection cycles, A run cycles, B walk errors, C slowest detector round, D cycles spent in walks, E events, F signature |

**KEY0** runs the replay, **KEY1** clears. **LEDs:** R0 PASS, R1 running, R2 done, R3 alarm, R4 re-key + flush, R5 detecting, R6 attack, R7 heartbeat, R8 what-if with re-key, R9 FAIL. LEDR9 also lights, with 0 rounds, when the selected k is not in this build.

## Files

| Path | What it is |
|---|---|
| `rtl/top_p8.v` | Event replay, round control, fill matrix, golden checks, counters, display, JTAG instance `P8` |
| `rtl/live_det.v` | The Phase 7 detector; only its twiddle file name changed (`rom/tw8.hex`) |
| `rtl/pt_walker.v` | The Phase 7 walker with one new parameter, `L0IDX`, the top-level page-table index of the mapped space (0 for the GEMM) |
| `rtl/keyed_index.v`, `rtl/tlb_region.v`, `rtl/sdram_ctrl.v` | Byte-identical copies from Phase 7 |
| `tb/tb_p8.v`, `tb/sdram_model.v`, `run_sim.sh` | Testbench through KEY0, the switches and HEX; it also writes each run's fill matrix to `sim_matrix_<cfg>.csv` |
| `vectors/epoch_keys.csv` | The 128 epoch keys of the MGPUSim runs, exported by `tools/export_keys_p8_test.go` |
| `rom/` | Build A's event ROM and golden data. See [rom/README.md](rom/README.md) |
| `golden/` | The model's fill matrix and round records for every build A setting. See [golden/README.md](golden/README.md) |
| `tools/akita_eventhook.patch`, `tools/mgpusim_liverekey_events.patch` | The read-only recorder added to akita and MGPUSim |
| `tools/pack_p8.py`, `tools/streams.py`, `tools/p8model.py` | Pack the recordings into ROMs; build the what-if and exact streams |
| `tools/p8loop.py`, `tools/tlbmodel.py`, `tools/hwmodel.py` | The bit-exact model of the replay (TLB model and detector model as in Phase 7) |
| `tools/check_sim_p8.py`, `tools/check_board_p8.py` | Compare simulation output or the board readout with the model, including every fill matrix |
| `tools/compare_arch_fpga.py` | Puts ARCH's and the FPGA's walks, re-keys, flushes, rounds and sets side by side (needs MGPUSim's run folder) |
| `tools/cl_experiment.py` | Analysis: a model with walks in flight, used to study why what-if is a lower bound |
| `p8_gemm_replay.qpf/.qsf/.sdc`, `compile_p8.bat` | Quartus project of build A, compile-only script |
| `compile_all_p8.bat`, `compile_bd_p8.bat` | Compile all four builds, or only B and D. They do not program the board |
| `run_tests_p8.bat`, `board_tests_p8.tcl` | Run every setting of the build over JTAG and read back the totals, round records and whole fill matrix. They do not program the board |
| `logs/` | Build A's simulation, compile and board logs. See [logs/README.md](logs/README.md) |

## Run

**Simulate** (Icarus Verilog 12, build A, from this folder):

```sh
sh run_sim.sh +cfgs=1,11                      # exact static and exact k16, about 1 min
python3 tools/check_sim_p8.py logs/sim_a.log  # ends with "ALL MATCH"
```

Each setting prints a `RESULT` line and writes `sim_matrix_<cfg>.csv`, which must equal `golden/matrix_<cfg>.csv`.

**On the board:** compile a build, upload its `output_files/p8_gemm_replay.sof`, set the switches and press KEY0. For exact k16 (SW4 = 1, SW7:5 = 101): mismatches `000000`, rounds `00004B` (75), walks `0028BA` (10,426), re-keys `000004`, flushed `000028` (40), LEDR0 on.

**Scripted:** with a build on the board, run its `run_tests_p8.bat`, then from that build's folder:

```sh
python3 tools/check_board_p8.py logs/board_results_p8.txt    # "ALL MATCH" and "MATRICES ALL MATCH"
```

Give MGPUSim's run folder as a second argument to also compare each board matrix with MGPUSim's own `k*_matrix.csv`.

## Results (board, exact mode, benign)

| k | Build | Rounds | Page walks | Re-keys | Flushed | FPGA run time | vs static | MGPUSim time change |
|---|---|---|---|---|---|---|---|---|
| off | A | 75 | 2,104 | 0 | 0 | 16.6 ms | — | — |
| 64 | A | 75 | 4,185 | 1 | 10 | 19.1 ms | +15.2 % | +0.05 % |
| 32 | A | 75 | 6,266 | 2 | 20 | 21.7 ms | +30.5 % | +0.80 % |
| 16 | A | 75 | 10,426 | 4 | 40 | 26.7 ms | +61.1 % | +1.06 % |
| 8 | A | 76 | 18,738 | 9 | 89 | 37.0 ms | +123 % | +1.41 % |
| 4 | B | 76 | 28,072 | 18 | 152 | 48.4 ms | +192 % | +2.30 % |
| 2 | D | 76 | 36,188 | 37 | 250 | 58.5 ms | +252 % | +2.28 % |
| 1 | C | 79 | 50,009 | 77 | 427 | 76.2 ms | +359 % | +6.18 % |

- **0 mismatches** in every run, and the board's fill matrix equals the model's for all 8 exact streams and all 8 what-if settings.
- **Attack from round 31:** alarm in round 31 for every k, with 0 false alarms.
- **Why the FPGA slowdown is much larger than MGPUSim's:** on the board every walk stops the replay for about 50 cycles (1 µs of real SDRAM). A GPU hides most walk latency behind thousands of other threads, and MGPUSim's walk costs about 100 ns. Who pays (walks, flushes, which sets) is identical on both vehicles; what it costs in time depends on the platform.

## Limits

- The FPGA run time is not GPU time: the replay stalls on every walk, so the slowdowns above are upper bounds for the board's memory, not predictions for a GPU.
- What-if mode with k on is a lower bound on walks (see above); the exact streams are the reference.
- The comparison with MGPUSim's own `k*_matrix.csv` needs MGPUSim's run folder, which is not part of this repository. The recorded runs match the published MGPUSim results: the static, k1, k2 and k4 matrices are byte-identical, and k8 to k64 differ by a few fills that MGPUSim itself places on the other side of a round boundary from run to run (table in [PHASE8_SUMMARY.md](PHASE8_SUMMARY.md#2-the-mgpusim-export-same-code-as-github-v2-plus-the-recorder)).
