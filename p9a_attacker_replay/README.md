# Phase 9: the attacker's view on the FPGA

**Proves:** the board sees what the attacker sees in the architectural model (ARCH). Phase 8 replayed MGPUSim's GEMM victim. Phase 9 adds the second tenant of MGPUSim's live re-key probe run, the Prime+Probe attacker, with real TLB accesses on the chip. At every re-key rate the board's **probe contention matrix** (per round and per set, how many attacker entries the victim evicted) and the victim's fill matrix are identical to MGPUSim's. From the board's own matrices, the share of the attacker's signal that it can still tie to the victim falls from 100 % with no re-keying to 82 % at k = 64 and 5.6 % at k = 1, the same values as MGPUSim's.
**Status:** simulation PASS · 3 builds compiled, timing met · all 12 board settings match the model, with every probe and fill matrix identical to MGPUSim's (`ALL MATCH`). Full write-up: [PHASE9_SUMMARY.md](PHASE9_SUMMARY.md) and, for this build, [PHASE9A_SUMMARY.md](PHASE9A_SUMMARY.md).

Phase 9 has three builds with the same RTL. This folder is build 9a and holds the description of the whole phase:

| Build | Folder | k values | Victim stream |
|---|---|---|---|
| 9a | this folder | off, 64, 32, 1 | Phase 8's k1 recording; the board re-keys on its own timer |
| 9b | [`../p9b_attacker_k16/`](../p9b_attacker_k16/) | 16 | MGPUSim's own live re-key probe run at k = 16; re-keys where MGPUSim did |
| 9c | [`../p9c_attacker_k8/`](../p9c_attacker_k8/) | 8 | The same for k = 8 |

## One round on the board

```mermaid
flowchart LR
    PR["prime<br/>attacker installs its<br/>8 regions in every set"] --> V["victim events<br/>(MGPUSim recording)<br/>fills evict attacker entries"]
    V --> PB["probe (read-only)<br/>per set: attacker<br/>regions gone"]
    PB --> PM["probe matrix row<br/>256 sets × 4 bits"]
    V --> FM["victim fill<br/>matrix row"]
    PB --> RK{"re-key<br/>this round?"}
    RK -- "yes" --> FL["new victim key<br/>+ FlushPID"] --> PR
    RK -- "no" --> PR
```

- **Attacker.** It owns 8 regions in each of the 256 sets (2,048 regions): its eviction sets, built under the published key (key 0), as akita's `BuildAllEvictionSets` does. Before the first event and after every round it **primes**: every region that is no longer resident is installed again (evict the least recent way, make it most recent).
- **Victim.** The recorded GEMM events run as in Phase 8. A victim fill into a set full of attacker entries evicts one of them (a cross-tenant eviction).
- **Probe.** At the end of every round the attacker checks, read-only, which of its regions are gone. The count for each set is one row of the probe contention matrix, the attacker's whole view of the victim.
- **Re-key.** The victim moves to a new key and its entries are flushed. The attacker's eviction sets stay on key 0, so after a re-key the victim's activity lands in sets the attacker no longer links to it.

**Why one stream serves four values of k (build 9a):** the attacker evicts the victim's entries every round, so the victim's TLB behaviour does not depend on when it is re-keyed at these rates. The model shows it: Phase 8's k1 recording, replayed with the attacker and the board's own re-key timer, gives MGPUSim's matrices for off, 64, 32 and 1 (`tools/check_shortcut9.py`). For k = 16 and k = 8 this is not exact, so 9b and 9c replay MGPUSim's own runs at those rates.

**Two detector views** (SW8): 0 scores the victim's fills, as in Phases 7 and 8; 1 scores the attacker tenant's accesses.

## Results (board)

