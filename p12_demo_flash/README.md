# Phase 12: the full defence, started from flash

**What it is:** the final demo. One design holds the whole defence (keyed index, region TLB, re-keying with FlushPID, real page walks in SDRAM, the two-channel live detector and the decoy on alarm), replaying MGPUSim's GEMM with and without its Prime+Probe attacker. It is stored in the board's configuration flash so that it starts at power-on and is run with switches, buttons, the HEX displays and the LEDs only, with no host PC.
**Status:** flash image made (`p12_demo.jic`, 0 errors, 0 warnings). The bitstream inside it is the Phase 11 build 11b, unchanged, which passed `ALL MATCH` on the board and in simulation. **The flash has not yet been programmed and the power-on start has not yet been tested on the board.** Full write-up: [PHASE12_SUMMARY.md](PHASE12_SUMMARY.md). Demo steps: [DEMO_SCRIPT.md](DEMO_SCRIPT.md).

## Why there is no new RTL

Build 11b ([`../p11b_rekey_k16/`](../p11b_rekey_k16/)) already does everything a stand-alone demo needs: SW9..SW4 choose the run, KEY0 starts it, SW3..SW0 page through 16 results on the HEX, and LEDR0 lights PASS when every total equals the model stored in its ROM. Its JTAG readout stays in the design but is not needed. So the exact bitstream that was checked on the board goes into flash, with no new compile:

| Item | Value |
|---|---|
| Bitstream | `p12_demo.sof`, byte-identical to build 11b's `output_files/p11_response.sof` (MD5 `f3b5d26d…`, checksum `0x07AB534B`) |
| Re-key period | k = 16, the operating point |
| Runs | 6: benign with the decoy off and at strength 1; attack with the decoy off and at strength 0.5, 1 and 2 |
| Resources | 4,015 ALMs (13 %), 390 / 397 M10K, 23 DSP, 106 pins; setup slack +1.372 ns at 50 MHz |
| Board result over JTAG | `ALL MATCH`, 6 / 6 |
| Simulation | every HEX page of all 6 runs equals the values in [DEMO_SCRIPT.md](DEMO_SCRIPT.md) (`../p11b_rekey_k16/logs/sim.log`) |

## What the demo shows

```mermaid
flowchart LR
    ON["power on<br/>design loads<br/>from flash"] --> B["benign run<br/>no alarm, decoy never fires,<br/>re-key every 16 rounds"]
    B --> A["attack run<br/>alarm from round 1<br/>on the attacker's channel"]
    A --> D["attack + decoy<br/>96 % of what the<br/>attacker sees is fake"]
    B --> P["LEDR0 PASS<br/>every total = model"]
    A --> P
    D --> P
```

| Run | `cfg` | What to look for |
|---|---|---|
| Benign, decoy off | 10 | PASS; no alarm (page 6 = `000000`); 4 re-keys anyway (page 4), because re-keying runs on a fixed count |
| Benign, decoy at 1 | 42 | 0 decoy entries (page B): the decoy never fires without an alarm |
| Attack, decoy off | 11 | Alarm (LEDR3); first alarm in round 1 (page 8); 80 alarms on the attacker's channel (page 9), 0 on the victim's (page 7) |
| Attack, decoy at 1 | 43 | Decoy armed (LEDR5); 10,902 decoy entries (page B); probe contention 428 → 11,330 (page 3), so about 96 % of it is fake; victim loses 0 entries (page C) |
| Attack, decoy at 0.5 and 2 | 27, 59 | The strength trade-off: at strength 2 the decoy pushes out 35 victim entries |

The expected value of every HEX page for every run is in [DEMO_SCRIPT.md](DEMO_SCRIPT.md). Only the run-cycle page (A) may differ by a few hundred cycles on the board (SDRAM refresh timing); PASS does not depend on it.

## Files

| Path | What it is |
|---|---|
| `p12_demo.sof` | The build 11b bitstream (board-verified), for a JTAG upload |
| `p12_demo.jic` | The flash image: EPCS128, flash loader for the 5CSEMA5 (16,777,443 bytes, the full flash) |
| `make_jic_p12.bat` | Converts the `.sof` into the `.jic` with `quartus_cpf -c -d EPCS128 -s 5CSEMA5`. It does not program the board |
| `logs/make_jic.log`, `logs/JIC_DONE.txt` | Conversion log (0 errors, 0 warnings) and exit code |
| `PHASE12_SUMMARY.md` | Full write-up, with the steps to program the flash |
| `DEMO_SCRIPT.md` | Switch settings of the 6 runs, demo steps and the expected HEX value of every page |

## Program the flash

With the Quartus Programmer (JTAG mode, board on USB): check that MSEL (SW10 on the back of the board) is `10010` (AS mode, the board's default); **Auto Detect**; select the 5CSEMA5 row, **Change File** to `p12_demo.jic`; tick **Program/Configure** on the EPCS128 row; **Start**. Then power-cycle the board with the USB cable unplugged: a blinking LEDR7 shows the design started from flash. A later `.sof` upload over JTAG still works and replaces the flash design until the next power-on. See [../docs/de1-soc/](../docs/de1-soc/) for the board.

## Limits

- The GPU side is MGPUSim's recorded run, replayed event by event (victim and attacker); the TLB, re-keying, page walks, detector and decoy are real hardware on the FPGA.
- One re-key period runs in the demo (k = 16). The others (off, 64, 32, 8 and 1) ran on the same hardware in builds 11a, 11c, 11d and 11e.
- The recoverable share (23.7 %) and the decoy share (96.2 %) are computed from the probe matrices on a host PC; the HEX shows the counters they come from.
