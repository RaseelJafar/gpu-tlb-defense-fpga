# Results

Every number on this page was counted by the FPGA and read from the board (HEX displays or JTAG), unless marked *(simulation)*. Each table links to the phase summary that holds the raw values and the logs.

## 1. Summary

| Phase | Board result | Source |
|---|---|---|
| 0 | Clock, keys, switches, LEDs and HEX work | [t0_smoke](../t0_smoke/) |
| 1 | 9,496 vectors × 16 keys, 0 errors *(simulation)* | [p1_keyed_index](../p1_keyed_index/) |
| 2 | 9,496 vectors, 0 errors, signature `4F6B`; fault 2,450 errors | [PHASE2_SUMMARY.md](../p2_board_test/PHASE2_SUMMARY.md) |
| 3 | 32,768 accesses, 0 mismatches, published and keyed | [PHASE3_SUMMARY.md](../p3_tlb_replay/PHASE3_SUMMARY.md) |
| 4 | 0 mismatches for k = off, 1, 2, 4, 8, 16 | [PHASE4_SUMMARY.md](../p4_rekey_flush/PHASE4_SUMMARY.md) |
| 4b | Walk 50 cycles (1.0 µs); +10.85 % run time at k = 16 | [PHASE4B_SUMMARY.md](../p4b_walk_timing/PHASE4B_SUMMARY.md) |
| 5 | 10,276 decisions, 0 score and 0 alarm differences | [PHASE5_SUMMARY.md](../p5_detector/PHASE5_SUMMARY.md) |
| 6 | Tests 2, 4b and 5 in one design: every value equals akita and the PoC | [PHASE6_SUMMARY.md](../p6_demo/PHASE6_SUMMARY.md) |
| 7 | Live loop, 64 settings × 96 rounds: 0 mismatches, 0 false alarms; k = 16 costs +26.9 % | [PHASE7_SUMMARY.md](../p7_live_loop/PHASE7_SUMMARY.md) |
| 8 | MGPUSim's GEMM replayed for 8 values of k: 32 settings, 399,086 events, 0 mismatches; every fill matrix equals MGPUSim's | [PHASE8_SUMMARY.md](../p8_gemm_replay/PHASE8_SUMMARY.md) |
| 9 | MGPUSim's Prime+Probe attacker on the chip, 6 values of k: probe and fill matrices identical to MGPUSim's; recoverable share 0.82 at k = 64 to 0.056 at k = 1, as in MGPUSim | [PHASE9_SUMMARY.md](../p9a_attacker_replay/PHASE9_SUMMARY.md) |
| 10 | The decoy with real TLB entries: 9 settings, 4,340 fingerprints, 0 mismatches; the PoC's attacker falls from 0.928 to 0.092 accuracy, as in the PoC | [PHASE10_SUMMARY.md](../p10_decoy/PHASE10_SUMMARY.md) |
| 11 | Detect, deceive and prevent on one chip, with MGPUSim's GEMM and attacker: 36 runs in 5 builds, 0 mismatches; attack detected in round 1 at every k, no false alarm; at k = 16 the attacker keeps 23.7 % of the real signal and 96.2 % of what it sees is fake | [PHASE11_SUMMARY.md](../p11a_rekey_static_k64_k32_k1/PHASE11_SUMMARY.md) |

## 2. Cost of the keyed index (Phase 2)

| Variant | LUTs | Registers | Fmax | Margin over 50 MHz |
|---|---|---|---|---|
| Fixed, published map (no defence) | 9 | 35 | 665 MHz* | 13× |
| Keyed linear (secret matrix) | 97 | 251 | 322 MHz | 6.4× |
| Keyed affine (matrix + offset, used) | 97 | 259 | 319 MHz | 6.4× |

\* limited by the clock network's minimum pulse width, not by logic. The keyed index costs +88 LUTs and a 216-bit key register, under 1 % of the FPGA.

## 3. TLB replay (Phase 3)

| Map | Mismatches | Hits | Misses | Sub-fills | Valid evictions | Cross-tenant evictions |
|---|---|---|---|---|---|---|
| Published | **0** | 19,583 | 13,185 | 9,489 | 1,651 | 108 |
| Keyed | **0** | 19,590 | 13,178 | 9,495 | 1,637 | 84 |
| Published + LRU fault | 21,178 | 5,201 | 27,567 | 12,363 | 14,948 | 3,423 |

Hit rate 59.76 % published vs 59.78 % keyed: the key alone does not slow down benign programs.

## 4. Re-key and flush (Phases 4 and 4b)