| k | Build | Rounds | Victim walks | Probe contention | Cross-tenant evictions | Re-keys | Flushed | Recoverable share |
|---|---|---|---|---|---|---|---|---|
| off | 9a | 79 | 50,009 | 427 | 427 | 0 | 0 | 1 (reference) |
| 64 | 9a | 79 | 50,009 | 427 | 427 | 1 | 9 | 0.8244 |
| 32 | 9a | 79 | 50,009 | 427 | 427 | 2 | 13 | 0.3958 |
| 16 | 9b | 80 | 49,357 | 428 | 426 | 4 | 29 | 0.2365 |
| 8 | 9c | 81 | 50,820 | 441 | 432 | 9 | 58 | 0.1529 |
| 1 | 9a | 79 | 50,009 | 427 | 427 | 77 | 427 | 0.0562 |

- **Matrices:** for every k, the board's probe matrix and fill matrix equal the model's and are identical to MGPUSim's own (`mgpusim_ref/`).
- **Recoverable share** (MGPUSim's method, computed from the board's probe matrices by `tools/recoverable_p9.py`): F0 is the set of sets where the attacker sees contention with no re-keying (10 sets, 5.5455 evictions per active round). For each k, the contention that falls inside F0 per active round, divided by the no-re-key value, is the part of the signal the attacker can still tie to the victim. Every value equals MGPUSim's published one.
- **What it means:** the attacker sees about the same total contention at every k (427 to 441 evictions), so re-keying does not hide that a victim is running; it hides *where*, which is what Prime+Probe needs.
- **Detector:** watching the victim's fills, 0 alarms at every k. Watching the attacker tenant, an alarm in every round from round 1, with 0 false alarms.

## Controls

The switches are latched at KEY0. SW9..SW4 form the setting number `cfg`.

