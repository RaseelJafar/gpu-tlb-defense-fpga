# Board top modules

Each phase has one top-level module that connects the block under test to the board: golden ROMs, a control state machine, counters, the HEX displays and the LEDs. All tops share the same board ports and a `hex7seg` helper (hex digit → active-low 7-segment).

| Top | Phase | Extra parameters | Extra ports |
|---|---|---|---|
| `t0_smoke` | 0 | — | only `HEX0`, `HEX1` |
| `top_de1soc` | 2 | `NV` = 9496 vectors, `NK` = 16 keys, `DB_BITS` = 19 | — |
| `top_p3` | 3 | `NA` = 32768 accesses, `NK` = 16, `KEY_P1` = 3, `KEY_P2` = 7, `DB_BITS` | — |
| `top_p4` | 4 | `NA`, `NE` = 32 epoch keys, `SLICE_B` = 10 (round = 2¹⁰ accesses), `DB_BITS` | — |
| `top_p4b` | 4b | as Phase 4, plus `INIT_WAIT` = 10000 | 39 SDRAM pins (`DRAM_*`) |
| `top_p5` | 5 | — (parameters live in `p5_core`) | — |
| `top_p6` | 6 | `DB_BITS` = 19, `NAME_BITS` = 27 (name shown for about 2 s), `INIT_WAIT` = 10000 | 39 SDRAM pins (`DRAM_*`) |
| `top_p7` | 7 | `NA` = 32768, `NR` = 96 rounds, `NE` = 32, `DB_BITS`, `INIT_WAIT` | 39 SDRAM pins (`DRAM_*`) |
| `top_p11` | 11 | as `top_p9`; `NEV` set per build in the `.qsf` | 39 SDRAM pins (`DRAM_*`) |
| `top_p10` | 10 | `DB_BITS` = 19 | 39 SDRAM pins, held idle |
| `top_p9` | 9 | as `top_p8`; the eviction-set ROM and probe RAM have fixed sizes (2,048 regions, 128 rounds × 256 sets) | 39 SDRAM pins (`DRAM_*`) |
| `top_p8` | 8 | `NEV` = event ROM depth (set per build in the `.qsf`), `NPG` = 2048 pages, `DB_BITS` = 19, `INIT_WAIT`, `ATK_START` = 31 | 39 SDRAM pins (`DRAM_*`) |

**Common board ports:** `CLOCK_50`, `KEY[3:0]` (active low), `SW[9:0]`, `LEDR[9:0]`, `HEX0` … `HEX5` (active low segments).

`DB_BITS` = 19 sets the button debounce to 2¹⁹ cycles = 10.5 ms.

## Controls by phase

| Control | Phase 2 | Phase 3 | Phase 4 | Phase 4b | Phase 5 |
|---|---|---|---|---|---|
| KEY0 | start | start (clears TLB) | start | start | run all 168 runs |
| KEY1 | clear | clear | clear | clear | — |
| Counter select | SW1:0 → HEX3..0 | SW2:0 → HEX5..0 | SW3:0 | SW3:0 | SW3:0 |
| SW6:4 | — | — | k: 0 off, 1 k1, 2 k2, 3 k4, 4 k8, 5 k16 | same | — |
| SW7 | — | — | — | fault: bad leaf | fault: no mean removal |
| SW8 | — | 1 = keyed map | — | SDRAM late capture | fault: honeypot off |
| SW9 | fault: row0 bit0 cleared | fault: always evict way 0 | fault: no flush | fault: no flush | fault: slice period 19 |
| LEDR0 / LEDR9 | PASS / FAIL | PASS / FAIL | PASS / FAIL | PASS / FAIL | PASS / FAIL |

Switches are sampled when KEY0 is pressed. Each phase README and summary lists every counter code and the value to expect.

## JTAG readout (Phases 4b to 11)

