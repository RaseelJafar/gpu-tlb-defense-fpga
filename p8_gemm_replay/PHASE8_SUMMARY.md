# Phase 8 — MGPUSim's real GEMM, replayed on the FPGA (ARCH = FPGA)

**Status:** built, simulated and compiled (4 builds, all fit, all meet timing), then run on the board: all 32 settings of the four builds match the model, and every board fill matrix equals the model's (section 7).

## 1. What this phase does

Phase 8 closes the gap between the architectural model (ARCH: MGPUSim, 1024³ GEMM × 8, live re-key v2) and the board.

1. **Recording in MGPUSim.** A small read-only recorder was added to MGPUSim's last-level TLB (`tools/akita_eventhook.patch`, `tools/mgpusim_liverekey_events.patch`). It writes every event that changes the TLB, with its GPU cycle:
   - `H`: a lookup that hits (that way becomes most recent);
   - `F`: a fill after a page walk;
   - `R`: end of a round (177,984 GPU cycles);
   - `K`: a re-key plus FlushPID of the victim.

   It also writes `L` (a miss that starts a walk) and `M` (a lookup merged into an outstanding walk) for analysis.
2. **Packing.** `tools/pack_p8.py` turns each run into a stream of 40-bit FPGA event words and adds a page dictionary (133 distinct 64 KB pages).
3. **Replay on the board.** The board replays the stream in GPU time: 1 FPGA cycle = 20 GPU cycles (50 MHz), and each event waits its gap after the previous one finishes. The events go through the same hardware as Phases 4–7:
   - keyed GF(2) index → 256 × 8 region TLB → real 4-level page walk in SDRAM;
   - per-round, per-set fill counter: this is exactly MGPUSim's `k*_matrix.csv`;
   - the Phase 7 live detector, which scores every round.
4. **Exact replay.** When the board replays the stream of MGPUSim's run with that k, it must give MGPUSim's numbers:
   - every hit must hit;
   - every set the FPGA computes must equal akita's set;
   - every flush must remove exactly akita's number of entries;
   - the fill matrix must be identical, cell by cell.

   Any difference increments the mismatch counter (HEX, SW3:0 = 0) and turns LEDR9 on.
5. **What-if mode (SW4 = 0).** The board takes the static stream and does the re-keying itself, every k rounds.
   - With k off it equals MGPUSim static exactly.
   - With k on it is only a **lower bound**. In MGPUSim, after a flush, many requests to the same page are in flight at once, and each one starts its own walk (the MSHR works per exact virtual address). One replayed stream cannot recreate that timing: at k16, what-if gives 2,634 walks against the real 10,426.

   This is why all 8 values of k were exported and replayed exactly.

## 2. The MGPUSim export (same code as GitHub v2 plus the recorder)

| run | rounds | re-keys | walks = fills | flushed | sim time | vs GitHub v2 |
|---|---|---|---|---|---|---|
| static | 75 | 0 | 2,104 | 0 | 13.371 ms | matrix **identical** |
| k64 | 75 | 1 | 4,185 | 10 | 13.377 ms | same totals; 11 of 19,200 cells moved to the next round |
| k32 | 75 | 2 | 6,266 | 20 | 13.478 ms | same totals; 10 cells moved |
| k16 | 75 | 4 | 10,426 | 40 | 13.513 ms | same totals; 4 cells moved |
| k8 | 76 | 9 | 18,738 | 89 | 13.559 ms | GitHub: 75 rounds, 18,493 walks (+1.3 %) |
| k4 | 76 | 18 | 28,072 | 152 | 13.678 ms | matrix **identical** |
| k2 | 76 | 37 | 36,188 | 250 | 13.676 ms | matrix **identical** |
| k1 | 79 | 77 | 50,009 | 427 | 14.197 ms | matrix **identical** |

The small differences at k8–k64 come from MGPUSim itself: two runs of the same configuration can place a few fills on the other side of a round boundary. The board is compared with the run it replays, and that comparison is exact.

## 3. Builds

The 8 exact streams do not fit in one FPGA (≈ 50–60 k events per build), so there are four builds. They use the same RTL and differ only in ROM content.

