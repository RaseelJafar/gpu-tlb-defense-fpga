# DE1-SoC Board Guide — Phase 4b Design (TLB + Re-key + Flush + SDRAM Page Walks)

**Project:** GPU Malware Detection and Prevention for AI Systems
**Design on the board:** `p4b_walk_timing.sof` (Terasic DE1-SoC, Cyclone V 5CSEMA5)

This guide explains every key, switch, LED and display of the design, what each test does, how to run it with the switches, and what the board should show.

---

## 1. What the design does (in one paragraph)

The FPGA contains a copy of the GPU's shared TLB (256 sets × 8 ways, true LRU), as in the MGPUSim simulator. It replays **32,768 memory translations** from two programs that take turns: tenant 1 (the protected "victim") and tenant 2. Every **k rounds** (1 round = 1,024 translations) the victim gets a **new secret key** and its TLB entries are **flushed**. On every TLB **miss**, the TLB stops and a **page walk** reads a 4-level page table from the board's **64 MB SDRAM chip**. Every result is compared, translation by translation, with the answer from the simulator (akita). The FPGA counts everything in clock cycles (1 cycle = 20 ns) and shows the counters on the HEX displays.

---

## 2. Keys (push buttons)

| Key | Purpose |
|---|---|
| **KEY0** | **Start a test.** The switches SW9, SW8, SW7 and SW6:4 are read at this moment. |
| **KEY1** | **Clear** all counters and go back to idle (the page tables stay in the SDRAM). |
| KEY2, KEY3 | Not used. |

---

## 3. Switches

| Switch | Purpose | Down (0) | Up (1) |
|---|---|---|---|
| **SW9** | Flush test | Normal: re-key **with** flush | **Fault:** re-key **without** flush (stale victim entries stay in the TLB) |
| **SW8** | SDRAM read timing test | Normal read timing | **Fault:** read data one cycle late (every page walk reads garbage) |
| **SW7** | Page-table test | Correct page tables | **Fault:** tenant 2's final page entries written wrong |
| **SW6:4** | Re-key period **k** | see table below | |
| **SW3:0** | Which counter the HEX displays show | see Section 5 | |
| SW5, SW4 | (part of SW6:4) | | |

**SW6:4 → k**

| SW6 SW5 SW4 | k | Meaning |
|---|---|---|
| 0 0 0 | **off** | No re-keying, no flushing (baseline) |
| 1 0 1 | **16** | New key every 16 rounds (1 re-key in this trace) |
| 1 0 0 | **8** | Every 8 rounds (3 re-keys) |
| 0 1 1 | **4** | Every 4 rounds (7 re-keys) |
| 0 1 0 | **2** | Every 2 rounds (15 re-keys) |
| 0 0 1 | **1** | Every round (31 re-keys), strongest protection |
| 1 1 0 / 1 1 1 | off | Same as off |

SW9, SW8, SW7 and SW6:4 only take effect when you press KEY0. SW3:0 can be changed any time.

---

## 4. LEDs

| LED | Meaning when ON |
|---|---|
| **LEDR0** | **PASS**: run finished with 0 TLB mismatches **and** 0 walk errors |
| **LEDR1** | Test running |
| **LEDR2** | Test finished: results are ready on the displays |
| **LEDR3** | Flushing the victim's TLB entries |
| **LEDR4** | Doing a page walk in the SDRAM |
| **LEDR5** | Writing the page tables into the SDRAM |
| **LEDR6** | A fault switch is on (SW9 or SW7) |
| **LEDR7** | **Blinks** about once per second: the design is alive |
| **LEDR8** | Re-keying is on (k ≠ off) |
| **LEDR9** | **FAIL**: TLB mismatches or walk errors found |

LEDR1, LEDR3, LEDR4 and LEDR5 light for only milliseconds, so they just flicker. After a run you will see **LEDR2 + LEDR0** (pass) or **LEDR2 + LEDR9** (fail).

---

## 5. HEX displays: the 16 counters (choose with SW3:0)

HEX5…HEX0 show a **6-digit hexadecimal** number. To convert: Windows Calculator → Programmer → HEX → type the value → read DEC.