`top_p4b`, `top_p5`, `top_p7`, `top_p8`, `top_p9`, `top_p10`, `top_p11` and the Phase 6 design include an Intel In-System Sources & Probes block (`altsource_probe`). A host Tcl script (`board_tests.tcl`, run by `board_run.bat`) sets the sources like switches, presses start, waits and reads all counters, so no number is typed by hand.

| Instance | Probe bits | Source bits | Layout |
|---|---|---|---|
| `P4B` | 400 | 9 | 16 × 24-bit counters [383:0], run count [391:384], done 392, pass 393, fail 394, pt_ok 395, sd_init_done 396, mode [399:397]. Sources: [0] remote, [1] start, [2] clear, [5:3] k, [6] no flush, [7] bad leaf, [8] late capture |
| `P2` (Phase 6) | 100 | 4 | errors [15:0], checked [31:16], signature [47:32], cycles [79:48], first bad key [87:80], run count [95:88], done 96, pass 97, fail 98. Sources: [0] remote, [1] start, [2] fault, [3] clear |
| `P7` (Phase 7) | 433 | 8 | 16 × 24-bit counters [383:0] in SW3:0 order, run count [391:384], done 392, pass 393, fail 394, cfg [400:395], signature [432:401]. Sources: [0] remote, [1] start, [7:2] cfg |
| `P8` (Phase 8) | 489 | 21 | 15 × 24-bit counters [359:0] in SW3:0 order, run count [367:360], done 368, pass 369, fail 370, cfg [376:371], signature [408:377], read data [488:409]. Sources: [0] remote, [1] start, [7:2] cfg, [20:8] read address: with bit 12 low, one 80-bit row of the fill matrix (8 sets × 10 bits); with bit 12 high, the record and flushed count of one round |
| `P9` (Phase 9) | 497 | 22 | 14 × 24-bit counters [335:0] (as P8 without the event count), probe total [351:336], cross-tenant evictions [367:352], run count [375:368], done 376, pass 377, fail 378, cfg [384:379], signature [416:385], read data [496:417]. Sources: [0] remote, [1] start, [7:2] cfg, [21:8] read address: [13:12] = 0 fill matrix row, 1 round record, 2 probe matrix row (8 sets × 4 bits) |
| `P10` (Phase 10) | 367 | 19 | 8 × 24-bit counters [191:0] (mismatches, fingerprints, probe total, victim installs, decoy installs, victim evicted by decoy, attacker evicted by victim, attacker evicted by decoy), run cycles [223:192], decoy cycles [255:224], signature [287:256], run count [295:288], done 296, pass 297, fail 298, cfg [302:299], probe row word [366:303] (16 sets × 4 bits). Sources: [0] remote, [1] start, [5:2] cfg, [18:6] read address {fingerprint 9 bits, word 4 bits} |
| `P11` (Phase 11) | 505 | 21 | 15 × 24-bit counters [359:0] (mismatches, rounds, victim walks, re-keys, flushed, alarm rounds, victim-channel alarms, attacker-channel alarms, first alarm, decoy installs, victim evicted by decoy, attacker evicted by decoy, decoy-caused walks, run cycles, decoy cycles), probe total [375:360], cross-tenant evictions [391:376], run count [399:392], done 400, pass 401, fail 402, cfg [408:403], signature [440:409], read data [504:441]. Sources: [0] remote, [1] start, [7:2] cfg, [20:8] read address: bit 12 low, one probe matrix word {round 7 bits, 8-set group 5 bits} (8 sets × 4 bits); bit 12 high, the record and flushed count of one round |
| `P5` | 469 | 14 | 14 × 24-bit counters [335:0], cycles [367:336], signature [399:368], run record [452:400], done 453, pass 454, fail 455, busy 456, faults [459:457], last alarm 460, run count [468:461]. Sources: [0] remote, [1] start, [10:3] run index, [13:11] {period19, hpoff, nomean}. Phase 6 adds source [14] = SW4 alarm rule (15 source bits) |