| k | Hits | Misses | Victim misses | Walks vs off | Re-keys | Flushed | Flush cycles | Cross-tenant | Run time (4b) | Slowdown (4b) |
|---|---|---|---|---|---|---|---|---|---|---|
| off | 19,583 | 13,185 | 3,409 | — | 0 | 0 | 0 | 108 | 17.92 ms | — |
| 16 | 17,674 | 15,094 | 5,305 | +14.5 % | 1 | 150 | 514 | 125 | 19.87 ms | **+10.85 %** |
| 8 | 14,554 | 18,214 | 8,446 | +38.1 % | 3 | 446 | 1,542 | 151 | 23.04 ms | +28.5 % |
| 4 | 12,215 | 20,553 | 10,784 | +55.9 % | 7 | 974 | 3,598 | 322 | 25.45 ms | +42.0 % |
| 2 | 11,543 | 21,225 | 11,435 | +61.0 % | 15 | 1,998 | 7,710 | 565 | 26.21 ms | +46.3 % |
| 1 | 11,573 | 21,195 | 11,435 | +60.8 % | 31 | 2,133 | 15,934 | 807 | 26.34 ms | +47.0 % |

"Walks vs off" counts all misses (both tenants). Counted on the victim alone, misses rise by +56 % at k = 16 and +235 % at k ≤ 2; the other tenant's misses stay at about 9,770 in every mode.

- **Page walk on real SDRAM:** 50 cycles = 1.0 µs on average and minimum, 56 cycles maximum (a refresh in the walk). Walks take 74 to 82 % of the run time on this trace.
- **The flush itself is cheap:** 514 cycles (10.3 µs) per rotation. The slowdown comes from the extra walks after each flush.
- **The flush is required:** re-key without flush gives 289 mismatches at k = 16 and more than doubles cross-tenant evictions (125 → 291).
- **Board vs simulation:** all counts identical; run cycles differ by at most 0.02 % because the SDRAM refresh timer starts at power-up.

## 5. Detector on chip (Phase 5)

| Counter | Board |
|---|---|
| Decisions (round prefixes) | 10,276 |
| Score ≠ golden / alarm ≠ PoC | **0 / 0** |
| Runs | 168 |
| Attack runs flagged | 32 / 32, at round 1 |
| Attack-fill runs flagged (sensitivity) | 20 / 32, at round 8 |
| Benign runs alarming at the end | 50 |
| Benign runs alarming at any prefix / with 60-round warm-up | 92 / 32 (all 32 with A = 1) |
| Decision time | 7.3 µs average, 17.9 µs max (a 4b round is ≈ 560 µs) |
| Whole job | 89 ms, signature `947396F4` |

All 7 fault combinations matched the model. With the honeypot off (SW8) no attack run alarms, which shows the honeypot is what catches this attack.

**Finding:** evaluated after every round instead of on the full trace, Layer C (rhythm) makes every non-idle benign trace alarm at round 8, because with 8 to 20 samples the slice frequency falls in DFT bins 0 to 1. A 60-round warm-up for Layer C removes all benign alarms with A = 0 and keeps the attack latency at 1 round. Choosing a policy for per-round use is discussed in [future-work.md](future-work.md). Phase 6 adds a switch that applies this warm-up to the alarms (§ 6).

## 6. One design for all tests (Phase 6)

Phases 2, 4b and a trimmed Phase 5 run from one bitstream. KEY1 chooses the test. Every result below was read over JTAG and compared with akita and the PoC model by `tools/parse_board_p6.py`: **ALL MATCH**, 0 differences.

| Test | Board result |
|---|---|
| 2: keyed index | 9,496 vectors, 0 errors, signature `4F6B`; SW9 fault 2,450 errors (caught) |
| 4b: TLB + re-key + flush + walks | For k = off, 16, 8, 4, 2, 1: hits, misses, victim misses, re-keys, flushed entries and cross-tenant evictions equal akita; 0 mismatches, 0 walk errors, walk 50 cycles. Run time +10.8 % at k = 16, +47.0 % at k = 1, as in Phase 4b |
| 4b faults | no flush → 289 mismatches; bad leaf → 9,776 walk errors |
| 5: detector (13 traces, 52 runs) | 3,164 decisions, 0 score and 0 alarm differences in all 16 switch settings; 52 / 52 run records equal the model |

**Two alarm rules on chip (test 5):**

| | PoC rule (SW4 down) | 60-round warm-up (SW4 up) |
|---|---|---|
| Attack runs flagged | 12 / 12, at round 1 | 12 / 12, at round 1 |
| Benign runs that alarm at some round | 24 / 32 | **10 / 32** |
| Benign runs alarming at the end | 12 / 32 | 8 / 32 |
| Fill-attack runs, first alarm | round 8 (8 runs) | round 60 (8 runs) |

