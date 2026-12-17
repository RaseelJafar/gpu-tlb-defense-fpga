# Phase 0: board smoke test

**Proves:** the DE1-SoC, the cable, Quartus and the pin assignments work, before any project logic goes on the board.
**Status:** works on the board. 24 ALMs, setup slack +17.3 ns at 50 MHz.

## What it does

| Board part | Behaviour | What it checks |
|---|---|---|
| LEDR9 | Blinks about every 0.67 s | 50 MHz clock |
| LEDR8..0 | Follow SW8..0 | Switches and LEDs |
| HEX0 | Shows SW3..0 as 0 … F | 7-segment display and its decoder |
| HEX1 | Counts 0 … F, one step about every 1.3 s | Counter logic |
| KEY0 | Resets the HEX1 counter (active low) | Push buttons |

## Files

| File | What it is |
|---|---|
| `t0_smoke.v` | The design, plus the `hex7seg` decoder used again in later phases |
| `t0_smoke.qpf`, `.qsf`, `.sdc` | Quartus project, pin assignments, 50 MHz clock constraint |

## Run

Open `t0_smoke.qpf` in Quartus, compile, and upload `output_files/t0_smoke.sof` (see [docs/de1-soc/README.md](../docs/de1-soc/README.md)). There is no testbench; the check is by eye.
