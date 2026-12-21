# Phase 6 demo script: three tests, one design

One bitstream holds three board tests. Each test checks the FPGA against code it did not come from (akita or the PoC). The result shows on the HEX displays, and LEDR0 (PASS) or LEDR9 (FAIL) lights at the end.

## Buttons (same for every test)

| Button | Job |
|---|---|
| KEY0 | Start the selected test |
| KEY1 | Next test: 2 → 4b → 5 → 2. The HEX shows `P   2`, `P  4b` or `P   5` for about 2 s |
| KEY2 (hold) | Show the name of the selected test |
| KEY3 (hold) | Clear the results (tests 2 and 4b) |

After power-up the selected test is **2**. LEDR7 blinks (heartbeat), which shows the design is running. Inside each test, the switches mean exactly what they meant in that phase.

## Test 2: keyed set index vs akita (about 0.2 ms)

**What it proves:** the secret-key set index in hardware gives the same set as akita for 9,496 addresses and 16 keys.

| Step | Switches | Expected HEX | LEDs |
|---|---|---|---|
| 1. Select test 2 (the default after power-up) | | `P   2` | |
| 2. KEY0 | all down | `FF0000` (FF = no bad key, 0000 errors) | LEDR0 PASS |
| 3. Checked | SW0 up | `FF2518` (= 9,496) | |
| 4. Cycles | SW1 up | `FF251D` (= 9,501, 190 µs) | |
| 5. Signature | SW1 + SW0 up | `FF4F6B` | |
| 6. Fault: SW9 up, KEY0 | SW9 up, SW1:0 down | `..0992` (2,450 errors) | LEDR9 FAIL, LEDR8 |

## Test 4b: re-key + flush + real page walks on SDRAM (about 20 ms; the first run also writes the page tables, +28 ms)

**What it proves:** the whole TLB with live re-keying and the victim flush matches akita access by access (32,768 accesses). Every miss does a real 4-level page walk in the board SDRAM.

Set SW6:4 to choose k: 000 = off, 101 = k16, 001 = k1. SW3:0 chooses the counter.

| Step | Switches | Expected HEX | Meaning |
|---|---|---|---|
| 1. KEY1 until `P  4b` | | | |
| 2. KEY0 | SW6:4 = 000, SW3:0 = 0 | `000000` | 0 mismatches vs akita, LEDR0 PASS |
| 3. Hits | SW3:0 = 1 | `004C7F` (19,583) | |
| 4. Misses = walks | SW3:0 = 2 / 4 | `003381` (13,185) | |
| 5. Average walk | SW3:0 = 6 | `000032` (50 cycles = 1.0 µs) | |
| 6. Run time | SW3:0 = 9 | about `0DAC..` (≈ 896,000 cycles) | changes slightly between runs (SDRAM refresh) |
| 7. k = 16: SW6:4 = 101, KEY0 | SW3:0 = 0 | `000000`, LEDR0 PASS, LEDR8 rotation | |
| 8. Misses at k16 | SW3:0 = 2 | `003AF6` (15,094) | more walks: the cost of the defence |
| 9. Run time at k16 | SW3:0 = 9 | about `0F27..` (≈ 993,000 cycles, +10.8 %) | |
| 10. Flushed / re-keys | SW3:0 = D / C | `000096` (150) / `000001` | |
| 11. Fault: SW9 up (no flush), KEY0 | SW3:0 = 0 | `000121` (289 mismatches) | LEDR9 FAIL |

## Test 5: the fused detector on chip (about 26 ms)

**What it proves:** the detector (honeypot + rhythm + fusion) computes the same score as the PoC for every round. The trimmed set has 13 traces × 2 views × 2 A values = 52 runs and 3,164 decisions.

| Step | Switches | Expected HEX | Meaning |
|---|---|---|---|
| 1. KEY1 until `P   5` | | | |
| 2. KEY0 | all down | `000C5C` (3,164 decisions), LEDR0 PASS | |
| 3. Score ≠ PoC / alarm ≠ PoC | SW3:0 = 1 / 2 | `000000` / `000000` | bit-exact |
| 4. Attack caught | SW3:0 = 5 | `00000C` (12 of 12) | |
| 5. Attack latency sum | SW3:0 = 9 | `00000C` (12 = round 1 each) | caught at round 1 |
| 6. Benign runs that ever alarm | SW3:0 = 7 | `000018` (24) | PoC rule, round 8 |
| 7. Same with SW4 up, KEY0 | SW4 up, SW3:0 = 7 | `00000A` (10) | 60-round warm-up |
| 8. Benign final alarms | SW3:0 = 4 | SW4 down `00000C` (12), SW4 up `000008` (8) | |
| 9. Fill-attack latency sum | SW3:0 = A | SW4 down `000040` (64), SW4 up `0001E0` (480) | the cost of the warm-up |
| 10. Signature | SW3:0 = F | `A98302` (same for SW4 up and down) | |
| 11. Fault: SW8 up (honeypot off), KEY0 | SW3:0 = 5 | `000000` attacks caught | LEDR9 FAIL |

## Where the numbers come from

- **Test 2:** akita `keyed.go`, as in Phase 2.
- **Test 4b:** akita `rekey_totals.csv`, as in Phase 4/4b.
- **Test 5:** the PoC detector scores (`golden_rounds.csv`) and the bit-exact model `tools/pack_p6_p5.py` → `rom/expected.json`.

All of these were reproduced in simulation of this exact design (`logs/sim_t2.log`, `logs/sim_t4b.log`, `logs/sim_t5.log`).