| SW3:0 | Counter | What it means | Normal value (k off) |
|---|---|---|---|
| `0000` | **TLB mismatches** | Translations where the FPGA's TLB disagreed with the simulator. **Must be 0.** | `000000` |
| `0001` | Hits | Translations found in the TLB | `004C7F` (19,583) |
| `0010` | Misses | Translations not found in the TLB | `003381` (13,185) |
| `0011` | Victim misses | Misses of tenant 1 (the protected program) | `000D51` (3,409) |
| `0100` | **Page walks** | Walks done in SDRAM, always equal to misses | `003381` (13,185) |
| `0101` | **Walk errors** | Walks that returned a wrong entry. **Must be 0.** | `000000` |
| `0110` | **Average walk time** | Cycles per walk (× 20 ns) | `000032` (50 = 1.0 µs) |
| `0111` | Shortest walk | Cycles | `000032` (50) |
| `1000` | Longest walk | Cycles (a walk that met a DRAM refresh) | `000038` (56 = 1.12 µs) |
| `1001` | **Run time** | Total cycles of the test (× 20 ns) | ≈ `0DAxxx` (≈ 896,000 = 17.9 ms) |
| `1010` | Walk time | Total cycles spent in page walks | ≈ `0A2xxx` (≈ 666,700) |
| `1011` | Flush time | Total cycles spent flushing | `000000` |
| `1100` | Re-keys | Number of key changes | `000000` |
| `1101` | Flushed entries | Victim TLB entries removed by flushes | `000000` |
| `1110` | Cross-tenant evictions | Times one tenant evicted the other's entry (the side-channel signal) | `00006C` (108) |
| `1111` | **Page-table write time** | Cycles to write the page tables into SDRAM (only on runs that write them, see 7.2) | ≈ `15893D` (28.2 ms) or `000000` |

**Values marked ≈ are times.** They change by a few hundred cycles on every press, because the SDRAM refresh timer runs independently of KEY0. Only the first 3 hex digits are stable. All other counters are exact and must match the tables.

---

## 6. How to run a test (step by step)

1. Check that **LEDR7 is blinking** (design loaded).
2. Set **SW6:4** to the k you want (Section 3).
3. Set the fault switches **SW9, SW8, SW7** (all **down** for a normal test).
4. Press **KEY0**. After less than 0.1 s, **LEDR2** lights, together with **LEDR0** (pass) or **LEDR9** (fail).
5. Move **SW3:0** through the counters you want and read HEX5…HEX0.
6. To run another test, change the switches and press **KEY0** again (KEY1 only clears).

**Which tests should pass?** Only the runs with SW9 = SW8 = SW7 = 0 (and k off with SW9 = 1, since there is nothing to flush). Every other combination **must fail**. That is the proof that the checker really detects each kind of fault.

---

## 7. All 48 tests: expected results

**6 values of k × 8 combinations of SW9 / SW8 / SW7.** Columns are the SW3:0 setting; values are hex.

**Sources:** the `0 0 0` rows and four fault rows were **measured on the board** (read over JTAG). The no-flush rows for k = 8/4/2/1 come from simulation. The other combinations follow from the design's logic: only SW9 changes the TLB, while SW8 and SW7 only change walk results.

**Same in every test:**
- `0111` (min walk) = `0110` (avg walk).
- `1010` (walk time) ≈ `1001` minus about 230,000 cycles.
- `1111`: see 7.2.

### 6.1 k off (no re-keying): SW6:4 = `000`