All JTAG sources go through a 2-flop synchroniser before the 50 MHz logic uses them (see [../bugs-and-lessons.md](../bugs-and-lessons.md) for why).

In Phase 6, `P4B` has the Phase 4b layout and `P5` the Phase 5 layout, so the same decoding applies.

Because `altsource_probe` is an Intel IP, `top_p4b`, `top_p5`, `top_p6`, `top_p7`, `top_p8`, `top_p9`, `top_p10` and `top_p11` compile only in Quartus. The Icarus testbenches drive the core directly (`tb_p4b.v`, `tb_p6.v`, `tb_p7.v`, `tb_p8.v`, `tb_p9.v`, `tb_p10.v` and `tb_p11.v` use `-DSIM`; `tb_p5.v` instantiates `p5_core`).

## Phase 6: one design for three tests

`top_p6` holds three test units and chooses one with KEY1. Each unit is the datapath, counters and JTAG instance of its phase, with the buttons, display and LEDs taken out:

| Unit | From | Changes |
|---|---|---|
| `p2_unit` | `top_de1soc` (Phase 2) | Vector ROM 39 bits wide instead of 48 (same data). JTAG instance `P2` is new |
| `p4b_unit` | `top_p4b` (Phase 4b) | Trace ROM 50 bits wide instead of 64 (same data). PLL moved to `top_p6` |
| `p5_unit` | `top_p5` (Phase 5) | Trimmed set (13 traces, 52 runs); SW4 selects the alarm rule; PASS also needs signature `CAA98302` |

| Control | Job |
|---|---|
| KEY0 | Start the selected test |
| KEY1 | Next test: 2 → 4b → 5 → 2; HEX shows `P   2`, `P  4b` or `P   5` |
| KEY2 (hold) | Show the name of the selected test |
| KEY3 (hold) | Clear the results of test 2 or 4b |
| Switches | Same meaning as in the phase of the selected test; in test 5, SW4 = alarm rule (0 PoC, 1 60-round warm-up) |
| LEDR7 | Heartbeat (blinks while the design runs) |

All inputs, including the JTAG sources of the three instances, pass a 2-flop synchroniser. The full demo with expected values is [p6_demo/DEMO_SCRIPT.md](../../p6_demo/DEMO_SCRIPT.md).

## Phase 7: the live loop

`top_p7` runs 96 rounds of 1,024 accesses (the Phase 4 trace replayed 3 times) through the Phase 4b datapath, with a k timer for the re-key and `live_det` scoring each round. It also holds the fill-count RAM, the per-round golden check and the counters.