| build | folder | streams | events | ALMs | M10K | slack | critical warnings | pins |
|---|---|---|---|---|---|---|---|---|
| A | `p8_gemm_replay\` | what-if + exact static, k8, k16, k32, k64 | 47,461 | 3,126 | 346/397 | +1.34 ns | 0 | = Phase 7 |
| B | `p8_gemm_replay\build_b\` | exact k4 | 28,166 | 3,014 | 246/397 | +1.53 ns | 0 | = Phase 7 |
| C | `p8_gemm_replay\build_c\` | exact k1 | 50,165 | 3,076 | 350/397 | +1.56 ns | 0 | = Phase 7 |
| D | `p8_gemm_replay\build_d\` | exact k2 | 36,301 | 3,060 | 286/397 | +1.56 ns | 0 | = Phase 7 |

The first try put k2 and k4 together in build B (64 k events), but it needed 426 M10K blocks, so it was split into B and D.

Builds B, C and D keep only F, R and K events ("fills only"). akita never evicts a valid entry in any of these runs (`L2_evictValid = 0`), so the LRU order of hits never decides anything. The model confirms it: walks, flushes, sets and fill matrices are identical with and without the H events. Build A keeps every H that changes state.

- **Compile:** `compile_all_p8.bat` compiles all four builds; `compile_bd_p8.bat` compiles only B and D.
- **Board files:** each build has its own `output_files\p8_gemm_replay.sof`, its own `run_tests_p8.bat` and its own `golden\` folder.

## 4. Switches and display

- **KEY0** runs the replay; **KEY1** clears.
- **cfg = SW9..SW4:**
  - SW4 = mode (0 what-if, 1 exact);
  - SW7:5 = k (000 off, 001 k1, 010 k2, 011 k4, 100 k8, 101 k16, 110 k32, 111 k64);
  - SW8 = attacker footprint from round 31 (as in Phase 7);
  - SW9 = 0.
- **SW3:0 → HEX:**
  - 0 mismatches, 1 rounds, 2 walks (victim fills), 3 hits, 4 re-keys, 5 flushed entries;
  - 6 alarms, 7 false alarms, 8 first-alarm round, 9 detection cycles;
  - A run cycles, B walk errors, C max detector cycles per round, D cycles spent in walks, E events, F signature.
- **LEDs:**
  - LEDR0 PASS, 1 running, 2 done, 3 alarm, 4 re-key + flush, 5 detecting;
  - LEDR6 attack, 7 heartbeat, 8 what-if with re-key;
  - LEDR9 FAIL, also lit when the selected k is not in this build (then 0 rounds).
- **JTAG (ISSP "P8"):** `run_tests_p8.bat` runs every setting of the build and reads back the whole fill matrix and the round records. Check the results with `python tools/check_board_p8.py logs/board_results_p8.txt`; add MGPUSim's run folder (with its `k*_matrix.csv`) as a second argument to also compare with MGPUSim directly.

## 5. Expected board results (simulation = model = expected)

Benign runs, SW8 = 0. "FPGA run cycles" means 50 MHz cycles, including the real SDRAM walks.

| setting | build | rounds | walks (HEX 2) | re-keys | flushed | false alarms | FPGA run cycles | MGPUSim time change |
|---|---|---|---|---|---|---|---|---|
| exact static (SW4=1, k off) | A | 75 | 2,104 | 0 | 0 | 0 | 829,568 | 0 |
| exact k64 | A | 75 | 4,185 | 1 | 10 | 0 | 956,032 (+15.2 %) | +0.05 % |
| exact k32 | A | 75 | 6,266 | 2 | 20 | 0 | 1,082,600 (+30.5 %) | +0.80 % |
| exact k16 | A | 75 | 10,426 | 4 | 40 | 0 | 1,336,580 (+61.1 %) | +1.06 % |
| exact k8 | A | 76 | 18,738 | 9 | 89 | 0 | 1,851,558 (+123 %) | +1.41 % |
| exact k4 | B | 76 | 28,072 | 18 | 152 | 0 | 2,421,334 (+192 %) | +2.30 % |
| exact k2 | D | 76 | 36,188 | 37 | 250 | 0 | 2,922,970 (+252 %) | +2.28 % |
| exact k1 | C | 79 | 50,009 | 77 | 427 | 0 | 3,810,370 (+359 %) | +6.18 % |
| what-if, k off | A | 75 | 2,104 | 0 | 0 | 0 | 861,275 | — |
| what-if, k16 | A | 75 | 2,634 (lower bound) | 4 | 40 | 0 | 890,307 | — |

- **Mismatches:** 0 everywhere, and PASS (LEDR0) is on.
- **Fill matrices:** in exact mode, the board's fill matrix equals MGPUSim's `k*_matrix.csv` for all 8 k.
- **Attack from round 31 (SW8 = 1):** alarm in round 31 for every k, 0 false alarms. The number of alarms is 45 (75 rounds), 46 (76 rounds) or 49 (79 rounds, k1).
- **Detector cost:** at most 911 cycles (18 µs) per round on the board (HEX C), far below one round.

**Why the FPGA overhead is much larger than MGPUSim's:** on the board, every walk stops the replay for about 50 cycles (1 µs of real SDRAM). The GPU hides most walk latency behind thousands of other threads, and MGPUSim's walk costs about 100 ns. **Who pays (walks, flushes, which sets) is identical on both vehicles; what it costs in time is not.** That cost depends on the platform, which is the honest comparison point between ARCH and the FPGA.

## 6. Verification done

- **Export check:** MGPUSim export totals match GitHub v2; the static, k1, k2 and k4 matrices are byte-identical (section 2).
- **Model check:** the bit-exact Python model (`tools/p8loop.py`) equals MGPUSim's matrix for all 8 exact streams.
- **Icarus simulation (full streams):** the RTL equals the model on every checked setting (build A: 9 settings; k2/k4: 3; k1: 2), and every simulated fill matrix equals the model.
- **Quartus compile:** all four builds compile with 0 errors, 0 critical warnings, positive slack, and pins identical to Phase 7 (table in section 3).

- **Board:** all four builds were uploaded and run over JTAG (section 7).

## 7. Board results (read over JTAG by `board_tests_p8.tcl`)

Each build was programmed with the Quartus Programmer and `run_tests_p8.bat` ran every setting it holds: 32 runs in all (build A: 26, builds B, C and D: 2 each), 399,086 replayed events. `tools/check_board_p8.py` decoded every counter, every round record and the whole fill matrix of every run, and compared them with the model (`logs/board_check_p8.txt` in each build folder):

- **Totals:** `ALL MATCH` in all four builds. Every run has 0 mismatches, 0 walk errors and PASS.
- **Fill matrices:** `MATRICES ALL MATCH` in all four builds: the board's per-round, per-set fill counts equal the model's for all 8 exact streams and all 8 what-if settings.
- **Walks, re-keys and flushes** equal the table in section 5 for every k: for example exact k16 gives 10,426 walks, 4 re-keys and 40 flushed entries, and exact k1 gives 50,009 walks, 77 re-keys and 427 flushed entries.
- **Attack from round 31:** alarm in round 31 for every k, 0 false alarms; 45, 46 or 49 alarms depending on the number of rounds.
- **Run cycles** differ from the simulation by at most a few hundred cycles (SDRAM refresh starts at power-up); every count is exact.