| Test | SW9 SW8 SW7 | 0000 mism | 0001 hits | 0010 = 0100 misses/walks | 0011 victim | 0101 walk err | 0110/0111/1000 avg/min/max | 1001 run ≈ | 1011 flush | 1100 rekeys | 1101 flushed | 1110 cross | LEDs | Meaning |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| T01 | 0 0 0 | 000000 | 004C7F | 003381 | 000D51 | 000000 | 32/32/38 | 0DAxxx | 000000 | 000000 | 000000 | 00006C | **LEDR0** PASS | normal run |
| T02 | 0 0 1 | 000000 | 004C7F | 003381 | 000D51 | 002630 | 32/32/38 | 0DAxxx | 000000 | 000000 | 000000 | 00006C | **LEDR9** FAIL | 9,776 bad tenant-2 leaves caught |
| T03 | 0 1 0 | 000000 | 004C7F | 003381 | 000D51 | 003381 | 1C/1C/22 | 092xxx | 000000 | 000000 | 000000 | 00006C | **LEDR9** FAIL | every walk fails at level 1 |
| T04 | 0 1 1 | 000000 | 004C7F | 003381 | 000D51 | 003381 | 1C/1C/22 | 092xxx | 000000 | 000000 | 000000 | 00006C | **LEDR9** FAIL | every walk fails at level 1 |
| T05 | 1 0 0 | 000000 | 004C7F | 003381 | 000D51 | 000000 | 32/32/38 | 0DAxxx | 000000 | 000000 | 000000 | 00006C | **LEDR0** PASS | SW9 has no effect (nothing to flush) |
| T06 | 1 0 1 | 000000 | 004C7F | 003381 | 000D51 | 002630 | 32/32/38 | 0DAxxx | 000000 | 000000 | 000000 | 00006C | **LEDR9** FAIL | SW9 has no effect (nothing to flush); 9,776 bad tenant-2 leaves caught |
| T07 | 1 1 0 | 000000 | 004C7F | 003381 | 000D51 | 003381 | 1C/1C/22 | 092xxx | 000000 | 000000 | 000000 | 00006C | **LEDR9** FAIL | SW9 has no effect (nothing to flush); every walk fails at level 1 |
| T08 | 1 1 1 | 000000 | 004C7F | 003381 | 000D51 | 003381 | 1C/1C/22 | 092xxx | 000000 | 000000 | 000000 | 00006C | **LEDR9** FAIL | SW9 has no effect (nothing to flush); every walk fails at level 1 |

### 6.2 k = 16 (re-key every 16 rounds): SW6:4 = `101`

| Test | SW9 SW8 SW7 | 0000 mism | 0001 hits | 0010 = 0100 misses/walks | 0011 victim | 0101 walk err | 0110/0111/1000 avg/min/max | 1001 run ≈ | 1011 flush | 1100 rekeys | 1101 flushed | 1110 cross | LEDs | Meaning |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| T09 | 0 0 0 | 000000 | 00450A | 003AF6 | 0014B9 | 000000 | 32/32/38 | 0F2xxx | 000202 | 000001 | 000096 | 00007D | **LEDR0** PASS | normal run |
| T10 | 0 0 1 | 000000 | 00450A | 003AF6 | 0014B9 | 00263D | 32/32/38 | 0F2xxx | 000202 | 000001 | 000096 | 00007D | **LEDR9** FAIL | 9,789 bad tenant-2 leaves caught |
| T11 | 0 1 0 | 000000 | 00450A | 003AF6 | 0014B9 | 003AF6 | 1C/1C/22 | 0A0xxx | 000202 | 000001 | 000096 | 00007D | **LEDR9** FAIL | every walk fails at level 1 |
| T12 | 0 1 1 | 000000 | 00450A | 003AF6 | 0014B9 | 003AF6 | 1C/1C/22 | 0A0xxx | 000202 | 000001 | 000096 | 00007D | **LEDR9** FAIL | every walk fails at level 1 |
| T13 | 1 0 0 | 000121 | 004509 | 003AF7 | 0014B9 | 000000 | 32/32/38 | 0F2xxx | 000000 | 000001 | 000000 | 000123 | **LEDR9** FAIL | no flush → 289 TLB mismatches |
| T14 | 1 0 1 | 000121 | 004509 | 003AF7 | 0014B9 | 00263E | 32/32/38 | 0F2xxx | 000000 | 000001 | 000000 | 000123 | **LEDR9** FAIL | no flush → 289 TLB mismatches; 9,790 bad tenant-2 leaves caught |
| T15 | 1 1 0 | 000121 | 004509 | 003AF7 | 0014B9 | 003AF7 | 1C/1C/22 | 0A0xxx | 000000 | 000001 | 000000 | 000123 | **LEDR9** FAIL | no flush → 289 TLB mismatches; every walk fails at level 1 |
| T16 | 1 1 1 | 000121 | 004509 | 003AF7 | 0014B9 | 003AF7 | 1C/1C/22 | 0A0xxx | 000000 | 000001 | 000000 | 000123 | **LEDR9** FAIL | no flush → 289 TLB mismatches; every walk fails at level 1 |

