# Phase 11 — The full design on one chip: periodic re-keying, live detection, decoy on alarm

## Why re-keying is not triggered by the alarm
A first version of Phase 11 let the detector's alarm trigger re-keying. That is unsafe: if re-keying is
triggered by something a tenant can cause, an attacker can trip it on purpose ("re-keying storms") and slow
its neighbour down. The design requirement is that *re-keying is driven by a fixed round count, not by any
tenant-controllable event* (re-key every k rounds; the operating point is k = 16). This version follows that
rule; the alarm-driven re-key policy was dropped.

## What runs on the chip
Built on Phase 9 (MGPUSim's GEMM victim replayed event by event on the keyed 256 × 8 TLB with real page walks
in SDRAM; MGPUSim's liverekeyprobe Prime+Probe attacker as a second tenant):
- **PREVENT, always on:** the victim's key changes every k rounds by a fixed count (k = static, 64, 32, 16, 8, 1),
  and its old entries are flushed. The alarm has no effect on re-keying.
- **DETECT, always on:** two channels from real on-chip counters, one per tenant (`rtl/live_det2.v`):
  ch 0 = the victim's per-set fills (steered), ch 1 = the other tenant's per-set TLB accesses (its prime and
  probe operations). Same rule as the PoC: 0.15A + 0.20B + 0.35C + 0.30H ≥ 0.3906, A = 0, B = 0.530,
  Layer C 60-round warm-up. alarm = ch 0 or ch 1.
- **DECEIVE, on alarm:** the alarm arms the decoy (Phase 10: hypervisor entries, pid 3, the PoC
  decoy site's 45 sets, at most 8 per set), installed before the attacker's probe every round from the next
  round on.
- **cfg word** (6 bits, set over JTAG by the tests; SW9..SW4 on the board): [0] scenario (0 benign, 1 attack),
  [3:1] k code (0 static, 1 k1, 4 k8, 5 k16, 6 k32, 7 k64), [5:4] decoy on alarm (0 off, 1 ×0.5, 2 ×1, 3 ×2).
- **Streams:** every k uses MGPUSim's exact recording for that k (they re-key at the recorded K events).
  Attack static / 64 / 32 / 1 use the Phase 9a stream with the board's own timer (proved equal to MGPUSim in
  Phase 9a: the attacker evicts the victim every round, so the victim behaves the same at these k).

## Builds (one FPGA holds about 61 k events, so six periods × two scenarios need five builds)
| build | folder | streams (k) | events (NEV) | ALMs | RAM blocks | worst setup slack | hold | compile |
|---|---|---|---|---|---|---|---|---|
| p11a | p11a_rekey_static_k64_k32_k1 | attack static, 64, 32, 1 (9a stream) + benign static, 64 | 57,886 (58,368) | 4,075 (13 %) | 374 / 397 | +1.274 ns | +0.121 ns | 9 min 23 s |
| p11b | p11b_rekey_k16 | attack + benign k16 (operating point) | 59,948 (60,416) | 4,015 (13 %) | 390 / 397 | +1.372 ns | +0.118 ns | 10 min 19 s |
| p11c | p11c_rekey_k8 | attack k8 + benign k32 | 57,260 (57,344) | 4,008 (12 %) | 370 / 397 | +1.074 ns | +0.118 ns | 8 min 14 s |
| p11d | p11d_rekey_k1_benign | benign k1 | 50,165 (50,176) | 4,106 (13 %) | 334 / 397 | +0.675 ns | +0.117 ns | 8 min 03 s |
| p11e | p11e_rekey_k8_benign | benign k8 | 18,823 (19,456) | 3,969 (12 %) | 190 / 397 | +0.453 ns | +0.117 ns | 4 min 48 s |

All five: 0 critical warnings, 23 DSP, 106 pins with the same location assignments as Phases 8-11, 50 MHz met.

## Results (all 36 runs = the bit-exact model — every counter, the signature of both detector channels and all
## 24 attack probe matrices — in Icarus simulation of the exact Verilog AND on the DE1-SoC board)

### Benign (MGPUSim's GEMM alone, no attacker): no alarm, so the decoy never fires
| k | re-keys | flushed | victim walks | run cycles | vs static | alarms (decoy off / ×1) |
|---|---|---|---|---|---|---|
| static | 0 | 0 | 2,104 | 829,607 | — | 0 / 0 |
| k64 | 1 | 10 | 4,185 | 956,280 | +15.3 % | 0 / 0 |
| k32 | 2 | 20 | 6,266 | 1,082,441 | +30.5 % | 0 / 0 |
| k16 | 4 | 40 | 10,426 | 1,336,681 | +61.1 % | 0 / 0 |
| k8 | 9 | 89 | 18,738 | 1,851,582 | +123.2 % | 0 / 0 |
| k1 | 77 | 427 | 50,009 | 3,810,445 | +359.3 % | 0 / 0 |

With the decoy set to ×1 every counter is the same and 0 decoy entries are installed (no alarm, no decoy).
Walks, re-keys and flushes equal MGPUSim's runs (Phase 8 board).

The re-keying cost is paid in every run, attack or not, by design; it grows as k shrinks
(the static GEMM's page walks go from 2,104 to 50,009). At the operating point k16 the run takes
+61 % on this GEMM.

### Attack (the liverekeyprobe attacker on the board)
| k | re-keys | flushed | alarms ch0 / ch1 | first | recoverable share (no decoy) | decoy share ×0.5 / ×1 / ×2 | victim entries lost ×0.5 / ×1 / ×2 | run cycles (no decoy) |
|---|---|---|---|---|---|---|---|---|
| static | 0 | 0 | 0 / 79 | 1 | 1 | 93.2 / 96.2 / 98.1 % | 0 / 0 / 24 | 3,783,468 |
| k64 | 1 | 9 | 0 / 79 | 1 | 0.8244 | 93.2 / 96.2 / 98.1 % | 0 / 0 / 38 | 3,784,060 |
| k32 | 2 | 13 | 0 / 79 | 1 | 0.3958 | 93.2 / 96.2 / 98.1 % | 0 / 0 / 56 | 3,784,608 |
| **k16** | 4 | 29 | 0 / 80 | 1 | **0.2365** | 93.3 / **96.2** / 98.1 % | 0 / 0 / 35 | 3,741,503 |
| k8 | 9 | 58 | 0 / 81 | 1 | 0.1529 | 93.2 / 96.2 / 98.0 % | 0 / 0 / 32 | 3,845,530 |
| k1 | 77 | 427 | 0 / 79 | 1 | 0.0562 | 93.2 / 96.2 / 98.1 % | 0 / 0 / 42 | 3,823,553 |

Probe gaps without the decoy: 427 (static, 64, 32, 1), 428 (k16), 441 (k8); with the decoy at k16: 6,353 / 11,330 /
22,197 (decoy entries 5,925 / 10,902 / 21,804; decoy work 33,812 / 53,720 / 97,328 cycles per run = 8 / 13 / 24 µs
per round).

- **Detection does not depend on k:** the victim's own channel never alarms (0 in all 36 runs), the attacker's
  channel alarms in every round from round 1, and no benign run alarms.
- **Prevention follows k:** the attacker's recoverable share of the victim's real signal (MGPUSim analyze.py
  method; the no-decoy probe matrices are identical to Phase 9's board matrices and to MGPUSim) falls from
  1 (static) to 0.824 / 0.396 / **0.237 (k16)** / 0.153 / 0.056.
- **Deception on top, at every k:** 93 / 96 / 98 % of the gaps the attacker counts are decoy-made
  (strength ×0.5 / ×1 / ×2); the victim loses no entries at ×0.5 and ×1, and 24-56 at ×2.
- **At the operating point (k16, decoy ×1):** the attacker keeps 23.7 % of the real signal, and that is buried
  under 96.2 % fake gaps; detection in round 1; benign cost +61 % run time (re-keying), decoy 0.
- Decoy share = (probe gaps − probe gaps without decoy) / probe gaps. With the decoy, the recoverable share is
  not a protection measure (2 decoy sets lie in the victim's home sets), so it is reported without the decoy.
- Under attack the run time hardly changes with k (3.74-3.85 M cycles): the attacker already evicts the
  victim every round, so the victim misses anyway.

## Files (per build folder)
- `rtl/top_p11.v` (control, attacker unit, decoy unit, per-tenant counters, two-channel detector, re-key timer),
  `rtl/live_det2.v`, `rtl/tlb_region.v`, `rtl/keyed_index.v`, `rtl/pt_walker.v`, `rtl/sdram_ctrl.v`.
- `rom/` (streams, keys, eviction sets, decoy tables, gold), `rom/cfgs.txt` (this build's runs),
  `rom/expected11.json`, `golden/` (probe matrices and round records from the model).
- `board_tests_p11.tcl` + `run_tests_p11.bat` (runs the cfgs of rom/cfgs.txt over JTAG), `check_board_p11.bat`.
- `tb/tb_p11.v`, `tb/sdram_model.v`, `run_sim.sh`: testbench through KEY0, the switches and HEX; it writes
  `sim_probe_<cfg>.csv`. `tools/check_sim_p11.py` compares the simulation, `tools/check_board_p11.py` the board
  readout, with `rom/expected11.json` and `golden/`.

## On the board: ALL MATCH, 36 / 36
Each build was programmed with the Quartus Programmer GUI (JTAG ID 0x02D120DD, 5CSEMA5F31), then
`run_tests_p11.bat` and `check_board_p11.bat`. Every counter, the 32-bit signature and every attack probe matrix
equal the model.

| build | .sof checksum | runs | test time | check |
|---|---|---|---|---|
| p11b (k16) | 07AB534B | 6 | about 2 min | **ALL MATCH** |
| p11a (static, 64, 32, 1) | 0766AADB | 20 | about 9 min | **ALL MATCH** |
| p11c (k8 attack, k32 benign) | 0750F238 | 6 | about 2 min | **ALL MATCH** |
| p11d (k1 benign) | 06B95437 | 2 | under 1 min | **ALL MATCH** |
| p11e (k8 benign) | 046AE4D6 | 2 | under 1 min | **ALL MATCH** |

Board run cycles differ from simulation by a few hundred cycles at most (< 0.03 %), as in earlier phases, most
likely from SDRAM refresh timing; the check compares the logical results, which are exact. Example at k16:
benign 1,336,883 cycles on the board (simulation 1,336,681), attack 3,741,773 (3,741,503).
Logs: `logs/board_results_p11.txt`, `logs/check_board_p11.txt`, `logs/board_probe_<cfg>.csv` in each folder.

## Limits
- The attacker is present from round 1 (as in MGPUSim's run), so detection in round 1 is by construction.
- With the decoy armed the victim's replay is self-consistent but no longer MGPUSim's exact run; recorded hits
  that miss are counted as decoy-caused walks (1 in the k8 runs with the decoy).
- A and B of the detector stay host constants (A = 0, B = 0.530), as in Phases 7-10.
