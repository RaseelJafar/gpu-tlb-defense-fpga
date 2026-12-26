# Phase 12 — The final demo: the full defence in flash

## What it is
One design in the DE1-SoC's configuration flash, started at power-on, run with switches and buttons only
(no host PC, no JTAG). It is the **Phase 11 p11b build** (k16, the operating point): the complete
system on one chip:

| part | block (from phase) |
|---|---|
| keyed set index | Phases 1–2 |
| 256 × 8 region TLB, true LRU | Phase 3 |
| **Prevent**: re-key every 16 rounds by a fixed count + FlushPID | Phase 4 |
| real 4-level page walks in the board SDRAM | Phase 4b |
| **Detect**: fused detector, two channels (victim fills, other tenant's accesses) | Phases 5, 7, 11 |
| MGPUSim GEMM victim replay (benign stream) | Phase 8 |
| MGPUSim Prime+Probe attacker replay (attack stream) | Phase 9 |
| **Deceive**: decoy armed by the alarm | Phase 10 |
| on-chip PASS check of every total against the model | all phases |

## Why no new RTL
p11b already selects the run with SW9–SW4, shows 16 result pages on the HEX with SW3–SW0, starts with
KEY0, clears with KEY1 and lights LEDR0 PASS when every total equals the model stored in its ROM. The JTAG
readout stays in the design but is not needed. So the **exact bitstream that passed ALL MATCH on the board**
goes into flash, with no new compile and no new risk:

| item | value |
|---|---|
| source | `p11b_rekey_k16/output_files/p11_response.sof` → `p12_demo_flash/p12_demo.sof` (byte-identical, MD5 f3b5d26d…) |
| checksum | 0x07AB534B (same as the board run) |
| resources | 4,015 ALMs (13 %), 390 / 397 M10K, 23 DSP, 106 pins |
| timing @ 50 MHz | setup +1.372 ns, hold +0.118 ns, 0 critical warnings |
| board result (JTAG) | ALL MATCH 6 / 6 (cfg 10, 42, 11, 27, 43, 59) |
| demo simulation | Icarus, through SW + KEY0 + HEX decoding: all 6 runs PASS, every page = model (`../p11b_rekey_k16/logs/sim.log`) |

## Flash file
`make_jic_p12.bat` runs `quartus_cpf -c -d EPCS128 -s 5CSEMA5 p12_demo.sof p12_demo.jic`
(**exit 0, 0 errors, 0 warnings**, `logs/make_jic.log`). Output `p12_demo.jic`, 16,777,443 bytes
(the full EPCS128 image). The DE1-SoC stores the FPGA configuration in an **EPCS128**
(DE1-SoC User Manual, "Configure the FPGA in AS mode").

**Not programmed yet:** the flash has not yet been written and the power-on start has not yet been tested on the board.

## Programming the flash (Quartus Programmer GUI)
1. **Check SW10 on the back of the board:** MSEL[4:0] must be **10010** (AS mode, the board's default,
   User Manual Table 3-1 / Figure 3-1). JTAG programming of `.sof` files works in this setting too.
2. Programmer → Hardware "DE-SoC [USB-1]", mode JTAG → **Auto Detect** (choose 5CSEMA5 if asked).
3. Select the **5CSEMA5** row → **Change File** → `p12_demo_flash\p12_demo.jic` → Open.
   The row now shows the flash device (EPCS128) under the FPGA.
4. Tick **Program/Configure** on the EPCS128 row → **Start**. Quartus first loads its flash loader into the
   FPGA, then erases and writes the flash (about 1–3 minutes).
5. **Power-cycle** the board (off/on, USB unplugged): LEDR7 blinks = loaded from flash. Run the demo script.

Fallback: any later `.sof` upload over JTAG still works and overrides the flash design until the next power-on.

## Demo
`DEMO_SCRIPT.md`: the six runs with their switch settings, the steps to follow, and the expected
HEX value for every page of every run.

## Limits (stated in the demo)
- The GPU side is MGPUSim's recorded run, replayed event by event (victim and attacker); the TLB, re-keying,
  page walks, detector and decoy are real hardware on the FPGA.
- One re-key period runs live (k16). The other periods (static, k64, k32, k8, k1) were run on the same
  hardware in builds p11a, c, d, e: ALL MATCH 36/36 (see Phase 11).
- The recoverable share (23.7 %) and the decoy share (96.2 %) are computed from the probe matrices on a
  host PC; the HEX shows the counters they come from.

## Files (folder `p12_demo_flash`)
| file | purpose |
|---|---|
| `p12_demo.sof` | the p11b bitstream (board-verified) |
| `p12_demo.jic` | the flash image (EPCS128, loader 5CSEMA5) |
| `make_jic_p12.bat` | the conversion (does not program the board) |
| `DEMO_SCRIPT.md` | demo steps and expected HEX |
| `logs/make_jic.log` | conversion log |