### 6.3 k = 8 (re-key every 8 rounds): SW6:4 = `100`

| Test | SW9 SW8 SW7 | 0000 mism | 0001 hits | 0010 = 0100 misses/walks | 0011 victim | 0101 walk err | 0110/0111/1000 avg/min/max | 1001 run ≈ | 1011 flush | 1100 rekeys | 1101 flushed | 1110 cross | LEDs | Meaning |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| T17 | 0 0 0 | 000000 | 0038DA | 004726 | 0020FE | 000000 | 32/32/38 | 119xxx | 000606 | 000003 | 0001BE | 000097 | **LEDR0** PASS | normal run |
| T18 | 0 0 1 | 000000 | 0038DA | 004726 | 0020FE | 002628 | 32/32/38 | 119xxx | 000606 | 000003 | 0001BE | 000097 | **LEDR9** FAIL | 9,768 bad tenant-2 leaves caught |
| T19 | 0 1 0 | 000000 | 0038DA | 004726 | 0020FE | 004726 | 1C/1C/22 | 0B5xxx | 000606 | 000003 | 0001BE | 000097 | **LEDR9** FAIL | every walk fails at level 1 |
| T20 | 0 1 1 | 000000 | 0038DA | 004726 | 0020FE | 004726 | 1C/1C/22 | 0B5xxx | 000606 | 000003 | 0001BE | 000097 | **LEDR9** FAIL | every walk fails at level 1 |
| T21 | 1 0 0 | 000317 | 0038EF | 004711 | 0020D5 | 000000 | 32/32/38 | 118xxx | 000000 | 000003 | 000000 | 000235 | **LEDR9** FAIL | no flush → 791 TLB mismatches |
| T22 | 1 0 1 | 000317 | 0038EF | 004711 | 0020D5 | 00263C | 32/32/38 | 118xxx | 000000 | 000003 | 000000 | 000235 | **LEDR9** FAIL | no flush → 791 TLB mismatches; 9,788 bad tenant-2 leaves caught |
| T23 | 1 1 0 | 000317 | 0038EF | 004711 | 0020D5 | 004711 | 1C/1C/22 | 0B5xxx | 000000 | 000003 | 000000 | 000235 | **LEDR9** FAIL | no flush → 791 TLB mismatches; every walk fails at level 1 |
| T24 | 1 1 1 | 000317 | 0038EF | 004711 | 0020D5 | 004711 | 1C/1C/22 | 0B5xxx | 000000 | 000003 | 000000 | 000235 | **LEDR9** FAIL | no flush → 791 TLB mismatches; every walk fails at level 1 |

### 6.4 k = 4 (re-key every 4 rounds): SW6:4 = `011`

| Test | SW9 SW8 SW7 | 0000 mism | 0001 hits | 0010 = 0100 misses/walks | 0011 victim | 0101 walk err | 0110/0111/1000 avg/min/max | 1001 run ≈ | 1011 flush | 1100 rekeys | 1101 flushed | 1110 cross | LEDs | Meaning |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| T25 | 0 0 0 | 000000 | 002FB7 | 005049 | 002A20 | 000000 | 32/32/38 | 136xxx | 000E0E | 000007 | 0003CE | 000142 | **LEDR0** PASS | normal run |
| T26 | 0 0 1 | 000000 | 002FB7 | 005049 | 002A20 | 002629 | 32/32/38 | 136xxx | 000E0E | 000007 | 0003CE | 000142 | **LEDR9** FAIL | 9,769 bad tenant-2 leaves caught |
| T27 | 0 1 0 | 000000 | 002FB7 | 005049 | 002A20 | 005049 | 1C/1C/22 | 0C6xxx | 000E0E | 000007 | 0003CE | 000142 | **LEDR9** FAIL | every walk fails at level 1 |
| T28 | 0 1 1 | 000000 | 002FB7 | 005049 | 002A20 | 005049 | 1C/1C/22 | 0C6xxx | 000E0E | 000007 | 0003CE | 000142 | **LEDR9** FAIL | every walk fails at level 1 |
| T29 | 1 0 0 | 000617 | 002FDA | 005026 | 0029D8 | 000000 | 32/32/38 | 135xxx | 000000 | 000007 | 000000 | 000405 | **LEDR9** FAIL | no flush → 1,559 TLB mismatches |
| T30 | 1 0 1 | 000617 | 002FDA | 005026 | 0029D8 | 00264E | 32/32/38 | 135xxx | 000000 | 000007 | 000000 | 000405 | **LEDR9** FAIL | no flush → 1,559 TLB mismatches; 9,806 bad tenant-2 leaves caught |
| T31 | 1 1 0 | 000617 | 002FDA | 005026 | 0029D8 | 005026 | 1C/1C/22 | 0C5xxx | 000000 | 000007 | 000000 | 000405 | **LEDR9** FAIL | no flush → 1,559 TLB mismatches; every walk fails at level 1 |
| T32 | 1 1 1 | 000617 | 002FDA | 005026 | 0029D8 | 005026 | 1C/1C/22 | 0C5xxx | 000000 | 000007 | 000000 | 000405 | **LEDR9** FAIL | no flush → 1,559 TLB mismatches; every walk fails at level 1 |

