# Phase 12 — Demo script (DE1-SoC, no host PC)

The board starts the Phase 12 design from its flash (EPCS128) at power-on. It is the Phase 11 p11b build
(re-key every 16 rounds, decoy armed by the alarm), the same bitstream that passed ALL MATCH 6/6 on the board
(checksum 0x07AB534B). Everything below is done with switches, two buttons, the HEX displays and the LEDs.

## Controls
| control | meaning |
|---|---|
| SW9–SW4 | which run (cfg): SW4 scenario (0 benign, 1 attack) · SW7–SW5 k code (101 = k16) · SW9–SW8 decoy (00 off, 01 ×0.5, 10 ×1, 11 ×2) |
| SW3–SW0 | which result the HEX shows (page 0–F, table below) |
| KEY0 | start the run (takes 27–75 ms, so it looks instant) |
| KEY1 | clear |
| LEDR0 | **PASS**: every total equals the model, checked on the chip |
| LEDR2 | run done |
| LEDR3 | alarm in the last round |
| LEDR5 | decoy armed |
| LEDR6 | attacker unit busy (only flickers while an attack run is going; off when done) |
| LEDR7 | heartbeat (blinks = design is alive) |
| LEDR9 | FAIL (or an empty cfg: a switch setting this build does not hold) |

## The six runs (switches SW9 … SW4, 1 = up)
| run | cfg | SW9 SW8 SW7 SW6 SW5 SW4 |
|---|---|---|
| Benign, decoy off | 10 | 0 0 1 0 1 0 |
| Benign, decoy ×1 | 42 | 1 0 1 0 1 0 |
| Attack, decoy off | 11 | 0 0 1 0 1 1 |
| Attack, decoy ×0.5 | 27 | 0 1 1 0 1 1 |
| Attack, decoy ×1 | 43 | 1 0 1 0 1 1 |
| Attack, decoy ×2 | 59 | 1 1 1 0 1 1 |

## Steps
1. Power on (no USB cable needed). LEDR7 blinks: the design loaded from flash.
2. Set SW9–SW4 to **cfg 10** (benign, decoy off), SW3–SW0 = 0. Press KEY0.
   Expect LEDR0 PASS, LEDR2 done, HEX `000000` (0 mismatches). Page 6 (SW3–SW0 = 0110): `000000` — no alarm.
   Page 4: `000004` re-keys — the key still changes every 16 rounds with no attacker (fixed count, so a tenant cannot trigger re-keys).
3. Set **cfg 42** (benign, decoy ×1). KEY0. Page B: `000000` — the decoy never fires without an alarm;
   all other pages equal cfg 10 except the cycle count (page A).
4. Set **cfg 11** (attack, decoy off). KEY0. LEDR3 on (alarm). Page 8: `000001` — caught in round 1.
   Page 9: `000050` (80) — every round alarms on the attacker's channel; page 7: `000000` — never the victim's.
5. Set **cfg 43** (attack, decoy ×1). KEY0. LEDR5 on. Page B: `002A96` (10,902 decoy entries);
   page 3 rises from `0001AC` (428) to `002C42` (11,330): about 96 % of what the attacker now sees is fake.
   Page C: `000000` — the victim lost nothing.
6. Optional: cfg 27 (×0.5) and cfg 59 (×2) for the strength trade-off: at ×2 page C shows `000023`
   (35 victim entries pushed out by the decoy).
7. On every run: LEDR0 on and page 0 = `000000`.

## Expected HEX for every page (from the Icarus simulation driven through the same switches, KEY0 and HEX)
| SW3–SW0 (HEX page) | what it shows | cfg 10 | cfg 42 | cfg 11 | cfg 27 | cfg 43 | cfg 59 |
|---|---|---|---|---|---|---|---|
| 0 | mismatches vs model (must be 0) | 000000 | 000000 | 000000 | 000000 | 000000 | 000000 |
| 1 | rounds | 00004B | 00004B | 000050 | 000050 | 000050 | 000050 |
| 2 | victim page walks | 0028BA | 0028BA | 00C0CD | 00C0CD | 00C0CD | 00C0CD |
| 3 | attacker probe contention total | 000000 | 000000 | 0001AC | 0018D1 | 002C42 | 0056B5 |
| 4 | re-keys | 000004 | 000004 | 000004 | 000004 | 000004 | 000004 |
| 5 | entries flushed | 000028 | 000028 | 00001D | 00001D | 00001D | 00001B |
| 6 | alarm rounds | 000000 | 000000 | 000050 | 000050 | 000050 | 000050 |
| 7 | victim-channel alarms | 000000 | 000000 | 000000 | 000000 | 000000 | 000000 |
| 8 | first alarm round | 000000 | 000000 | 000001 | 000001 | 000001 | 000001 |
| 9 | attacker-channel alarms | 000000 | 000000 | 000050 | 000050 | 000050 | 000050 |
| A | run cycles (≈, board may differ by <0.03 %) | 146569 | 146639 | 39173F | 3918CB | 391864 | 39185C |
| B | decoy entries installed | 000000 | 000000 | 000000 | 001725 | 002A96 | 00552C |
| C | victim entries evicted by the decoy | 000000 | 000000 | 000000 | 000000 | 000000 | 000023 |
| D | cross-tenant evictions | 000000 | 000000 | 0001AA | 0001AA | 0001AA | 0001AA |
| E | decoy-caused victim walks | 000000 | 000000 | 000000 | 000000 | 000000 | 000000 |
| F | signature, low 24 bits | 04D857 | 04D857 | 84D407 | 84D407 | 84D407 | 84D407 |

Notes:
- Values are hexadecimal (e.g. 50 = 80 rounds, 4B = 75).
- Page A (cycles) can be a few hundred cycles different on the board (SDRAM refresh timing), as in every phase
  with SDRAM; PASS does not depend on it.
- The percentages (recoverable share 23.7 %, decoy share 96.2 %) are computed from the probe
  matrices on a host PC; they are not on the HEX.