| Control | Job |
|---|---|
| KEY0 | Start a run (switches latched here) |
| KEY1 | Clear |
| SW6:4 | k: 000 off, 001 k1, 010 k2, 011 k4, 100 k8, 101 k16, 110 k32, 111 k64 |
| SW8:7 | Scenario: 00 benign, 01 attack from round 1, 10 from round 41, 11 from round 81 |
| SW9 | Honeypot window: 0 mean of all rounds, 1 current round |
| SW3:0 | Counter shown on HEX5..HEX0 (16 counters, listed in [p7_live_loop/README.md](../../p7_live_loop/README.md#controls)) |
| LEDR0 / LEDR9 | PASS / FAIL; LEDR3 alarm, LEDR4 re-key + flush, LEDR6 attack active, LEDR7 heartbeat |

SW9..SW4 form the setting number `cfg` (0 to 63) used by the JTAG script.

## Phase 8: MGPUSim's GEMM, replayed

`top_p8` plays MGPUSim's recorded last-level TLB events (hit, fill, round end, re-key) from the event ROM in GPU time through the Phase 7 datapath: keyed index, region TLB, page walks in SDRAM, the fill matrix and `live_det`. Each event is checked against the recording as it is replayed. The same RTL is compiled into four builds that differ only in their ROMs and `NEV`.

| Control | Job |
|---|---|
| KEY0 | Start a replay (switches latched here) |
| KEY1 | Clear |
| SW4 | Mode: 0 what-if (static stream, the board re-keys every k rounds), 1 exact (MGPUSim's run for that k) |
| SW7:5 | k: 000 off, 001 k1, 010 k2, 011 k4, 100 k8, 101 k16, 110 k32, 111 k64 |
| SW8 | Attacker footprint from round 31 |
| SW3:0 | Counter shown on HEX5..HEX0 (listed in [p8_gemm_replay/README.md](../../p8_gemm_replay/README.md#controls)) |
| LEDR0 / LEDR9 | PASS / FAIL (LEDR9 also when the selected stream is not in this build); LEDR3 alarm, LEDR4 re-key + flush, LEDR8 what-if with re-key |

SW9..SW4 form the setting number `cfg` used by the JTAG script; SW9 stays at 0.

## Phase 9: the attacker on the chip

`top_p9` is `top_p8` plus MGPUSim's Prime+Probe attacker: an eviction-set ROM, a prime and probe state machine that shares the TLB port, and a probe matrix RAM. The same RTL is compiled into three builds (9a, 9b, 9c) that differ only in their ROMs.

| Control | Job |
|---|---|
| KEY0 / KEY1 | Start a run (switches latched here) / clear |
| SW7:5 | k, as in Phase 8; a k that is not in the build ends at once with LEDR9 on |
| SW8 | Detector view: 0 the victim's fills, 1 the attacker tenant's accesses |
| SW3:0 | Counter shown on HEX5..HEX0 (listed in [p9a_attacker_replay/README.md](../../p9a_attacker_replay/README.md#controls)); 3 = probe contention total, D = cross-tenant evictions |
| LEDR0 / LEDR9 | PASS / FAIL; LEDR6 attacker unit busy, LEDR8 board re-key timer |

SW9..SW4 form the setting number `cfg`; SW4 and SW9 stay at 0.

## Phase 10: the decoy

`top_p10` shares the TLB between three tenants (victim, attacker, decoy) and runs one fingerprint at a time: clear, prime, victim installs, decoy installs, probe. There is no page walk, so the SDRAM pins are held idle.

| Control | Job |
|---|---|
| KEY0 / KEY1 | Start a run (switches latched here) / clear |
| SW7:4 | `cfg`: 0 no decoy; 1 to 4 decoy strength 0.25, 0.5, 1, 2 (first PoC draw); 5 to 8 the same with the second draw |
| SW3:0 | Counter shown on HEX5..HEX0 (listed in [p10_decoy/README.md](../../p10_decoy/README.md#controls)) |
| LEDR0 / LEDR9 | PASS / FAIL; LEDR5 decoy unit busy, LEDR6 attacker busy |

## Phase 11: detect, deceive and prevent on one chip

`top_p11` is `top_p9` plus the Phase 10 decoy unit, per-tenant access counters, the two-channel detector `live_det2` and a re-key timer that counts rounds. The alarm arms the decoy; it never triggers a re-key. The same RTL is compiled into five builds (11a to 11e) that differ only in their ROMs and `NEV`.

| Control | Job |
|---|---|
| KEY0 / KEY1 | Start a run (switches latched here) / clear |
| SW4 | Scenario: 0 benign (victim alone), 1 attack |
| SW7:5 | k: 0 off, 1 k1, 4 k8, 5 k16, 6 k32, 7 k64; a setting that is not in the build ends at once with LEDR9 on |
| SW9:8 | Decoy on alarm: 0 off, 1 strength 0.5, 2 strength 1, 3 strength 2 |
| SW3:0 | Counter shown on HEX5..HEX0 (listed in [p11a_rekey_static_k64_k32_k1/README.md](../../p11a_rekey_static_k64_k32_k1/README.md#controls)) |
| LEDR0 / LEDR9 | PASS / FAIL; LEDR3 alarm, LEDR5 decoy armed, LEDR6 attacker busy, LEDR8 decoy unit busy |

SW9..SW4 form the setting number `cfg`.