### 6.5 k = 2 (re-key every 2 rounds): SW6:4 = `010`

| Test | SW9 SW8 SW7 | 0000 mism | 0001 hits | 0010 = 0100 misses/walks | 0011 victim | 0101 walk err | 0110/0111/1000 avg/min/max | 1001 run ≈ | 1011 flush | 1100 rekeys | 1101 flushed | 1110 cross | LEDs | Meaning |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| T33 | 0 0 0 | 000000 | 002D17 | 0052E9 | 002CAB | 000000 | 32/32/38 | 13Fxxx | 001E1E | 00000F | 0007CE | 000235 | **LEDR0** PASS | normal run |
| T34 | 0 0 1 | 000000 | 002D17 | 0052E9 | 002CAB | 00263E | 32/32/38 | 13Fxxx | 001E1E | 00000F | 0007CE | 000235 | **LEDR9** FAIL | 9,790 bad tenant-2 leaves caught |
| T35 | 0 1 0 | 000000 | 002D17 | 0052E9 | 002CAB | 0052E9 | 1C/1C/22 | 0CCxxx | 001E1E | 00000F | 0007CE | 000235 | **LEDR9** FAIL | every walk fails at level 1 |
| T36 | 0 1 1 | 000000 | 002D17 | 0052E9 | 002CAB | 0052E9 | 1C/1C/22 | 0CCxxx | 001E1E | 00000F | 0007CE | 000235 | **LEDR9** FAIL | every walk fails at level 1 |
| T37 | 1 0 0 | 000B09 | 002D03 | 0052FD | 002C7F | 000000 | 32/32/38 | 13Exxx | 000000 | 00000F | 000000 | 000774 | **LEDR9** FAIL | no flush → 2,825 TLB mismatches |
| T38 | 1 0 1 | 000B09 | 002D03 | 0052FD | 002C7F | 00267E | 32/32/38 | 13Exxx | 000000 | 00000F | 000000 | 000774 | **LEDR9** FAIL | no flush → 2,825 TLB mismatches; 9,854 bad tenant-2 leaves caught |
| T39 | 1 1 0 | 000B09 | 002D03 | 0052FD | 002C7F | 0052FD | 1C/1C/22 | 0CAxxx | 000000 | 00000F | 000000 | 000774 | **LEDR9** FAIL | no flush → 2,825 TLB mismatches; every walk fails at level 1 |
| T40 | 1 1 1 | 000B09 | 002D03 | 0052FD | 002C7F | 0052FD | 1C/1C/22 | 0CAxxx | 000000 | 00000F | 000000 | 000774 | **LEDR9** FAIL | no flush → 2,825 TLB mismatches; every walk fails at level 1 |

### 6.6 k = 1 (re-key every 1 round): SW6:4 = `001`