The warm-up removes most per-round false alarms without slowing the main attack; the cost is a later alarm on the slow fill attack.

**Resources:** 4,448 ALMs (14 %), 374 of 397 M10K (94 %), 23 DSP; setup slack +0.20 ns at 50 MHz. To fit, the Phase 2 and Phase 4b ROM words were packed narrower (checked word by word) and the detector set was trimmed; see [p6_demo/README.md](../p6_demo/README.md#making-it-fit).

## 7. Prevention and live detection on one chip (Phase 7)

Each run is 96 rounds (the Phase 4 trace replayed 3 times). Every k rounds the victim is re-keyed and flushed; at the end of every round the detector scores the fills the TLB just counted. All 64 switch settings (8 values of k × 4 scenarios × 2 honeypot windows) were run on the board: every setting has 96 rounds, 0 round mismatches with the model and 0 walk errors.

**Cost of prevention** (benign run):

| k | Re-keys | Page walks | Run time | Cost vs off |
|---|---|---|---|---|
| off | 0 | 23,727 | 37.1 ms | — |
| 64 | 1 | 25,782 | 39.2 ms | +5.6 % |
| 32 | 2 | 27,823 | 41.3 ms | +11.2 % |
| 16 | 5 | 33,549 | 47.1 ms | **+26.9 %** |
| 8 | 11 | 43,062 | 56.8 ms | +53.0 % |
| 4 | 23 | 50,251 | 64.2 ms | +72.9 % |
| 2 | 47 | 52,271 | 66.4 ms | +79.0 % |
| 1 | 95 | 51,965 | 66.6 ms | +79.5 % |

The cost is higher than in Phase 4b (+10.85 % at k = 16) because the trace is replayed: without re-keying, the TLB keeps almost everything after the first pass, and each re-key throws that away. As before, there is no compute between accesses, so these are upper bounds.

**Live detection** (the same for every k; the rhythm layer uses the 60-round warm-up):

| Scenario | Honeypot = current round | Honeypot = mean over all rounds (PoC) |
|---|---|---|
| Benign | 0 alarms | 0 alarms |
| Attack from round 1 | round 1, 1.5 µs after the round | round 1 |
| Attack from round 41 | round 41, 11.4 µs | never detected |
| Attack from round 81 | round 81, 18.6 µs | never detected |

**Finding:** the PoC honeypot averages the dark-set fills over all rounds, so an attack that starts late moves the mean too slowly to cross the threshold. Scoring the honeypot on the current round catches it in its first round, with no false alarms. The detector takes about 620 cycles per round on average (3 % of a round) and at most 1,096 cycles (22 µs).

## 8. MGPUSim's GEMM replayed on the board (Phase 8)

MGPUSim ran a 1024³ GEMM once for each k and recorded every event that changed its last-level TLB. The board replays each recording in GPU time (1 FPGA cycle = 20 GPU cycles) through its own keyed index, TLB and SDRAM page walks. In exact mode every hit, set and flush must equal akita's and the per-round, per-set fill matrix must equal MGPUSim's. The 8 recordings are spread over four builds; all 32 settings were run on the board, with 0 mismatches and 0 walk errors, and every board fill matrix equals the model's.

| k | Rounds | Page walks | Re-keys | Flushed | FPGA run time | vs static | MGPUSim time change |
|---|---|---|---|---|---|---|---|
| off | 75 | 2,104 | 0 | 0 | 16.6 ms | — | — |
| 64 | 75 | 4,185 | 1 | 10 | 19.1 ms | +15.2 % | +0.05 % |
| 32 | 75 | 6,266 | 2 | 20 | 21.7 ms | +30.5 % | +0.80 % |
| 16 | 75 | 10,426 | 4 | 40 | 26.7 ms | +61.1 % | +1.06 % |
| 8 | 76 | 18,738 | 9 | 89 | 37.0 ms | +123 % | +1.41 % |
| 4 | 76 | 28,072 | 18 | 152 | 48.4 ms | +192 % | +2.30 % |
| 2 | 76 | 36,188 | 37 | 250 | 58.5 ms | +252 % | +2.28 % |
| 1 | 79 | 50,009 | 77 | 427 | 76.2 ms | +359 % | +6.18 % |

- **Who pays is the same on both vehicles:** walks, re-keys, flushed entries and the set of every fill are identical to MGPUSim for every k.
- **What it costs in time is not:** on the board every walk stops the replay for about 1 µs of real SDRAM, while a GPU hides most walk latency behind thousands of threads and MGPUSim charges about 100 ns. The FPGA slowdown is an upper bound for the board's memory, not a GPU prediction.
- **Attack from round 31:** alarm in round 31 for every k, 0 false alarms. The detector takes at most 911 cycles (18 µs) per round.
- **What-if mode** (the static recording, with the board re-keying every k rounds by itself) equals MGPUSim with k off, but gives only a lower bound on walks with k on: at k = 16, 2,634 walks against the real 10,426. After a flush MGPUSim has many requests to one page in flight, each starting its own walk, which a single replayed stream cannot recreate. This is why all eight values of k were recorded and replayed exactly.

## 9. The attacker's view on the board (Phase 9)

Phase 9 adds the second tenant of MGPUSim's live re-key probe run: a Prime+Probe attacker that owns 8 regions in each of the 256 sets, built under the published key. Every round it primes its sets, the victim's recorded GEMM events run, and it probes which of its regions are gone. The counts per round and per set form the probe contention matrix, the attacker's whole view of the victim. Three builds cover six re-key rates; all 12 board settings equal the model, and for every k both the probe matrix and the victim's fill matrix are identical to MGPUSim's own.

| k | Probe contention | Cross-tenant evictions | Re-keys | Flushed | Recoverable share (board) | Recoverable share (MGPUSim) |
|---|---|---|---|---|---|---|
| off | 427 | 427 | 0 | 0 | 1 | 1 |
| 64 | 427 | 427 | 1 | 9 | 0.8244 | 0.8244 |
| 32 | 427 | 427 | 2 | 13 | 0.3958 | 0.3958 |
| 16 | 428 | 426 | 4 | 29 | 0.2365 | 0.2365 |
| 8 | 441 | 432 | 9 | 58 | 0.1529 | 0.1529 |
| 1 | 427 | 427 | 77 | 427 | 0.0562 | 0.0562 |

- **Recoverable share:** the contention that falls in the 10 sets the attacker links to the victim with no re-keying (F0), per active round, relative to the no-re-key value. It is computed from the board's own probe matrices with MGPUSim's method (`tools/recoverable_p9.py`).
- **Finding:** the total contention hardly changes with k, so the attacker still sees that a victim runs, but after each re-key the victim's footprint lands in other sets. What the attacker can tie to the victim falls to 82 % at k = 64, 24 % at k = 16 and 5.6 % at k = 1.
- **Detector:** watching the victim's fills, 0 alarms at every k; watching the attacker tenant, an alarm in every round from round 1, with 0 false alarms.

## 10. The decoy with real TLB entries (Phase 10)

The deception part of the defence, until now only in the behavioural model, runs on the board. Three tenants share the TLB: the victim installs one of the PoC's website fingerprints, the attacker primes and probes, and after an alarm the hypervisor's decoy unit installs the PoC's decoy (`deceive/deception.py`) as real entries. Because a decoy can only add entries, a negative injection becomes 0. All 9 settings were run on the board: every counter and all 4,340 probe rows equal the model. The table scores the board's probe matrices with the PoC's own classifier and audit.

| Decoy strength | Attacker accuracy (board / PoC) | Redirected to the decoy site (board / PoC) | Audit AUC (board / PoC) | Victim entries pushed out by the decoy |
|---|---|---|---|---|
| none | 0.928 / 0.928 | — | — | 0 |
| 0.25 | 0.846 / 0.842 | 0.054 / 0.054 | 0.891 / 0.805 | 376 (0.2 %) |
| 0.5 | 0.648 / 0.631 | 0.219 / 0.231 | 0.940 / 0.893 | 1,048 (0.7 %) |
| 1.0 | 0.252 / 0.237 | 0.642 / 0.648 | 0.993 / 0.975 | 4,361 (2.7 %) |
| 2.0 | 0.092 / 0.094 | 0.758 / 0.771 | 1.000 / 1.000 | 23,226 (14.5 %) |

- **The attacker is misled as much as in the PoC:** at strength 2 it is near chance (4 % for 25 sites) and 76 % of its guesses name the decoy site.
- **An add-only decoy is a little easier to spot at low strength** (audit AUC 0.891 against 0.805). At strength 1 and 2 the decoy is detectable in both vehicles, as the PoC reports.
- **Cost, measured only on the board:** the decoy evicts up to 14.5 % of the victim's TLB entries (strength 2), each a page walk the victim must repeat, and takes 6 to 21 µs per fingerprint to install.

## 11. Detect, deceive and prevent on one chip (Phase 11)

All three parts run together on MGPUSim's GEMM, with and without MGPUSim's Prime+Probe attacker as a second tenant. The victim is re-keyed every k rounds by a fixed count, never by the alarm, so a tenant cannot trigger re-keys on purpose. A two-channel live detector scores the victim's fills (channel 0) and the other tenant's TLB accesses, counted from its real prime and probe operations (channel 1). The first alarm arms the Phase 10 decoy, which installs hypervisor entries in 45 sets before every later probe. All 36 runs (5 builds) equal the model on the board: every counter, both channels' signature and all 24 attack probe matrices.

| k | Benign run cycles (vs off) | Attack: alarms victim ch / other ch | Recoverable share (decoy off) | Decoy share of the probe contention, strength 0.5 / 1 / 2 | Victim entries lost to the decoy at strength 2 |
|---|---|---|---|---|---|
| off | 829,517 | 0 / 79 | 1 | 93.2 / 96.2 / 98.1 % | 24 |
| 64 | 956,346 (+15.3 %) | 0 / 79 | 0.8244 | 93.2 / 96.2 / 98.1 % | 38 |
| 32 | 1,082,585 (+30.5 %) | 0 / 79 | 0.3958 | 93.2 / 96.2 / 98.1 % | 56 |
| **16** | 1,336,883 (**+61.2 %**) | 0 / 80 | **0.2365** | 93.3 / **96.2** / 98.1 % | 35 |
| 8 | 1,851,666 (+123.2 %) | 0 / 81 | 0.1529 | 93.2 / 96.2 / 98.0 % | 32 |
| 1 | 3,810,269 (+359.3 %) | 0 / 79 | 0.0562 | 93.2 / 96.2 / 98.1 % | 42 |

- **Detection does not depend on k:** the attacker is flagged in round 1 at every k, the victim's own channel never alarms, and no benign run alarms, so the decoy never fires without an attack and costs nothing then.
- **Prevention follows k:** with the decoy off, the probe matrices are identical to Phase 9's, so the recoverable shares are the same.
- **Deception on top:** decoy share = (probe contention − contention without the decoy) / probe contention. The victim loses no entries at strengths 0.5 and 1. The decoy's work is 8 to 24 µs per round.
- **Re-keying is paid in every run:** benign cost grows from +15 % at k = 64 to +359 % at k = 1. Under attack the run time hardly changes with k (3.74 to 3.85 million cycles), because the attacker already evicts the victim every round.

The final demo ([Phase 12](../p12_demo_flash/)) is build 11b (k = 16) unchanged, as a flash image: its six runs and the expected value of every HEX page are in [`DEMO_SCRIPT.md`](../p12_demo_flash/DEMO_SCRIPT.md).

## 12. Comparison across the three vehicles

| | Behavioural model (BEH, Python) | Architectural model (ARCH, MGPUSim) | FPGA prototype (FPGA) |
|---|---|---|---|
| Keyed index | modelled | in akita's TLB | 97 LUTs, 319 MHz; 0 errors vs akita |
| TLB | 256 × 8, strict LRU | faithful region TLB | same, true LRU; 0 mismatches vs akita |
| Page walk | — | fixed 100 cycles (assumed) | **50 cycles measured** on SDRAM |
| Re-key cost at k = 16 | ≈ 6 % overhead (modelled, knee at R = 16) | GEMM: +396 % walks, +1.06 % simulated time | Synthetic trace: +14.5 % walks, +10.85 % run time. MGPUSim's GEMM (Phase 8): the same +396 % walks, +61.1 % board run time |
| Detector | AUC ≈ 0.93, TPR 0.85 at FPR 0.05 | AUC 1.000, alarm at round 1, 0/38 false alarms | 0 differences from the PoC on 10,276 decisions; 7.3 µs per decision |
| Attacker's recoverable share | — | 0.82 (k = 64) to 0.056 (k = 1) | identical, from the board's probe matrices (Phase 9) |
| Deception (strength 2) | attacker accuracy 0.094, 77 % redirected to the decoy | — | 0.092 and 76 %, with real decoy entries; costs 14.5 % of the victim's entries (Phase 10) |
| All three together | — | — | detected in round 1; at k = 16, 23.7 % of the real signal left and 96.2 % of the contention fake (Phase 11) |

**Why the slowdowns differ:** Phase 8 replays MGPUSim's own GEMM on the board, and the walks, flushes and sets come out identical, so the two vehicles agree on who pays. The time cost differs because the board stalls on every walk (1 µs of SDRAM), while a GPU computes between translations and hides most walk latency. The FPGA number is an upper bound.

## 13. Resource use

See [architecture.md § 5](architecture.md#5-resource-use).
