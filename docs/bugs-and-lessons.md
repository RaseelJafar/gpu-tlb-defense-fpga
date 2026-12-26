# Bugs found and fixed

Newest first. Each bug was caught by a check (simulation, a fault switch, or comparing with golden data) before or on the board. None changed a reported result after its fix.

| Phase | Bug | How it showed | Fix |
|---|---|---|---|
| 6 | The merged design did not fit: the three phases need 682 M10K blocks, the chip has 397 | Quartus built the 100,352-bit TLB from flip-flops (105,458 registers) and the fitter stopped (5,816 LABs needed, 3,207 available) | Packed the trace and vector ROM words narrower (round trip checked word by word), trimmed the detector set to 13 traces, and forced the TLB RAM into M10K (`ramstyle`). 374 M10K, all results unchanged |
| 5 | Threshold constant in the RTL was 655,315,838 instead of 655,317,811 (a difference of 1.2 × 10⁻⁶ in the fused score) | Found while re-checking every reported number | Fixed in `p5_core.v` (`THR`). No decision lies between the two values, so all results stand. The corrected design was compiled but **not uploaded**; the board results were taken with the old constant |
| 5 | Clock-domain crossing: the JTAG "start" source was used directly in the 50 MHz logic | 3 of 16 board runs: some counters held the sum of two runs (benign alarms 100 instead of 50); 30 re-reads gave the same value | 2-flop synchroniser on every JTAG source (`src_s1`, `src_s2` in `top_p5.v`); after re-upload all 9 modes and 168 records match. Simulation could not show this, because there the start signal is in the same clock as the logic |
| 5 | Tcl test read the wrong probe bit for "done" (457 instead of 453) | Each test always waited for the full 10 s timeout | Offset fixed in `board_tests.tcl` |
| 5 | Integer rhythm score off by up to 4 × 10⁻⁴ | 35, then 4 decisions differed from the PoC | Exact per-N twiddle table, integer mean removal (N·S − ΣS), Q24 arithmetic → 0 differences |
| 4b | SDRAM request lost when a refresh became due in the same cycle | Page-table init stopped after 1 write (caught by the SDRAM model) | `pend` latch in `sdram_ctrl.v` holds the request until served |
| 4b | The build PC kept an old `top_p4b.v` after a copy that reported success | Compile resources did not change | Re-copy and md5 check of every file (now standard) |
| 4b | Upload said "No Hardware" | Board was off | Power on; select `DE-SoC [USB-1]` in Hardware Setup |
| 3 | `expect` and `cross` are SystemVerilog keywords | Compile error | Renamed to `exp_out`, `xevs` |
| 2 | Wrong expected fault count in a comment (`05C9`) | Board showed `0992` | Comment fixed; `0992` (2,450) matches the Python model |

## Lessons

1. **Compare the board with code it did not come from.** The golden data is made by akita and the PoC, never by the RTL author.
2. **Check every file copy with md5.** A "successful" copy can leave the old file in place.
3. **Synchronise every signal from another clock** (buttons, switches, JTAG). The CDC bug passed simulation and only showed on the real board.
4. **Keep fault switches as permanent negative controls.** They prove the checker can fail.
5. **Model the external chip with its real timing.** The SDRAM model with board-like delays caught the lost-request bug before the board did.
6. **Never let a tenant trigger the costly response.** A first version of Phase 11 re-keyed on the detector's alarm. It worked on the board, but a tenant that can trip the alarm can force re-keys ("re-keying storms") and slow its neighbour down. The final design re-keys on a fixed round count and lets the alarm arm only the decoy, which costs the victim almost nothing.