| Test | SW9 SW8 SW7 | 0000 mism | 0001 hits | 0010 = 0100 misses/walks | 0011 victim | 0101 walk err | 0110/0111/1000 avg/min/max | 1001 run ≈ | 1011 flush | 1100 rekeys | 1101 flushed | 1110 cross | LEDs | Meaning |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| T41 | 0 0 0 | 000000 | 002D35 | 0052CB | 002CAB | 000000 | 32/32/38 | 141xxx | 003E3E | 00001F | 000855 | 000327 | **LEDR0** PASS | normal run |
| T42 | 0 0 1 | 000000 | 002D35 | 0052CB | 002CAB | 002620 | 32/32/38 | 141xxx | 003E3E | 00001F | 000855 | 000327 | **LEDR9** FAIL | 9,760 bad tenant-2 leaves caught |
| T43 | 0 1 0 | 000000 | 002D35 | 0052CB | 002CAB | 0052CB | 1C/1C/22 | 0CExxx | 003E3E | 00001F | 000855 | 000327 | **LEDR9** FAIL | every walk fails at level 1 |
| T44 | 0 1 1 | 000000 | 002D35 | 0052CB | 002CAB | 0052CB | 1C/1C/22 | 0CExxx | 003E3E | 00001F | 000855 | 000327 | **LEDR9** FAIL | every walk fails at level 1 |
| T45 | 1 0 0 | 000B8A | 002CF5 | 00530B | 002C8B | 000000 | 32/32/38 | 13Exxx | 000000 | 00001F | 000000 | 000738 | **LEDR9** FAIL | no flush → 2,954 TLB mismatches |
| T46 | 1 0 1 | 000B8A | 002CF5 | 00530B | 002C8B | 002680 | 32/32/38 | 13Exxx | 000000 | 00001F | 000000 | 000738 | **LEDR9** FAIL | no flush → 2,954 TLB mismatches; 9,856 bad tenant-2 leaves caught |
| T47 | 1 1 0 | 000B8A | 002CF5 | 00530B | 002C8B | 00530B | 1C/1C/22 | 0CAxxx | 000000 | 00001F | 000000 | 000738 | **LEDR9** FAIL | no flush → 2,954 TLB mismatches; every walk fails at level 1 |
| T48 | 1 1 1 | 000B8A | 002CF5 | 00530B | 002C8B | 00530B | 1C/1C/22 | 0CAxxx | 000000 | 00001F | 000000 | 000738 | **LEDR9** FAIL | no flush → 2,954 TLB mismatches; every walk fails at level 1 |
### 7.1 Decimal values of the important hex numbers

| Hex | Decimal | Where |
|---|---|---|
| `003381` | 13,185 | walks/misses, k off |
| `002630` | 9,776 | walk errors with SW7 (k off) = tenant 2's walks |
| `000121` | 289 | mismatches, no flush, k = 16 |
| `000317` | 791 | mismatches, no flush, k = 8 |
| `000617` | 1,559 | mismatches, no flush, k = 4 |
| `000B09` | 2,825 | mismatches, no flush, k = 2 |
| `000B8A` | 2,954 | mismatches, no flush, k = 1 |
| `000032` / `000038` | 50 / 56 cycles | normal walk avg / max (1.0 / 1.12 µs) |
| `00001C` / `000022` | 28 / 34 cycles | walk avg / max when SW8 is up (the walk stops at level 1) |
| `000202` | 514 cycles | one flush = 10.3 µs |

### 7.2 Page-table write time (`1111`)

The page tables (139,282 entries, both tenants, 4 levels) are written into the SDRAM only when needed:
- on the **first KEY0 press after uploading** the design, and
- on any run where **SW7 changed** since the previous run.

On those runs `1111` ≈ **`15893D`** (1,411,389 cycles = **28.2 ms**, about 10 cycles per entry). On all other runs it shows `000000`, because the tables are already in memory.

**To see it without re-uploading:** press KEY0 with SW7 **up**, then put SW7 **down** and press KEY0 again, then set SW3:0 = `1111`.

---

## 8. What each kind of result means