| Switch | Meaning |
|---|---|
| SW7:5 | k: 000 off · 001 k1 · 010 k2 · 011 k4 · 100 k8 · 101 k16 · 110 k32 · 111 k64. A k that is not in this build ends at once with 0 rounds and LEDR9 on |
| SW8 | Detector view: 0 the victim's fills, 1 the attacker tenant's accesses |
| SW4, SW9 | Unused, keep at 0 |
| SW3:0 | Counter on HEX: 0 mismatches, 1 rounds, 2 victim walks, 3 probe contention total, 4 re-keys, 5 flushed entries, 6 alarms, 7 false alarms, 8 first alarm round, 9 detection cycles, A run cycles (without the attacker's own accesses), B walk errors, C slowest detector round, D cross-tenant evictions, E hits, F signature |

**KEY0** runs, **KEY1** clears. **LEDs:** R0 PASS, R1 running, R2 done, R3 alarm, R4 re-key + flush, R5 detecting, R6 attacker busy, R7 heartbeat, R8 board re-key timer, R9 FAIL.

**Built-in checks:** every recorded hit must hit; for 9b and 9c every set and flush count must also equal akita's; at the end the walks, flushes, rounds, detector signature, probe total and cross-tenant count must equal the model's.

## Files

| Path | What it is |
|---|---|
| `rtl/top_p9.v` | Phase 8's replay plus the attacker unit: eviction-set ROM, prime and probe state machine sharing the TLB port, probe RAM (128 rounds × 256 sets × 4 bits), new counters, JTAG instance `P9` |
| `rtl/tlb_region.v` | Phase 8's TLB with two attacker operations, as akita's `tlb_probe.go`: probe (read-only, no LRU change) and prime (install if missing, make most recent) |
| `rtl/keyed_index.v`, `rtl/live_det.v`, `rtl/pt_walker.v`, `rtl/sdram_ctrl.v` | Byte-identical copies from Phase 8 |
| `tb/tb_p9.v`, `tb/sdram_model.v`, `run_sim.sh` | Testbench through KEY0, the switches and HEX; it writes `sim_matrix_<cfg>.csv` (victim fills) and `sim_probe_<cfg>.csv` (probe matrix) |
| `rom/` | Event ROM, eviction sets and golden data. See [rom/README.md](rom/README.md) |
| `golden/` | The model's matrices and round records for every setting. See [golden/README.md](golden/README.md) |
| `mgpusim_ref/` | MGPUSim's own probe matrix, victim fill matrix and summary for each k of this build. See [mgpusim_ref/README.md](mgpusim_ref/README.md) |
| `tools/pack_p9.py`, `tools/streams9.py`, `tools/p9model.py`, `tools/p9loop.py` | Pack the recordings with the attacker's eviction sets; bit-exact model of the replay with the attacker |
| `tools/p8model.py`, `tools/p8loop.py`, `tools/pack_p8.py`, `tools/streams.py`, `tools/tlbmodel.py`, `tools/hwmodel.py` | Phase 8 tools that the Phase 9 model builds on |
| `tools/check_sim_p9.py`, `tools/check_board_p9.py` | Compare the simulation or the board readout with the model and with `mgpusim_ref/` |
| `tools/recoverable_p9.py` | Recoverable share from probe matrices, as MGPUSim's analysis does |
| `tools/check_shortcut9.py` | Shows that one stream with the board's own timer gives MGPUSim's matrices for off, 64, 32 and 1 (needs MGPUSim's recording and runs) |
| `p9_attacker_replay.qpf/.qsf/.sdc`, `compile_p9.bat` | Quartus project, compile-only script |
| `run_tests_p9.bat`, `board_tests_p9.tcl`, `check_board_p9.bat` | Run every setting over JTAG and read back all counters, round records and both matrices, then check them. They do not program the board |
| `logs/` | Simulation, compile and board logs. See [logs/README.md](logs/README.md) |

## Run

**Simulate** (Icarus Verilog 12, from this folder, about 2 minutes per setting):

```sh
sh run_sim.sh +cfgs=0,16                # no re-key, victim view and attacker view
python3 tools/check_sim_p9.py . sim.log # "ALL OK"
```

**On the board:** compile, upload `output_files/p9_attacker_replay.sof`, set the switches and press KEY0. With all switches down (no re-key, victim view): mismatches `000000`, rounds `00004F` (79), victim walks `00C359` (50,009), probe contention `0001AB` (427), LEDR0 on.

**Scripted:** with the design on the board, run `run_tests_p9.bat`, then `check_board_p9.bat` (or `python3 tools/check_board_p9.py logs/board_results_p9.txt mgpusim_ref`), which ends with `ALL MATCH`. The recoverable shares:

```sh
python3 tools/recoverable_p9.py logs/board_probe_0.csv logs/board_rounds_0.json mgpusim_ref/static_r01_summary.json \
    k1=logs/board_probe_2.csv,logs/board_rounds_2.json,mgpusim_ref/k1_r01_summary.json \
    k32=logs/board_probe_12.csv,logs/board_rounds_12.json,mgpusim_ref/k32_r01_summary.json \
    k64=logs/board_probe_14.csv,logs/board_rounds_14.json,mgpusim_ref/k64_r01_summary.json
```

## Builds

| Build | Events | ALMs | M10K | Setup slack |
|---|---|---|---|---|
| 9a | 51,446 | 3,375 (11 %) | 388 / 397 | +2.06 ns |
| 9b (k16) | 49,443 | 3,336 (10 %) | 372 / 397 | +1.57 ns |
| 9c (k8) | 50,917 | 3,327 (10 %) | 376 / 397 | +0.38 ns |

All three have 0 critical warnings, 23 DSP blocks and the Phase 8 pin assignment.

## Limits

- The attacker is the translation-level attacker of MGPUSim: it reads residency, not timing.
- Its eviction sets are fixed under key 0, as in MGPUSim; an attacker that rebuilds its sets after each re-key is not modelled.
- k = 4 and k = 2 need new MGPUSim recordings and are not part of this phase.
- The MGPUSim recordings (`.ev` files) are not included, so `tools/pack_p9.py` and `tools/check_shortcut9.py` need a new MGPUSim run. `pack_p9.py` also reads the epoch keys from `../vectors/epoch_keys.csv`; use the copy in [`../p8_gemm_replay/vectors/`](../p8_gemm_replay/vectors/).
