# The DE1-SoC board

All hardware in this repository runs on a **Terasic DE1-SoC** development board. This page explains what the board is, why we chose it for this work, and how to run the designs on it.

<p align="center"><img src="de1-soc-board.jpg" alt="The Terasic DE1-SoC board" width="450"></p>

*The Terasic DE1-SoC board. Image: [Terasic, DE1-SoC product page](https://www.terasic.com.tw/cgi-bin/page/archive.pl?Language=English&CategoryNo=167&No=836).*

<p align="center"><img src="de1-soc-block-diagram.jpg" alt="Block diagram of the DE1-SoC board" width="600"></p>

*Block diagram of the DE1-SoC. Image: [Terasic, DE1-SoC specifications](https://www.terasic.com.tw/cgi-bin/page/archive.pl?Language=English&CategoryNo=167&No=836&PartNo=2).*

## 1. What the board is

The DE1-SoC is built around an **Intel Cyclone V SoC** chip, which combines an FPGA (reconfigurable digital logic) with a dual-core ARM processor (the HPS, hard processor system) on one die.

| Part | What it is | How this project uses it |
|---|---|---|
| FPGA, 5CSEMA5F31C6 | 32,070 ALMs (logic cells), 397 M10K memory blocks (about 4 Mbit of on-chip RAM), 87 DSP blocks | Holds every design: the keyed index, the TLB, the page walker, the detector, and the test data in ROM |
| 50 MHz clock | On-board oscillator | Clocks all designs (1 cycle = 20 ns); a PLL derives the SDRAM clock in Phases 4b and 6 to 9 |
| 64 MB SDRAM (FPGA side) | ISSI IS42S16320F, 16-bit | Holds the page tables; Phases 4b and 6 to 9 time real page walks in it |
| USB-Blaster II | JTAG programmer built into the board | Uploads designs, and lets a host PC run tests and read every counter (Phases 4b to 11) |
| 10 slide switches, 4 push buttons | SW0 to SW9, KEY0 to KEY3 | Start a run, choose a mode, switch fault tests on and off, choose which counter to show |
| 10 red LEDs, six 7-segment displays | LEDR0 to LEDR9, HEX0 to HEX5 | PASS / FAIL and status; counters shown as 6 hex digits |
| ARM HPS | Dual-core Cortex-A9 that can run Linux | Not used yet; a possible place to run the detector in software (future work) |

## 2. Why we chose it

- **Enough on-chip memory for exact checking.** Each design stores its full golden test set next to the hardware under test: up to 32,768 trace accesses with the simulator's expected outcome for every one, plus the 256 × 8 TLB itself (one 392-bit word per set). Phase 5 fills 92 % of the 397 M10K blocks, and the merged Phase 6 design 94 %. A board with less on-chip memory would force the tests to be split up or moved off chip.
- **Real DRAM next to the FPGA.** The 64 MB SDRAM lets us do real 4-level page walks and measure their time on the chip, instead of assuming a fixed walk latency as the simulator does.
- **A processor on the same chip.** The ARM cores sit next to the FPGA logic, the way a hypervisor or driver would sit next to a GPU's TLB. This leaves a path to a software-controlled defence (detector and key generation in software) without changing boards.
- **Simple, visible testing.** Switches, buttons, LEDs and six hex displays are enough to run every test and read every counter by hand, and fault switches can be flipped live as negative controls.
- **Scripted readout over one USB cable.** The built-in USB-Blaster II supports Intel's In-System Sources & Probes, so a script can run all tests and read all counters with no typing errors.
- **Free tools and a widely used board.** The Cyclone V is supported by the free Quartus Prime Lite edition, and the DE1-SoC is a common board in teaching and research labs, so others can repeat the experiments.

## 3. What you need to run the designs

| Item | Value used in this project |
|---|---|
| Board | Terasic DE1-SoC (Cyclone V SE **5CSEMA5F31C6**) with its 12 V supply |
| Cable | USB cable to the board's USB-Blaster II port. Quartus names it `DE-SoC [USB-1]` |
| Software | Quartus Prime **Lite 25.1std** with Cyclone V device support, on Windows |
| Optional | Icarus Verilog and Python 3 for simulation (Linux, macOS or WSL) |

The full switch-by-switch guide for the Phase 4b design is [`p4b_walk_timing/BOARD_GUIDE.md`](../../p4b_walk_timing/BOARD_GUIDE.md). For Phase 6, which runs three tests from one design, follow [`p6_demo/DEMO_SCRIPT.md`](../../p6_demo/DEMO_SCRIPT.md).

> The JTAG chain has two devices: the ARM HPS is device 1 and the FPGA is **device 2**. That is why the scripts program `...sof@2`.

## 4. Compile

1. Open the phase's `.qpf` in Quartus and run *Processing → Start Compilation*, **or** double-click the phase's `compile_*.bat` (`compile_all.bat` in Phase 2 builds the board test and the three cost variants).
2. The scripts assume `C:\altera_lite\25.1std\quartus\bin64`. Edit the first lines if Quartus is installed elsewhere.
3. Compile times: about 1 to 12 minutes depending on the phase.
4. After compiling, check in the reports: 0 errors, timing met at all corners (setup slack > 0), and every pin in `output_files/<project>.pin` matches the `.qsf` assignments.

Build output (`db/`, `output_files/`, reports) is not kept in git; see `.gitignore`.

> **Never program the Phase 2 cost projects** (`p2_board_test/cost/*`). They use virtual pins and exist only for their compile reports.

## 5. Upload (Quartus Programmer)

1. Connect the USB-Blaster II and power, switch the board on.
2. *Tools → Programmer → Hardware Setup* → choose `DE-SoC [USB-1]`.
3. *Auto Detect* → choose **5CSEMA5** when asked.
4. Select the FPGA row → *Change File* → `output_files/<project>.sof` → tick *Program/Configure* → *Start*.

A `.sof` is lost when the board is switched off. To start a design at power-on, it is converted to a `.jic` and written to the board's EPCS128 configuration flash: [`p12_demo_flash/`](../../p12_demo_flash/) holds the final design in this form, with the steps (the flash has not yet been written and tested on the board).

**"No Hardware"** in the Programmer usually means the board is off or the cable is not selected in Hardware Setup.

## 6. Run and read

| Phase | Start | Choose counter | Expected normal result |
|---|---|---|---|
| 0 | — | SW3:0 shown on HEX0 | LEDR9 blinks, LEDR8:0 follow the switches, HEX1 counts |
| 2 | KEY0 | SW1:0 → HEX3..0 | `0000` errors, LEDR0 on; `2518` vectors, `251D` cycles, `4F6B` signature |
| 3 | KEY0 (SW8 = map) | SW2:0 → HEX5..0 | `000000` mismatches; hits `004C7F` published, `004C86` keyed |
| 4 | KEY0 (SW6:4 = k) | SW3:0 → HEX5..0 | `000000` mismatches for every k |
| 4b | KEY0 (SW6:4 = k) | SW3:0 → HEX5..0 | mismatches `000000`, walk errors `000000`, avg walk `000032` (50) |
| 5 | KEY0 | SW3:0 → HEX5..0 | `002824` (10,276 decisions), LEDR0 on |
| 6 | KEY1 chooses test 2, 4b or 5, then KEY0 | as in that phase | test 2 `FF0000`, test 4b `000000`, test 5 `000C5C` (3,164 decisions), LEDR0 on |
| 7 | KEY0 (SW6:4 = k, SW8:7 = scenario, SW9 = honeypot) | SW3:0 → HEX5..0 | round mismatches `000000`, rounds `000060` (96), walk errors `000000`, LEDR0 on |
| 11 | KEY0 (SW4 = attack, SW7:5 = k, SW9:8 = decoy); upload the build that holds that setting | SW3:0 → HEX5..0 | attack, no re-key, no decoy (build 11a): mismatches `000000`, rounds `00004F` (79), victim walks `00C359` (50,009), probe `0001AB` (427), LEDR0 on |
| 10 | KEY0 (SW7:4 = cfg) | SW3:0 → HEX5..0 | no decoy: mismatches `000000`, fingerprints `0001F4` (500), probe total `028B2B` (166,699), LEDR0 on |
| 9 | KEY0 (SW7:5 = k, SW8 = detector view); upload the build that holds that k | SW3:0 → HEX5..0 | mismatches `000000`; no re-key: rounds `00004F` (79), victim walks `00C359` (50,009), probe `0001AB` (427), LEDR0 on |
| 8 | KEY0 (SW4 = mode, SW7:5 = k, SW8 = attack); upload the build that holds that k | SW3:0 → HEX5..0 | mismatches `000000`, walk errors `000000`; exact k16: rounds `00004B` (75), walks `0028BA` (10,426), LEDR0 on |

Each phase's README and summary has the full table of counter codes and expected values, including the fault switches.

## 7. Scripted runs over JTAG (Phases 4b to 11)

`board_run.bat` does everything without touching the board:

1. `quartus_pgm -l` lists the cables (saved to `logs/cables.txt`).
2. `quartus_pgm` uploads `output_files/<project>.sof` to device 2 (`logs/program.log`).
3. `quartus_stp -t board_tests.tcl` sets the In-System Sources (like switches), starts each test, waits for "done" and saves every probe value to `logs/board_results.txt`.

For Phase 5, `python3 tools/parse_board.py logs/board_results.txt` decodes the readout and compares it with `rom/expected.json` and `rom/expected_runs.csv`.

Phase 6 has `run_tests_p6.bat` instead. It does **not** upload: program `output_files/p6_demo.sof` with the Programmer first. It then runs every test through the instances `P2`, `P4B` and `P5` and saves the readout to `logs/board_results_p6.txt`; `python3 tools/parse_board_p6.py logs/board_results_p6.txt` compares every value with akita and the PoC. Phase 7 works the same way with `run_tests_p7.bat` (all 64 switch settings) and `python3 tools/check_board_p7.py logs/board_results_p7.txt`. Phase 8 has one `run_tests_p8.bat` per build (A in `p8_gemm_replay/`, B, C and D in its `build_b/`, `build_c/`, `build_d/`): program that build's `.sof`, run its script, then `python3 tools/check_board_p8.py logs/board_results_p8.txt` from the same folder compares every counter and the whole fill matrix of every run with the model. Phase 9 works the same way in each of its three folders: `run_tests_p9.bat`, then `check_board_p9.bat`, which also compares the probe and fill matrices with MGPUSim's (`mgpusim_ref/`). Phase 10 has `run_tests_p10.bat`, then `python3 tools/check_board_p10.py logs/board_results_p10.txt`. Phase 11 works like Phase 9 in each of its five build folders: program that build's `.sof`, run `run_tests_p11.bat` (it runs the settings in `rom/cfgs.txt`), then `check_board_p11.bat`.

Phase 4b also has `tests_all.bat` / `board_tests_all.tcl`, which runs every fault combination for every k (48 cases). It was written but **not run** on the board.

## 8. Safety notes

- Do not upload a design whose pins have not been checked against the `.pin` report.
- Keep the board's MSEL switches (SW10 on the back) at their default `10010` (AS mode): it accepts JTAG uploads and also starts from the flash at power-on.