| What you see | Meaning |
|---|---|
| `0000` = 0 and `0101` = 0, LEDR0 | The FPGA TLB behaved exactly like the simulator and every page walk read correct data from SDRAM. |
| `0000` > 0 (only with SW9 up and k ≠ off) | Without the flush, old victim entries stay in the TLB and the behaviour differs from the simulator. **This proves the flush is necessary.** More re-keys (smaller k) give more mismatches. |
| `0101` = number of walks, avg = `1C` (SW8 up) | Reading the memory one cycle late corrupts every walk at its first level. **This proves the normal SDRAM timing is correct**, and that wrong data would be caught. |
| `0101` ≈ 9,770 (SW7 up, SW8 down) | Every walk of tenant 2 found a wrong final entry and was caught; tenant 1's walks were fine. **This proves the page-walk checker works.** |
| `1001` changes slightly on each press | DRAM refresh timing: a walk that meets a refresh takes up to 56 cycles instead of 50. This is real hardware behaviour that the simulator (fixed 100 cycles per walk) cannot show. |
| `1001` grows as k gets smaller | The cost of protection: more flushes → more victim misses → more page walks. Measured: +10.85 % at k = 16 up to +47 % at k = 1. |
| `1110` (cross-tenant evictions) grows with SW9 up | Stale entries from the old key crowd the TLB and evict the other tenant's entries more often. |

---

## 9. Troubleshooting

| Problem | Fix |
|---|---|
| LEDR7 not blinking | Design not loaded (power was off). Upload `output_files/p4b_walk_timing.sof` from the Quartus Programmer. |
| Nothing happens on KEY0 | Hold KEY0 for a moment (it is debounced, 10 ms). Make sure SW9/SW8/SW7/SW6:4 are set before pressing. |
| Walk errors with all fault switches down | Should not happen (0 on every board test). Try one run with SW8 up then down again, or re-upload. |
| `1111` shows `000000` | Normal: the tables were already written. See 7.2. |

---

## 10. Running all tests automatically (host PC)

- **`board_run.bat`** (in `ENCS5300_FPGA\p4b_walk_timing`): uploads the design, runs 10 tests over the USB/JTAG cable and saves every counter in `logs\board_results.txt`.
- **`tests_all.bat`**: runs all 48 combinations of this guide, without re-uploading, into `logs\board_results_all.txt`.
- **Quartus → Tools → In-System Sources and Probes Editor:** watch the counters live.

---

## 11. ملخص بالعربي

**الأزرار:** **KEY0** بيشغّل الاختبار، و**KEY1** بيمسح النتائج.

**المفاتيح:**
- **SW6:4** بتختار كل قديش نغيّر المفتاح (k): `000` بدون، `101` كل 16 جولة، `100` كل 8، `011` كل 4، `010` كل 2، `001` كل جولة.
- **SW9** = بدون مسح (flush)، **SW8** = قراءة الذاكرة متأخرة، **SW7** = جدول صفحات غلط. هدول **أعطال مقصودة**: لازم يطلع فشل لما ترفع أي واحد منهم، وهيك منتأكد إنه الفاحص صادق.
- **SW3:0** بتختار أي عدّاد يظهر على الشاشات (16 عدّاد، الجدول بالقسم 5).

**اللمبات:** LEDR0 = نجح، LEDR9 = فشل، LEDR2 = خلص، LEDR7 بترمش = البورد شغّال، LEDR8 = تغيير المفتاح شغّال، LEDR6 = في عطل مقصود.

**كيف تشغّل اختبار:** اختار k بـ SW6:4، حط مفاتيح الأعطال (تحت للاختبار العادي)، اكبس KEY0، استنى LEDR2، وبعدين اقرأ العدّادات بتغيير SW3:0.

**النتيجة الصح:** بالاختبار العادي `0000` = صفر و`0101` = صفر وLEDR0 بتضوي، ومتوسط الـ walk = `000032` (50 دورة = 1 ميكروثانية). ومع أي عطل لازم تضوي LEDR9:
- **SW9:** بيطلع اختلافات بالـ TLB، بتزيد كل ما k تصغر (289 لحد 2,954).
- **SW8:** كل الـ walks بتفشل.
- **SW7:** بتفشل walks البرنامج الثاني بس (حوالي 9,770).

**الأرقام المعلّمة ≈** أوقات، وبتتغيّر شوي كل مرة بسبب refresh الذاكرة. هاد سلوك حقيقي للهاردوير، والمحاكي ما بيقدر يبيّنه.
